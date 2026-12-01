import Cocoa
import SwiftUI
import Combine
import ApplicationServices
import os.log
@preconcurrency import ScreenCaptureKit

// Debug file logger - writes to /tmp/sidescreen.log
func debugLog(_ message: String) {
    let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
    let line = "[\(timestamp)] \(message)\n"
    print(message)
    if let data = line.data(using: .utf8) {
        let url = URL(fileURLWithPath: "/tmp/sidescreen.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } else {
            try? data.write(to: url)
        }
    }
}

/// Active streaming pipeline for one virtual display slot (virtual display + capture + server + touch).
final class DisplaySlotPipeline {
    let slotIndex: Int
    var virtualDisplayManager: VirtualDisplayManager?
    var screenCapture: ScreenCapture?
    var streamingServer: StreamingServer?
    let touchProcessor = TouchGestureProcessor()
    var activeProfileKey: String?
    var currentWirelessDevice: String?
    var lastAppliedRefreshRate: Int?
    var isSwitchingProfile = false

    init(slotIndex: Int) {
        self.slotIndex = slotIndex
    }

    func tearDown(saveDisplayPosition: Bool) {
        touchProcessor.reset()
        if saveDisplayPosition {
            virtualDisplayManager?.saveDisplayPosition(slotIndex: slotIndex)
        }
        streamingServer?.expectedPairingCode = nil
        screenCapture?.stopStreaming()
        streamingServer?.stop()
        virtualDisplayManager?.destroyDisplay()

        screenCapture = nil
        streamingServer = nil
        virtualDisplayManager = nil
        currentWirelessDevice = nil
        lastAppliedRefreshRate = nil
        activeProfileKey = nil
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var settings = DisplaySettings()
    var settingsWindow: SettingsWindowController?
    var statusItem: NSStatusItem?
    let pairedDeviceStore = PairedDeviceStore()
    let deviceProfileStore = DeviceProfileStore()

    private var pipelines: [Int: DisplaySlotPipeline] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var statusRefreshTimer: Timer?
    private var refreshRateDebounceTimers: [Int: DispatchWorkItem] = [:]
    private var isStartingServer = false
    var isDaemonMode = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        print("✅ App launched")

        setupMenuBar()
        setupSettingsWindow()
        setupSettingsObservers()

        Task {
            await checkPermissions()
        }

        statusRefreshTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshStatusIndicators()
            }
        }
        Task { @MainActor in
            refreshStatusIndicators()
        }

        if #available(macOS 13.0, *) {
            if DaemonManager.shared.isEnabled {
                print("🚀 Launch at Login is enabled - starting silently in background")
            } else {
                showSettings()
            }
        } else {
            showSettings()
        }

        if settings.autoStartStreamingOnLaunch {
            settings.updateSlot(0) { $0.connectionMode = settings.startupMode }
            Task {
                await self.checkPermissions()
                if self.settings.hasScreenRecordingPermission {
                    await self.startServer()
                } else {
                    debugLog("Auto-start skipped: Screen Recording permission not granted")
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showSettings()
        }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshPermissionsQuietly()
    }

    // MARK: - Known Tablets (for Per-Display Pinning)

    func knownTablets() -> [KnownTabletOption] {
        var options: [KnownTabletOption] = []
        var seenNames = Set<String>()

        for profile in deviceProfileStore.all() {
            let trimmed = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = trimmed.isEmpty ? "Tablet (\(profile.id.prefix(6)))" : trimmed
            options.append(KnownTabletOption(id: profile.id, name: label))
            seenNames.insert(label.lowercased())
        }

        for paired in pairedDeviceStore.all() {
            let trimmed = paired.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !seenNames.contains(trimmed.lowercased()) else { continue }
            let key = DeviceProfileStore.fallbackKey(deviceName: trimmed) ?? trimmed
            options.append(KnownTabletOption(id: key, name: trimmed))
            seenNames.insert(trimmed.lowercased())
        }

        return options
    }

    // MARK: - Status Polling

    @MainActor
    private func refreshStatusIndicators() {
        // Keep permission flags live without triggering macOS prompts.
        let screenCaptureGranted = CGPreflightScreenCaptureAccess()
        if screenCaptureGranted && !settings.hasScreenRecordingPermission {
            settings.hasScreenRecordingPermission = true
        }
        let accessibilityGranted = AXIsProcessTrusted()
        if accessibilityGranted != settings.hasAccessibilityPermission {
            settings.hasAccessibilityPermission = accessibilityGranted
        }

        settings.adbInstalled = StatusDetector.adbInstalled()
        settings.wifiConnected = StatusDetector.wifiReachable()
        settings.listeningAddress = LANAddressResolver.primaryIPv4()

        let separateSpaces = NSScreen.screensHaveSeparateSpaces
        if separateSpaces != settings.displaysHaveSeparateSpaces {
            settings.displaysHaveSeparateSpaces = separateSpaces
            if !separateSpaces {
                debugLog("WARNING: 'Displays have separate Spaces' is OFF — fullscreen apps on the Mac will blank the tablet (#50)")
            }
        }

        for pipeline in pipelines.values {
            if let name = pipeline.currentWirelessDevice {
                pairedDeviceStore.upsert(name: name, lastConnected: Date())
            }
        }

        let usbPorts = settings.activeUSBPorts
        let needsUSB = settings.anyUSBEnabled
        let running = settings.isRunning

        Task.detached { [weak self] in
            let devices = StatusDetector.usbDevices()
            let checkPorts = usbPorts.isEmpty ? [54321] : usbPorts.map(Int.init)
            let reverseOK = !devices.isEmpty && devices.allSatisfy { serial in
                checkPorts.allSatisfy { StatusDetector.adbReverseConfigured(port: $0, serial: serial) }
            }
            await MainActor.run { [weak self] in
                guard let self = self else { return }
                let isConnected = !devices.isEmpty
                self.settings.usbDeviceConnected = isConnected
                self.settings.adbReverseConfigured = reverseOK

                if needsUSB && isConnected && running && !reverseOK {
                    debugLog("🔌 USB bridge missing while running — (re)establishing adb reverse for ports \(checkPorts)")
                    Task { await self.setupADBReverse() }
                }
            }
        }
    }

    func refreshPermissions() {
        Task {
            await checkPermissions(requestIfMissing: false, verifyWithScreenCaptureKit: true)
        }
    }

    func refreshPermissionsQuietly() {
        Task {
            await checkPermissions(requestIfMissing: false, verifyWithScreenCaptureKit: false)
        }
    }

    // MARK: - Settings Observers

    func setupSettingsObservers() {
        settings.onSlotConfigChanged = { [weak self] slotIndex, previous, updated in
            guard let self = self else { return }
            self.handleSlotConfigChanged(slotIndex: slotIndex, previous: previous, updated: updated)
        }

        // Display count changed while running -> cleanly rebuild active pipelines
        settings.$displayCount
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] count in
                guard let self = self, self.settings.isRunning else { return }
                self.restartRunningServer(reason: "Display count changed to \(count)")
            }
            .store(in: &cancellables)

        // System audio toggle or target display changed -> apply live
        Publishers.CombineLatest(settings.$audioEnabled, settings.$audioTargetDisplayIndex)
            .dropFirst()
            .sink { [weak self] _, _ in
                guard let self = self else { return }
                Task { @MainActor in
                    self.applyAudioRoutingToPipelines()
                }
            }
            .store(in: &cancellables)

        // Sync slot 0 changes back into its active/most-recent tablet profile
        settings.objectWillChange
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncCurrentProfile()
            }
            .store(in: &cancellables)
    }

    private func handleSlotConfigChanged(slotIndex: Int, previous: DisplaySlotConfig, updated: DisplaySlotConfig) {
        guard settings.isRunning, let pipeline = pipelines[slotIndex] else { return }
        if pipeline.isSwitchingProfile { return }

        // Live-applicable properties (no display rebuild required)
        if previous.touchEnabled != updated.touchEnabled {
            pipeline.streamingServer?.touchEnabled = updated.touchEnabled
        }

        if previous.assignedDeviceId != updated.assignedDeviceId {
            pipeline.streamingServer?.allowedClientKey = updated.assignedDeviceId.isEmpty ? nil : updated.assignedDeviceId
            Task { @MainActor in
                self.settings.slotStatuses[slotIndex].lastPinNotice = nil
            }
        }

        if previous.rotation != updated.rotation
            || previous.flipHorizontal != updated.flipHorizontal
            || previous.flipVertical != updated.flipVertical {
            pipeline.streamingServer?.updateDisplayTransform(
                rotation: updated.rotation,
                flipHorizontal: updated.flipHorizontal,
                flipVertical: updated.flipVertical
            )
        }

        if previous.gamingBoost != updated.gamingBoost
            || (!updated.gamingBoost && (previous.bitrate != updated.bitrate || previous.quality != updated.quality)) {
            pipeline.screenCapture?.updateEncoderSettings(
                bitrateMbps: updated.effectiveBitrate,
                quality: updated.effectiveQuality,
                gamingBoost: updated.gamingBoost
            )
        }

        // Connection mode change restarts just this slot cleanly
        if previous.connectionMode != updated.connectionMode {
            if updated.connectionMode == .wireless {
                _ = WirelessAuth.loadOrCreate()
            }
            restartSlot(slotIndex, reason: "Display \(slotIndex + 1) connection mode changed to \(updated.connectionMode.rawValue)")
            return
        }

        // Resolution or HiDPI change rebuilds the virtual display
        if previous.resolution != updated.resolution || previous.hiDPI != updated.hiDPI {
            restartSlot(slotIndex, reason: "Display \(slotIndex + 1) display shape changed")
            return
        }

        // Refresh rate change is debounced for smooth slider dragging
        if previous.effectiveRefreshRate != updated.effectiveRefreshRate {
            refreshRateDebounceTimers[slotIndex]?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self = self,
                      self.settings.isRunning,
                      let currentPipeline = self.pipelines[slotIndex] else { return }
                let effective = self.settings.slot(at: slotIndex).effectiveRefreshRate
                guard effective != currentPipeline.lastAppliedRefreshRate else { return }
                self.restartSlot(slotIndex, reason: "Display \(slotIndex + 1) refresh rate changed to \(effective) Hz")
            }
            refreshRateDebounceTimers[slotIndex] = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
        }
    }

    @MainActor
    private func applyAudioRoutingToPipelines() {
        for (slotIndex, pipeline) in pipelines {
            let shouldAudio = settings.shouldStreamAudio(to: slotIndex)
            pipeline.streamingServer?.audioEnabled = shouldAudio
            pipeline.screenCapture?.setAudioCaptureEnabled(shouldAudio)
            if settings.slotStatuses.indices.contains(slotIndex) {
                settings.slotStatuses[slotIndex].audioStreaming = shouldAudio && settings.slotStatuses[slotIndex].clientConnected
            }
        }
    }

    private func restartRunningServer(reason: String) {
        Task { @MainActor in
            guard self.settings.isRunning else { return }
            debugLog("\(reason) — restarting active displays")
            self.stopServer()
            await self.startServer()
        }
    }

    private func restartSlot(_ slotIndex: Int, reason: String) {
        Task { @MainActor in
            guard self.settings.isRunning, slotIndex < self.settings.displayCount else { return }
            debugLog("\(reason) — restarting Display \(slotIndex + 1)")
            if let existing = self.pipelines.removeValue(forKey: slotIndex) {
                existing.tearDown(saveDisplayPosition: true)
            }
            self.resetStatus(for: slotIndex)
            do {
                let fresh = try await self.startSlotPipeline(slotIndex: slotIndex)
                self.pipelines[slotIndex] = fresh
                if self.settings.slot(at: slotIndex).connectionMode == .usb {
                    await self.setupADBReverse()
                }
                self.settings.refreshAggregateRuntimeState()
            } catch {
                debugLog("❌ Failed to restart Display \(slotIndex + 1): \(error.localizedDescription)")
                self.showStartErrorAlert(error)
            }
        }
    }

    // MARK: - Menu Bar

    func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "display.2", accessibilityDescription: "Side Screen")
        }

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem?.menu = menu

        settings.$isRunning
            .receive(on: DispatchQueue.main)
            .sink { [weak self] running in
                self?.statusItem?.button?.appearsDisabled = !running
            }
            .store(in: &cancellables)
    }

    @objc private func toggleServerFromMenu() {
        if settings.isRunning {
            Task { @MainActor [weak self] in
                self?.stopServer()
            }
        } else {
            Task { [weak self] in
                await self?.startServer()
            }
        }
    }

    @objc private func selectUSBMode() {
        settings.updateSlot(0) { $0.connectionMode = .usb }
    }

    @objc private func selectWirelessMode() {
        settings.updateSlot(0) { $0.connectionMode = .wireless }
    }

    @objc private func toggleAudioFromMenu() {
        settings.audioEnabled.toggle()
    }

    func setupSettingsWindow() {
        settingsWindow = SettingsWindowController(settings: settings)

        settings.onToggleServer = { [weak self] in
            guard let self else { return }
            if self.settings.isRunning {
                Task { @MainActor [weak self] in
                    self?.stopServer()
                }
            } else {
                Task { [weak self] in
                    await self?.startServer()
                }
            }
        }
    }

    @objc func showSettings() {
        settingsWindow?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Permissions

    func checkPermissions(requestIfMissing: Bool = true, verifyWithScreenCaptureKit: Bool = false) async {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        debugLog("checkPermissions — macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)")

        var hasScreenCapture = CGPreflightScreenCaptureAccess()
        if hasScreenCapture {
            debugLog("Screen recording permission granted (CGPreflight)")
            if version.majorVersion >= 26 {
                do {
                    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                    debugLog("SCShareableContent verification OK — \(content.displays.count) displays found")
                } catch {
                    debugLog("WARNING: CGPreflight OK but SCShareableContent failed on macOS 26+: \(error.localizedDescription)")
                }
            }
        } else if verifyWithScreenCaptureKit {
            // Authoritative check on explicit user refresh (handles macOS 15+/26+ cases where CGPreflight lags behind ScreenCaptureKit).
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                if !content.displays.isEmpty {
                    hasScreenCapture = true
                    debugLog("Screen recording verified via SCShareableContent — \(content.displays.count) displays found")
                }
            } catch {
                debugLog("SCShareableContent check denied: \(error.localizedDescription)")
            }
        }

        let granted = hasScreenCapture
        await MainActor.run {
            settings.hasScreenRecordingPermission = granted
        }

        if !hasScreenCapture {
            debugLog("Screen recording permission not granted yet")
            if requestIfMissing {
                CGRequestScreenCaptureAccess()
            }
        }

        await checkAccessibilityPermission()
    }

    func checkAccessibilityPermission() async {
        let trusted = AXIsProcessTrusted()
        await MainActor.run {
            settings.hasAccessibilityPermission = trusted
        }
    }

    @MainActor
    func promptAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        settings.hasAccessibilityPermission = trusted
    }

    // MARK: - ADB Reverse (Multi-Port USB Support)

    func setupADBReverse() async {
        let ports = await MainActor.run { settings.activeUSBPorts }
        guard !ports.isEmpty else { return }
        debugLog("🔌 setupADBReverse() invoked for USB ports \(ports)...")

        await Task.detached(priority: .utility) {
            guard let adbPath = StatusDetector.adbExecutablePath() else {
                print("⚠️  ADB not found - USB connection may not work")
                return
            }

            let serials = StatusDetector.usbDevices()
            guard !serials.isEmpty else {
                print("💡 No authorized Android device found — plug in via USB and allow debugging")
                return
            }
            for serial in serials {
                for port in ports {
                    if StatusDetector.adbReverseConfigured(port: Int(port), serial: serial) {
                        continue
                    }
                    await Self.reverseWithRetry(adbPath: adbPath, serial: serial, port: port)
                }
            }
        }.value
    }

    private static func reverseWithRetry(adbPath: String, serial: String, port: UInt16) async {
        for attempt in 1...3 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: adbPath)
            process.arguments = ["-s", serial, "reverse", "tcp:\(port)", "tcp:\(port)"]

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus == 0 {
                    print("✅ ADB reverse setup successful for \(serial): tcp:\(port) -> tcp:\(port)")
                    return
                }
                if attempt < 3 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            } catch {
                if attempt < 3 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }
    }

    @MainActor
    func showPermissionAlert() {
        let isMacOS26 = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
        let alert = NSAlert()
        alert.messageText = isMacOS26
            ? "Screen & System Audio Recording Permission Required"
            : "Screen Recording Permission Required"
        alert.informativeText = isMacOS26
            ? "Grant Screen & System Audio Recording access in System Settings → Privacy & Security to stream displays and sound."
            : "Grant Screen Recording access in System Settings → Privacy & Security to stream virtual displays."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }

    @MainActor
    private func showStartErrorAlert(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Failed to Start Streaming"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .critical
        alert.runModal()
    }

    // MARK: - Multi-Display Server Lifecycle

    func startServer() async {
        let canStart = await MainActor.run { () -> Bool in
            guard !isStartingServer, !settings.isRunning else { return false }
            isStartingServer = true
            return true
        }
        guard canStart else { return }
        defer {
            Task { @MainActor [weak self] in self?.isStartingServer = false }
        }

        guard settings.hasScreenRecordingPermission else {
            await showPermissionAlert()
            return
        }

        let count = await MainActor.run { settings.displayCount }
        let needsUSB = await MainActor.run { settings.anyUSBEnabled }

        do {
            var startedPipelines: [Int: DisplaySlotPipeline] = [:]
            for idx in 0..<count {
                let pipeline = try await startSlotPipeline(slotIndex: idx)
                startedPipelines[idx] = pipeline
            }

            let finalPipelines = startedPipelines
            await MainActor.run {
                self.pipelines = finalPipelines
                self.settings.isRunning = true
                self.settings.refreshAggregateRuntimeState()
            }

            if needsUSB {
                await setupADBReverse()
            }

            print("✅ Started \(count) display pipeline(s) starting at port \(settings.port)")
        } catch {
            print("❌ Failed to start: \(error)")
            await MainActor.run {
                self.tearDownAllPipelines(saveDisplayPosition: false)
                self.showStartErrorAlert(error)
            }
        }
    }

    private func startSlotPipeline(slotIndex: Int) async throws -> DisplaySlotPipeline {
        let slotConfig = await MainActor.run { settings.slot(at: slotIndex) }
        let basePort = await MainActor.run { settings.port }
        let displayCount = await MainActor.run { settings.displayCount }
        let slotPort = slotConfig.port(basePort: basePort)
        let shouldAudio = await MainActor.run { settings.shouldStreamAudio(to: slotIndex) }

        let pipeline = DisplaySlotPipeline(slotIndex: slotIndex)

        do {
            // 1. Virtual display
            let manager = VirtualDisplayManager()
            pipeline.virtualDisplayManager = manager
            let displayName = displayCount == 1 ? "SideScreen" : "SideScreen \(slotIndex + 1)"
            let size = slotConfig.resolutionSize
            try manager.createDisplay(
                width: size.width,
                height: size.height,
                refreshRate: slotConfig.refreshRate,
                hiDPI: slotConfig.hiDPI,
                name: displayName,
                serialNum: UInt32(slotIndex + 1)
            )
            try? manager.disableMirrorMode()

            await MainActor.run {
                if self.settings.slotStatuses.indices.contains(slotIndex) {
                    self.settings.slotStatuses[slotIndex].displayCreated = true
                    self.settings.refreshAggregateRuntimeState()
                }
            }

            try? await Task.sleep(nanoseconds: 450_000_000)
            manager.restoreDisplayPosition(slotIndex: slotIndex)

            // 2. Capture pipeline (with ScreenCaptureKit system audio when enabled)
            let capture = try await makeCapture(for: manager, slotIndex: slotIndex, config: slotConfig, capturesAudio: shouldAudio)
            pipeline.screenCapture = capture
            pipeline.lastAppliedRefreshRate = slotConfig.effectiveRefreshRate

            // 3. Streaming server
            let server = StreamingServer(port: slotPort)
            pipeline.streamingServer = server
            server.touchEnabled = slotConfig.touchEnabled
            server.audioEnabled = shouldAudio
            server.allowedClientKey = slotConfig.assignedDeviceId.isEmpty ? nil : slotConfig.assignedDeviceId

            if slotConfig.connectionMode == .wireless {
                server.expectedAuthToken = WirelessAuth.loadOrCreate()
                configurePairingCode(on: server, slotIndex: slotIndex)
                server.onWirelessClientPaired = { [weak self, weak pipeline] deviceName in
                    guard let self = self else { return }
                    pipeline?.currentWirelessDevice = deviceName
                    Task { @MainActor in
                        self.pairedDeviceStore.upsert(name: deviceName, lastConnected: Date())
                        if self.settings.slotStatuses.indices.contains(slotIndex) {
                            self.settings.slotStatuses[slotIndex].connectedDeviceName = deviceName
                            self.settings.refreshAggregateRuntimeState()
                        }
                    }
                }
            }

            configureDisplayGeometry(on: server, for: manager, config: slotConfig)

            server.onClientIdentified = { [weak self] name in
                guard let self = self else { return }
                Task { @MainActor in
                    if self.settings.slotStatuses.indices.contains(slotIndex) {
                        self.settings.slotStatuses[slotIndex].connectedDeviceName = name
                        self.settings.slotStatuses[slotIndex].lastPinNotice = nil
                        self.settings.refreshAggregateRuntimeState()
                    }
                }
            }

            server.onClientRejectedByPin = { [weak self] rejectedName in
                guard let self = self else { return }
                Task { @MainActor in
                    if self.settings.slotStatuses.indices.contains(slotIndex) {
                        let pinnedName = self.settings.slot(at: slotIndex).assignedDeviceName
                        self.settings.slotStatuses[slotIndex].lastPinNotice =
                            "Declined \(rejectedName) — reserved for \(pinnedName.isEmpty ? "assigned tablet" : pinnedName)."
                    }
                }
            }

            server.onPrepareForClient = { [weak self] key, name in
                guard let self = self, slotIndex == 0, let key = key else { return true }
                // Only apply global auto-profile on slot 0 when Automatic (unpinned)
                let isPinned = self.settings.slot(at: 0).isPinned
                guard !isPinned else { return true }
                Task { @MainActor in
                    await self.prepareProfileForSlotZero(key: key, name: name)
                }
                return false
            }

            server.onClientConnected = { [weak self, weak pipeline] in
                guard let self = self else { return }
                pipeline?.screenCapture?.requestKeyframeOrReplayCachedFrame(force: true)
                Task { @MainActor in
                    if self.settings.slotStatuses.indices.contains(slotIndex) {
                        self.settings.slotStatuses[slotIndex].clientConnected = true
                        self.settings.slotStatuses[slotIndex].audioStreaming = self.settings.shouldStreamAudio(to: slotIndex)
                        self.settings.refreshAggregateRuntimeState()
                    }
                }
            }

            server.onCodecNegotiated = { [weak self, weak pipeline, weak server] codec in
                guard let self = self, let pipeline = pipeline, let capture = pipeline.screenCapture else { return }
                capture.negotiate(
                    codec: codec,
                    clientLimit: server?.clientDecodeLimits,
                    clientLimitTable: server?.clientDecodeLimitTable
                )
                let enc = capture.encodeSize(for: codec)
                let currentConfig = self.settings.slot(at: slotIndex)
                let desktop = currentConfig.resolutionSize
                server?.setDesktopSize(width: desktop.width, height: desktop.height)
                server?.setDisplaySize(
                    width: enc.width,
                    height: enc.height,
                    rotation: currentConfig.rotation,
                    flipHorizontal: currentConfig.flipHorizontal,
                    flipVertical: currentConfig.flipVertical
                )
            }

            server.onKeyframeRequested = { [weak pipeline] force in
                pipeline?.screenCapture?.requestKeyframeOrReplayCachedFrame(force: force)
            }

            server.onClientDisconnected = { [weak self, weak pipeline] in
                guard let self = self else { return }
                Task { @MainActor in
                    if slotIndex == 0 {
                        self.closeActiveProfileForSlotZero()
                    }
                    if let name = pipeline?.currentWirelessDevice {
                        self.pairedDeviceStore.upsert(name: name, lastConnected: Date())
                        pipeline?.currentWirelessDevice = nil
                    }
                    if self.settings.slotStatuses.indices.contains(slotIndex) {
                        self.settings.slotStatuses[slotIndex].clientConnected = false
                        self.settings.slotStatuses[slotIndex].connectedDeviceName = nil
                        self.settings.slotStatuses[slotIndex].currentFPS = 0
                        self.settings.slotStatuses[slotIndex].currentBitrate = 0
                        self.settings.slotStatuses[slotIndex].audioStreaming = false
                        self.settings.refreshAggregateRuntimeState()
                    }
                }
            }

            pipeline.touchProcessor.onMissingAccessibilityPermission = { [weak self] in
                Task { @MainActor in
                    self?.settings.hasAccessibilityPermission = false
                }
            }

            server.onTouchEvent = { [weak self, weak pipeline] x, y, action, pointerCount, x2, y2 in
                guard let self = self,
                      let pipeline = pipeline,
                      self.settings.slot(at: slotIndex).touchEnabled,
                      let displayID = pipeline.virtualDisplayManager?.displayID else { return }
                pipeline.touchProcessor.handleTouch(
                    displayID: displayID,
                    x: x,
                    y: y,
                    action: action,
                    pointerCount: pointerCount,
                    x2: x2,
                    y2: y2
                )
            }

            server.onStats = { [weak self] fps, mbps in
                Task { @MainActor in
                    guard let self = self, self.settings.slotStatuses.indices.contains(slotIndex) else { return }
                    self.settings.slotStatuses[slotIndex].currentFPS = fps
                    self.settings.slotStatuses[slotIndex].currentBitrate = mbps
                    self.settings.refreshAggregateRuntimeState()
                }
            }

            capture.onAudioFrame = { [weak server] pcmData, sampleRate, channels in
                server?.sendAudioFrame(pcmData, sampleRate: sampleRate, channels: channels)
            }

            try await server.start()
            capture.startStreaming(
                to: server,
                bitrateMbps: slotConfig.effectiveBitrate,
                quality: slotConfig.effectiveQuality,
                gamingBoost: slotConfig.gamingBoost,
                frameRate: slotConfig.effectiveRefreshRate
            )

            return pipeline
        } catch {
            pipeline.tearDown(saveDisplayPosition: false)
            await MainActor.run {
                self.resetStatus(for: slotIndex)
                self.settings.refreshAggregateRuntimeState()
            }
            throw error
        }
    }

    private func makeCapture(
        for manager: VirtualDisplayManager,
        slotIndex: Int,
        config: DisplaySlotConfig,
        capturesAudio: Bool
    ) async throws -> ScreenCapture {
        if !manager.verifyDisplayRegistered() {
            debugLog("WARNING: Virtual display (slot \(slotIndex + 1)) not found in online list")
        }
        guard let displayID = manager.displayID else {
            throw NSError(
                domain: "SideScreen.Startup",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Virtual display \(slotIndex + 1) was created without a display ID."]
            )
        }
        let capture = try await ScreenCapture()
        capture.capturesAudio = capturesAudio
        capture.onCaptureMethodChanged = { [weak self] method in
            Task { @MainActor in
                guard let self = self, self.settings.slotStatuses.indices.contains(slotIndex) else { return }
                self.settings.slotStatuses[slotIndex].captureMethod = method
                self.settings.refreshAggregateRuntimeState()
            }
        }
        try await capture.setupForVirtualDisplay(displayID, refreshRate: config.effectiveRefreshRate)
        return capture
    }

    private func configureDisplayGeometry(on server: StreamingServer?, for manager: VirtualDisplayManager, config: DisplaySlotConfig) {
        guard let displayID = manager.displayID else { return }
        let desktop = config.resolutionSize
        let initialEncode = ScreenCapture.physicalSize(for: displayID)
        server?.setDesktopSize(width: desktop.width, height: desktop.height)
        server?.setDisplaySize(
            width: initialEncode.width,
            height: initialEncode.height,
            rotation: config.rotation,
            flipHorizontal: config.flipHorizontal,
            flipVertical: config.flipVertical
        )
    }

    // MARK: - Per-Tablet Profiles (Slot 0)

    @MainActor
    private func prepareProfileForSlotZero(key: String, name: String) async {
        guard let pipeline = pipelines[0], let server = pipeline.streamingServer else { return }
        defer { server.resumeProtocolStartup() }

        pipeline.virtualDisplayManager?.saveDisplayPosition(slotIndex: 0)
        syncCurrentProfile()

        let current = settings.profileSettings
        let stored = deviceProfileStore.profile(id: key)
        let displayName = name.isEmpty ? (stored?.name ?? "Tablet") : name
        pipeline.activeProfileKey = key
        deviceProfileStore.save(DeviceProfile(id: key, name: displayName, lastConnected: Date(), settings: stored?.settings ?? current))

        guard let target = stored?.settings, target != current else { return }

        pipeline.isSwitchingProfile = true
        defer { pipeline.isSwitchingProfile = false }
        settings.apply(target)

        if target.displayShape != current.displayShape {
            pipeline.lastAppliedRefreshRate = settings.slot(at: 0).effectiveRefreshRate
            do {
                try await rebuildDisplay(for: pipeline, server: server)
            } catch {
                debugLog("❌ Profile switch failed: \(error) — stopping server")
                stopServer()
            }
        } else if target.positionX != current.positionX || target.positionY != current.positionY {
            pipeline.virtualDisplayManager?.restoreDisplayPosition(slotIndex: 0)
        }
    }

    @MainActor
    private func rebuildDisplay(for pipeline: DisplaySlotPipeline, server: StreamingServer) async throws {
        guard let manager = pipeline.virtualDisplayManager else { return }
        let slotIndex = pipeline.slotIndex
        let config = settings.slot(at: slotIndex)
        let shouldAudio = settings.shouldStreamAudio(to: slotIndex)

        pipeline.screenCapture?.stopStreaming()
        pipeline.screenCapture = nil

        let size = config.resolutionSize
        let displayName = settings.displayCount == 1 ? "SideScreen" : "SideScreen \(slotIndex + 1)"
        try manager.createDisplay(
            width: size.width,
            height: size.height,
            refreshRate: config.refreshRate,
            hiDPI: config.hiDPI,
            name: displayName,
            serialNum: UInt32(slotIndex + 1)
        )
        try? manager.disableMirrorMode()
        try? await Task.sleep(nanoseconds: 450_000_000)
        manager.restoreDisplayPosition(slotIndex: slotIndex)

        let capture = try await makeCapture(for: manager, slotIndex: slotIndex, config: config, capturesAudio: shouldAudio)
        guard pipeline.streamingServer === server else { return }
        capture.onAudioFrame = { [weak server] pcm, sr, ch in
            server?.sendAudioFrame(pcm, sampleRate: sr, channels: ch)
        }
        pipeline.screenCapture = capture
        configureDisplayGeometry(on: server, for: manager, config: config)
        capture.startStreaming(
            to: server,
            bitrateMbps: config.effectiveBitrate,
            quality: config.effectiveQuality,
            gamingBoost: config.gamingBoost,
            frameRate: config.effectiveRefreshRate
        )
    }

    private func closeActiveProfileForSlotZero() {
        guard let pipeline = pipelines[0], pipeline.activeProfileKey != nil else { return }
        if !pipeline.isSwitchingProfile {
            pipeline.virtualDisplayManager?.saveDisplayPosition(slotIndex: 0)
        }
        syncCurrentProfile()
        pipeline.activeProfileKey = nil
    }

    private func syncCurrentProfile() {
        guard let key = pipelines[0]?.activeProfileKey ?? deviceProfileStore.mostRecent()?.id else { return }
        deviceProfileStore.updateSettings(settings.profileSettings, for: key)
    }

    // MARK: - Pairing Code Rotation

    private func configurePairingCode(on server: StreamingServer, slotIndex: Int) {
        rotatePairingCode(on: server, slotIndex: slotIndex)
        server.pairingMacName = Host.current().localizedName ?? "Mac"
        server.onPairingSuccess = { [weak self, weak server] deviceName in
            guard let self = self, let server = server else { return }
            self.rotatePairingCode(on: server, slotIndex: slotIndex)
            Task { @MainActor in
                self.pairedDeviceStore.upsert(name: deviceName, lastConnected: Date())
            }
        }
        server.onPairingCodeExhausted = { [weak self, weak server] in
            guard let server = server else { return }
            self?.rotatePairingCode(on: server, slotIndex: slotIndex)
        }
    }

    private func rotatePairingCode(on server: StreamingServer, slotIndex: Int) {
        let code = PairingCode.generate()
        server.expectedPairingCode = code
        Task { @MainActor in
            guard self.settings.isRunning || self.isStartingServer else { return }
            if self.settings.slotStatuses.indices.contains(slotIndex) {
                self.settings.slotStatuses[slotIndex].pairingCode = code
                self.settings.refreshAggregateRuntimeState()
            }
        }
    }

    // MARK: - Teardown

    @MainActor
    private func resetStatus(for slotIndex: Int) {
        guard settings.slotStatuses.indices.contains(slotIndex) else { return }
        settings.slotStatuses[slotIndex] = DisplaySlotRuntimeStatus(id: slotIndex)
    }

    @MainActor
    private func tearDownAllPipelines(saveDisplayPosition: Bool) {
        for timer in refreshRateDebounceTimers.values {
            timer.cancel()
        }
        refreshRateDebounceTimers.removeAll()

        for index in pipelines.keys.sorted() {
            pipelines[index]?.tearDown(saveDisplayPosition: saveDisplayPosition)
        }
        pipelines.removeAll()

        for index in settings.slotStatuses.indices {
            settings.slotStatuses[index] = DisplaySlotRuntimeStatus(id: index)
        }
        settings.isRunning = false
        settings.refreshAggregateRuntimeState()
    }

    @MainActor
    func stopServer() {
        tearDownAllPipelines(saveDisplayPosition: true)
        syncCurrentProfile()
        print("⏹️ Server stopped")
    }

    func applicationWillTerminate(_ notification: Notification) {
        for index in pipelines.keys.sorted() {
            pipelines[index]?.tearDown(saveDisplayPosition: true)
        }
        pipelines.removeAll()
        cancellables.removeAll()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

// MARK: - Menu Bar Quick Actions

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let statusTitle: String
        if settings.isRunning {
            let connected = settings.connectedDisplayCount
            let total = settings.displayCount
            if connected > 0 {
                if total == 1 {
                    let device = settings.slotStatuses[0].connectedDeviceName ?? "Tablet"
                    statusTitle = "● Connected — \(device)"
                } else {
                    statusTitle = "● Streaming — \(connected) of \(total) displays"
                }
            } else {
                statusTitle = total == 1
                    ? "○ Waiting for tablet (port \(settings.port))"
                    : "○ Waiting for \(total) tablets (ports \(settings.port)–\(settings.port + UInt16(total - 1)))"
            }
        } else {
            statusTitle = "○ Stopped"
        }

        let statusLine = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())

        let toggle = NSMenuItem(
            title: settings.isRunning ? "Stop Streaming" : "Start Streaming",
            action: #selector(toggleServerFromMenu),
            keyEquivalent: "t"
        )
        toggle.target = self
        toggle.isEnabled = settings.isRunning || settings.hasScreenRecordingPermission
        menu.addItem(toggle)

        // Quick Sound to Tablet toggle right from the menu bar
        let audioItem = NSMenuItem(
            title: "Sound to Tablet",
            action: #selector(toggleAudioFromMenu),
            keyEquivalent: ""
        )
        audioItem.target = self
        audioItem.state = settings.audioEnabled ? .on : .off
        menu.addItem(audioItem)

        // Primary connection mode submenu
        let modeMenu = NSMenu()
        modeMenu.autoenablesItems = false
        let usb = NSMenuItem(title: "USB-C Cable", action: #selector(selectUSBMode), keyEquivalent: "")
        usb.target = self
        usb.state = settings.slot(at: 0).connectionMode == .usb ? .on : .off
        modeMenu.addItem(usb)

        let wireless = NSMenuItem(title: "Wi-Fi Wireless", action: #selector(selectWirelessMode), keyEquivalent: "")
        wireless.target = self
        wireless.state = settings.slot(at: 0).connectionMode == .wireless ? .on : .off
        modeMenu.addItem(wireless)

        let modeItem = NSMenuItem(
            title: settings.displayCount == 1 ? "Connection Mode" : "Display 1 Mode",
            action: nil,
            keyEquivalent: ""
        )
        modeItem.submenu = modeMenu
        menu.addItem(modeItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Open Side Screen…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Side Screen", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }
}
