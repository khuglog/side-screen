import Foundation
import Combine

class DisplaySettings: ObservableObject {
    private let defaults = UserDefaults.standard
    private let keyPrefix = "SideScreen_"
    private var isSyncingSlotZero = false

    // MARK: - Primary Slot 0 Mirrors (preserved for compatibility & UserDefaults migration)

    @Published var resolution: String {
        didSet {
            save("resolution", resolution)
            mirrorToSlotZero { $0.resolution = resolution }
        }
    }
    @Published var refreshRate: Int {
        didSet {
            save("refreshRate", refreshRate)
            mirrorToSlotZero { $0.refreshRate = refreshRate }
        }
    }
    @Published var hiDPI: Bool {
        didSet {
            save("hiDPI", hiDPI)
            mirrorToSlotZero { $0.hiDPI = hiDPI }
        }
    }
    @Published var bitrate: Int {
        didSet {
            save("bitrate", bitrate)
            mirrorToSlotZero { $0.bitrate = bitrate }
        }
    }
    @Published var quality: String {
        didSet {
            save("quality", quality)
            mirrorToSlotZero { $0.quality = quality }
        }
    }
    @Published var gamingBoost: Bool {
        didSet {
            save("gamingBoost", gamingBoost)
            mirrorToSlotZero { $0.gamingBoost = gamingBoost }
        }
    }
    @Published var port: UInt16 {
        didSet { save("port", Int(port)) }
    }
    @Published var rotation: Int {
        didSet {
            save("rotation", rotation)
            mirrorToSlotZero { $0.rotation = rotation }
        }
    }
    @Published var flipHorizontal: Bool {
        didSet {
            save("flipHorizontal", flipHorizontal)
            mirrorToSlotZero { $0.flipHorizontal = flipHorizontal }
        }
    }
    @Published var flipVertical: Bool {
        didSet {
            save("flipVertical", flipVertical)
            mirrorToSlotZero { $0.flipVertical = flipVertical }
        }
    }
    @Published var showAllResolutions: Bool {
        didSet { save("showAllResolutions", showAllResolutions) }
    }
    @Published var customWidth: Int {
        didSet { save("customWidth", customWidth) }
    }
    @Published var customHeight: Int {
        didSet { save("customHeight", customHeight) }
    }
    @Published var touchEnabled: Bool {
        didSet {
            save("touchEnabled", touchEnabled)
            mirrorToSlotZero { $0.touchEnabled = touchEnabled }
        }
    }
    @Published var connectionMode: ConnectionMode {
        didSet {
            save("connectionMode", connectionMode.rawValue)
            mirrorToSlotZero { $0.connectionMode = connectionMode }
        }
    }
    @Published var autoStartStreamingOnLaunch: Bool {
        didSet { save("autoStartStreamingOnLaunch", autoStartStreamingOnLaunch) }
    }
    @Published var startupMode: ConnectionMode {
        didSet { save("startupMode", startupMode.rawValue) }
    }

    // MARK: - Multi-Display & Audio Settings (All Unlocked — Unified Edition)

    @Published var displayCount: Int {
        didSet {
            let clamped = max(1, min(DisplaySlotConfig.maxDisplays, displayCount))
            if clamped != displayCount {
                displayCount = clamped
                return
            }
            save("displayCount", clamped)
            if selectedDisplayIndex >= clamped {
                selectedDisplayIndex = clamped - 1
            }
        }
    }

    @Published var selectedDisplayIndex: Int = 0

    @Published var displaySlots: [DisplaySlotConfig] {
        didSet { saveSlots(displaySlots) }
    }

    @Published var audioEnabled: Bool {
        didSet { save("audioEnabled", audioEnabled) }
    }

    /// `-1` streams Mac audio to all connected tablets; `0`, `1`, or `2` targets one specific display slot.
    @Published var audioTargetDisplayIndex: Int {
        didSet { save("audioTargetDisplayIndex", audioTargetDisplayIndex) }
    }

    // MARK: - Runtime State (Not Persisted)

    @Published var displayCreated = false
    @Published var clientConnected = false
    @Published var currentWirelessDevice: String?
    @Published var pairingCode: String?
    @Published var hasScreenRecordingPermission = false
    @Published var hasAccessibilityPermission = false
    @Published var displaysHaveSeparateSpaces = true
    @Published var adbInstalled = false
    @Published var adbReverseConfigured = false
    @Published var usbDeviceConnected = false
    @Published var wifiConnected = false
    @Published var listeningAddress: String?
    @Published var isRunning = false
    @Published var currentFPS: Double = 0
    @Published var currentBitrate: Double = 0
    @Published var captureMethod: String = "Idle"

    @Published var slotStatuses: [DisplaySlotRuntimeStatus] = [
        DisplaySlotRuntimeStatus(id: 0),
        DisplaySlotRuntimeStatus(id: 1),
        DisplaySlotRuntimeStatus(id: 2)
    ]

    var onToggleServer: (() -> Void)?
    var onSlotConfigChanged: ((_ slotIndex: Int, _ previous: DisplaySlotConfig, _ updated: DisplaySlotConfig) -> Void)?

    init() {
        let res = defaults.string(forKey: keyPrefix + "resolution") ?? "1920x1200"
        let rate = defaults.object(forKey: keyPrefix + "refreshRate") as? Int ?? 60
        let hidpi = defaults.bool(forKey: keyPrefix + "hiDPI")
        let br = defaults.object(forKey: keyPrefix + "bitrate") as? Int ?? 1000
        let qual = defaults.string(forKey: keyPrefix + "quality") ?? "ultralow"
        let boost = defaults.bool(forKey: keyPrefix + "gamingBoost")
        let savedPort = UInt16(defaults.object(forKey: keyPrefix + "port") as? Int ?? 54321)
        let rot = defaults.object(forKey: keyPrefix + "rotation") as? Int ?? 0
        let flipH = defaults.bool(forKey: keyPrefix + "flipHorizontal")
        let flipV = defaults.bool(forKey: keyPrefix + "flipVertical")
        let showAll = defaults.bool(forKey: keyPrefix + "showAllResolutions")
        let custW = defaults.object(forKey: keyPrefix + "customWidth") as? Int ?? 1920
        let custH = defaults.object(forKey: keyPrefix + "customHeight") as? Int ?? 1200
        let touch = defaults.object(forKey: keyPrefix + "touchEnabled") as? Bool ?? true
        let modeRaw = defaults.string(forKey: keyPrefix + "connectionMode") ?? ConnectionMode.usb.rawValue
        let connMode = ConnectionMode(rawValue: modeRaw) ?? .usb
        let autoStart = defaults.object(forKey: keyPrefix + "autoStartStreamingOnLaunch") as? Bool ?? false
        let startupRaw = defaults.string(forKey: keyPrefix + "startupMode") ?? modeRaw
        let startMode = ConnectionMode(rawValue: startupRaw) ?? .usb
        let count = max(1, min(DisplaySlotConfig.maxDisplays, defaults.object(forKey: keyPrefix + "displayCount") as? Int ?? 1))
        let audioOn = defaults.bool(forKey: keyPrefix + "audioEnabled")
        let audioTarget = defaults.object(forKey: keyPrefix + "audioTargetDisplayIndex") as? Int ?? -1

        self.resolution = res
        self.refreshRate = rate
        self.hiDPI = hidpi
        self.bitrate = br
        self.quality = qual
        self.gamingBoost = boost
        self.port = savedPort
        self.rotation = rot
        self.flipHorizontal = flipH
        self.flipVertical = flipV
        self.showAllResolutions = showAll
        self.customWidth = custW
        self.customHeight = custH
        self.touchEnabled = touch
        self.connectionMode = connMode
        self.autoStartStreamingOnLaunch = autoStart
        self.startupMode = startMode
        self.displayCount = count
        self.audioEnabled = audioOn
        self.audioTargetDisplayIndex = audioTarget

        var loadedSlots: [DisplaySlotConfig]
        if let data = defaults.data(forKey: keyPrefix + "displaySlots"),
           let decoded = try? JSONDecoder().decode([DisplaySlotConfig].self, from: data),
           decoded.count == DisplaySlotConfig.maxDisplays {
            loadedSlots = decoded
        } else {
            loadedSlots = (0..<DisplaySlotConfig.maxDisplays).map { DisplaySlotConfig.makeDefault(id: $0) }
        }
        // Keep Slot 0 aligned with legacy keys on startup
        loadedSlots[0].resolution = res
        loadedSlots[0].refreshRate = rate
        loadedSlots[0].hiDPI = hidpi
        loadedSlots[0].bitrate = br
        loadedSlots[0].quality = qual
        loadedSlots[0].gamingBoost = boost
        loadedSlots[0].rotation = rot
        loadedSlots[0].flipHorizontal = flipH
        loadedSlots[0].flipVertical = flipV
        loadedSlots[0].touchEnabled = touch
        loadedSlots[0].connectionMode = connMode
        self.displaySlots = loadedSlots

        print("Loaded settings: \(count) display(s), primary \(res) @ \(rate)Hz, audio=\(audioOn)")
    }

    private func save(_ key: String, _ value: Any) {
        defaults.set(value, forKey: keyPrefix + key)
    }

    private func saveSlots(_ slots: [DisplaySlotConfig]) {
        if let data = try? JSONEncoder().encode(slots) {
            defaults.set(data, forKey: keyPrefix + "displaySlots")
        }
    }

    private func mirrorToSlotZero(_ update: (inout DisplaySlotConfig) -> Void) {
        guard !isSyncingSlotZero, !displaySlots.isEmpty else { return }
        isSyncingSlotZero = true
        defer { isSyncingSlotZero = false }
        let old = displaySlots[0]
        var copy = old
        update(&copy)
        if copy != old {
            displaySlots[0] = copy
            onSlotConfigChanged?(0, old, copy)
        }
    }

    /// Update a specific display slot cleanly and notify live observers.
    func updateSlot(_ index: Int, _ mutate: (inout DisplaySlotConfig) -> Void) {
        guard displaySlots.indices.contains(index) else { return }
        let old = displaySlots[index]
        var updated = old
        mutate(&updated)
        guard updated != old else { return }

        isSyncingSlotZero = true
        displaySlots[index] = updated
        if index == 0 {
            if resolution != updated.resolution { resolution = updated.resolution }
            if refreshRate != updated.refreshRate { refreshRate = updated.refreshRate }
            if hiDPI != updated.hiDPI { hiDPI = updated.hiDPI }
            if bitrate != updated.bitrate { bitrate = updated.bitrate }
            if quality != updated.quality { quality = updated.quality }
            if gamingBoost != updated.gamingBoost { gamingBoost = updated.gamingBoost }
            if rotation != updated.rotation { rotation = updated.rotation }
            if flipHorizontal != updated.flipHorizontal { flipHorizontal = updated.flipHorizontal }
            if flipVertical != updated.flipVertical { flipVertical = updated.flipVertical }
            if touchEnabled != updated.touchEnabled { touchEnabled = updated.touchEnabled }
            if connectionMode != updated.connectionMode { connectionMode = updated.connectionMode }
        }
        isSyncingSlotZero = false

        onSlotConfigChanged?(index, old, updated)
    }

    func slot(at index: Int) -> DisplaySlotConfig {
        guard displaySlots.indices.contains(index) else {
            return DisplaySlotConfig.makeDefault(id: index)
        }
        return displaySlots[index]
    }

    func status(at index: Int) -> DisplaySlotRuntimeStatus {
        guard slotStatuses.indices.contains(index) else {
            return DisplaySlotRuntimeStatus(id: index)
        }
        return slotStatuses[index]
    }

    var activeSlots: [DisplaySlotConfig] {
        Array(displaySlots.prefix(displayCount))
    }

    var activeStatuses: [DisplaySlotRuntimeStatus] {
        Array(slotStatuses.prefix(displayCount))
    }

    var connectedDisplayCount: Int {
        activeStatuses.filter(\.clientConnected).count
    }

    var anyWirelessEnabled: Bool {
        activeSlots.contains { $0.connectionMode == .wireless }
    }

    var anyUSBEnabled: Bool {
        activeSlots.contains { $0.connectionMode == .usb }
    }

    var activeUSBPorts: [UInt16] {
        activeSlots
            .filter { $0.connectionMode == .usb }
            .map { $0.port(basePort: port) }
    }

    var activeWirelessSlots: [DisplaySlotConfig] {
        activeSlots.filter { $0.connectionMode == .wireless }
    }

    func shouldStreamAudio(to slotIndex: Int) -> Bool {
        guard audioEnabled else { return false }
        if audioTargetDisplayIndex < 0 { return true }
        return audioTargetDisplayIndex == slotIndex
    }

    func refreshAggregateRuntimeState() {
        let active = activeStatuses
        displayCreated = active.contains(where: \.displayCreated)
        clientConnected = active.contains(where: \.clientConnected)
        currentFPS = active.filter(\.clientConnected).map(\.currentFPS).max() ?? 0
        currentBitrate = active.filter(\.clientConnected).reduce(0) { $0 + $1.currentBitrate }
        captureMethod = active.first(where: \.displayCreated)?.captureMethod ?? "Idle"
        currentWirelessDevice = active.first(where: { $0.clientConnected && $0.connectedDeviceName != nil })?.connectedDeviceName
        pairingCode = active.first(where: { $0.pairingCode != nil })?.pairingCode
    }

    // MARK: - Profile Settings (Slot 0)

    var profileSettings: ProfileSettings {
        let hasPosition = defaults.bool(forKey: keyPrefix + "hasPosition")
        return ProfileSettings(
            resolution: resolution,
            refreshRate: refreshRate,
            hiDPI: hiDPI,
            rotation: rotation,
            flipHorizontal: flipHorizontal,
            flipVertical: flipVertical,
            bitrate: bitrate,
            quality: quality,
            gamingBoost: gamingBoost,
            touchEnabled: touchEnabled,
            positionX: hasPosition ? defaults.integer(forKey: keyPrefix + "positionX") : nil,
            positionY: hasPosition ? defaults.integer(forKey: keyPrefix + "positionY") : nil
        )
    }

    func apply(_ profile: ProfileSettings) {
        updateSlot(0) { slot in
            slot.resolution = profile.resolution
            slot.refreshRate = profile.refreshRate
            slot.hiDPI = profile.hiDPI
            slot.rotation = profile.rotation
            slot.flipHorizontal = profile.flipHorizontal
            slot.flipVertical = profile.flipVertical
            slot.bitrate = profile.bitrate
            slot.quality = profile.quality
            slot.gamingBoost = profile.gamingBoost
            slot.touchEnabled = profile.touchEnabled
        }
        if let x = profile.positionX, let y = profile.positionY {
            save("positionX", x)
            save("positionY", y)
            save("hasPosition", true)
        } else {
            defaults.removeObject(forKey: keyPrefix + "hasPosition")
        }
    }

    // MARK: - Resolution Catalog

    struct ResolutionGroup: Identifiable {
        let id = UUID()
        let name: String
        let ratio: String
        let resolutions: [String]
    }

    static let resolutionGroups: [ResolutionGroup] = [
        ResolutionGroup(name: "16:10", ratio: "Widescreen", resolutions: [
            "1280x800", "1440x900", "1680x1050", "1920x1200", "2304x1440", "2560x1600"
        ]),
        ResolutionGroup(name: "16:9", ratio: "HD / 4K", resolutions: [
            "1280x720", "1366x768", "1600x900", "1920x1080", "2560x1440", "3840x2160"
        ]),
        ResolutionGroup(name: "4:3", ratio: "Classic", resolutions: [
            "1024x768", "1280x960", "1600x1200"
        ]),
        ResolutionGroup(name: "3:2", ratio: "Surface / Pixel", resolutions: [
            "1920x1280", "2160x1440", "2736x1824"
        ]),
        ResolutionGroup(name: "5:3", ratio: "Tablet Wide", resolutions: [
            "2000x1200", "2560x1536", "2800x1680"
        ]),
        ResolutionGroup(name: "4:3", ratio: "iPad Ratio", resolutions: [
            "2048x1536", "2224x1668", "2388x1668", "2732x2048"
        ])
    ]

    static let commonResolutions = [
        "1920x1080", "1920x1200", "2560x1440", "2560x1600"
    ]

    static var allResolutions: [String] {
        resolutionGroups.flatMap { $0.resolutions }
    }

    static func aspectBadge(for resolution: String) -> String {
        for group in resolutionGroups where group.resolutions.contains(resolution) {
            return group.name
        }
        return "Custom"
    }

    var effectiveBitrate: Int { gamingBoost ? 1000 : bitrate }
    var effectiveQuality: String { gamingBoost ? "ultralow" : quality }
    var effectiveRefreshRate: Int { gamingBoost ? 120 : refreshRate }

    func toggleServer() {
        onToggleServer?()
    }

    func resetToDefaults() {
        let keys = [
            "resolution", "refreshRate", "hiDPI", "bitrate", "quality",
            "gamingBoost", "port", "rotation", "flipHorizontal", "flipVertical", "showAllResolutions",
            "customWidth", "customHeight", "touchEnabled", "autoStartStreamingOnLaunch", "startupMode",
            "displayCount", "displaySlots", "audioEnabled", "audioTargetDisplayIndex", "connectionMode"
        ]
        for key in keys {
            defaults.removeObject(forKey: keyPrefix + key)
        }

        isSyncingSlotZero = true
        displayCount = 1
        selectedDisplayIndex = 0
        displaySlots = (0..<DisplaySlotConfig.maxDisplays).map { DisplaySlotConfig.makeDefault(id: $0) }
        resolution = "1920x1200"
        refreshRate = 60
        hiDPI = false
        bitrate = 1000
        quality = "ultralow"
        gamingBoost = false
        port = 54321
        rotation = 0
        flipHorizontal = false
        flipVertical = false
        showAllResolutions = false
        customWidth = 1920
        customHeight = 1200
        touchEnabled = true
        connectionMode = .usb
        autoStartStreamingOnLaunch = false
        startupMode = .usb
        audioEnabled = false
        audioTargetDisplayIndex = -1
        isSyncingSlotZero = false

        print("Settings reset to defaults")
    }

    var resolutionSize: (width: Int, height: Int) {
        slot(at: 0).resolutionSize
    }

    static func isValidCustomResolution(width: Int, height: Int) -> Bool {
        width >= 640 && width <= 7680 && height >= 480 && height <= 4320
    }

    func applyCustomResolution(to slotIndex: Int = 0) {
        if DisplaySettings.isValidCustomResolution(width: customWidth, height: customHeight) {
            updateSlot(slotIndex) { $0.resolution = "\(customWidth)x\(customHeight)" }
        }
    }
}
