import Cocoa
import SwiftUI

// MARK: - Brand Palette Tokens (synced with DESIGN.md)

private enum BrandColor {
    static let primary = Color(red: 0.145, green: 0.388, blue: 0.922)       // #2563EB
    static let primaryBright = Color(red: 0.231, green: 0.510, blue: 0.965) // #3B82F6
    static let live = Color(red: 0.133, green: 0.773, blue: 0.369)          // #22C55E
    static let warn = Color(red: 0.961, green: 0.620, blue: 0.043)          // #F59E0B
    static let danger = Color(red: 0.937, green: 0.267, blue: 0.267)        // #EF4444
}

// MARK: - Surface Primitives

struct FrostedGroupBox<Content: View, Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var icon: String?
    @ViewBuilder let content: Content
    @ViewBuilder let trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(BrandColor.primaryBright)
                        .frame(width: 18)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                }
                Spacer(minLength: 8)
                trailing
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.ultraThinMaterial)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
    }
}

extension FrostedGroupBox where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, icon: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.content = content()
        self.trailing = EmptyView()
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

// MARK: - Navigation Model (5 Focused Destinations)

enum SettingsPane: String, CaseIterable, Identifiable {
    case home, displays, audioTouch, wireless, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .displays: return "Displays"
        case .audioTouch: return "Audio & Touch"
        case .wireless: return "Wireless"
        case .settings: return "Settings"
        }
    }

    var subtitle: String {
        switch self {
        case .home: return "Live status, quick connection, and active tablets"
        case .displays: return "Multi-display layout, sharpness, rotation, and smoothness"
        case .audioTouch: return "Stream Mac audio and touch gestures to your tablets"
        case .wireless: return "QR pairing, one-time codes, and paired tablets"
        case .settings: return "Startup behavior, updates, and app info"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .displays: return "display.2"
        case .audioTouch: return "speaker.wave.2.fill"
        case .wireless: return "wifi"
        case .settings: return "gearshape.fill"
        }
    }
}

// MARK: - Main Settings Window View

struct SettingsView: View {
    @ObservedObject var settings: DisplaySettings
    @ObservedObject var updater = AppUpdater.shared
    @State private var pane: SettingsPane = .home
    @State private var showResetConfirmation = false
    @State private var showDiagnostics = false
    @State private var customWidthText = ""
    @State private var customHeightText = ""
    @State private var daemonEnabled = false
    @State private var copiedADBCommand = false

    private var customWidthValue: Int? { Int(customWidthText.trimmingCharacters(in: .whitespaces)) }
    private var customHeightValue: Int? { Int(customHeightText.trimmingCharacters(in: .whitespaces)) }
    private var customResolutionValid: Bool {
        guard let w = customWidthValue, let h = customHeightValue else { return false }
        return DisplaySettings.isValidCustomResolution(width: w, height: h)
    }

    static let sidebarWidth: CGFloat = 224
    static let contentWidth: CGFloat = 536
    static let windowHeight: CGFloat = 740
    static var windowSize: NSSize { NSSize(width: sidebarWidth + 1 + contentWidth, height: windowHeight) }
    static let maxContentWidth: CGFloat = 760
    static let minWindowHeight: CGFloat = 560
    static var minWindowSize: NSSize { NSSize(width: windowSize.width, height: minWindowHeight) }
    static var maxWindowSize: NSSize { NSSize(width: sidebarWidth + 1 + maxContentWidth, height: 1080) }

    private var knownTablets: [KnownTabletOption] {
        (NSApp.delegate as? AppDelegate)?.knownTablets() ?? []
    }

    private var hasSetupBlocker: Bool {
        !settings.hasScreenRecordingPermission
            || (settings.anyUSBEnabled && !settings.adbInstalled)
            || !settings.displaysHaveSeparateSpaces
    }

    var body: some View {
        ZStack {
            VisualEffectBlur(material: .sidebar, blendingMode: .behindWindow)
                .ignoresSafeArea()

            HStack(spacing: 0) {
                sidebar
                    .frame(width: Self.sidebarWidth)

                Rectangle()
                    .fill(Color.primary.opacity(0.07))
                    .frame(width: 1)

                VStack(spacing: 0) {
                    contentHeader

                    Rectangle()
                        .fill(Color.primary.opacity(0.07))
                        .frame(height: 1)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            paneContent
                        }
                        .padding(20)
                    }
                    .frame(minWidth: Self.contentWidth, maxWidth: .infinity)
                    .id(pane)
                }
            }

            ResizeGrip()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(5)
                .allowsHitTesting(false)
        }
        .frame(minWidth: Self.windowSize.width, maxWidth: Self.maxWindowSize.width,
               minHeight: Self.minWindowHeight, maxHeight: Self.maxWindowSize.height)
    }

    private func select(_ item: SettingsPane) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { pane = item }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            // App Identity (Single Unified Edition — no Free/Pro badges)
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: Color.black.opacity(0.22), radius: 6, y: 3)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Side Screen")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text("Version \(AppInfo.version)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 14)

            Rectangle()
                .fill(Color.primary.opacity(0.07))
                .frame(height: 1)

            // Navigation Destinations
            VStack(spacing: 4) {
                ForEach(SettingsPane.allCases) { item in
                    if item == .settings {
                        Rectangle()
                            .fill(Color.primary.opacity(0.07))
                            .frame(height: 1)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 6)
                    }
                    SidebarItem(
                        pane: item,
                        isSelected: pane == item,
                        badge: sidebarBadge(for: item)
                    ) {
                        select(item)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)

            Spacer(minLength: 0)

            // Persistent Footer: Live Status + Primary Start/Stop CTA
            VStack(spacing: 10) {
                Rectangle()
                    .fill(Color.primary.opacity(0.07))
                    .frame(height: 1)
                    .padding(.horizontal, -16)

                HStack(spacing: 8) {
                    Circle()
                        .fill(liveIndicatorColor)
                        .frame(width: 8, height: 8)
                    Text(liveIndicatorText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.top, 2)

                Button(action: {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                        settings.toggleServer()
                    }
                }) {
                    HStack(spacing: 7) {
                        Image(systemName: settings.isRunning ? "stop.fill" : "play.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text(settings.isRunning ? "Stop Streaming" : "Start Streaming")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(settings.isRunning ? BrandColor.danger : BrandColor.primary)
                .controlSize(.large)
                .disabled(!settings.hasScreenRecordingPermission)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(.ultraThinMaterial)
    }

    private func sidebarBadge(for item: SettingsPane) -> String? {
        switch item {
        case .home:
            return hasSetupBlocker ? "!" : nil
        case .displays:
            return settings.displayCount > 1 ? "\(settings.displayCount)" : nil
        case .audioTouch:
            return settings.audioEnabled ? "ON" : nil
        case .wireless:
            return settings.anyWirelessEnabled ? "Wi-Fi" : nil
        case .settings:
            return nil
        }
    }

    private var liveIndicatorColor: Color {
        if !settings.isRunning { return .secondary.opacity(0.5) }
        return settings.clientConnected ? BrandColor.live : BrandColor.warn
    }

    private var liveIndicatorText: String {
        if !settings.isRunning {
            return hasSetupBlocker ? "Setup needed" : "Ready to stream"
        }
        let connected = settings.connectedDisplayCount
        let total = settings.displayCount
        if connected > 0 {
            return total == 1
                ? "Streaming · :\(settings.port)"
                : "\(connected) of \(total) tablets live"
        }
        return total == 1
            ? "Waiting · :\(settings.port)"
            : "Waiting · \(total) displays"
    }

    // MARK: - Top Page Header

    private var contentHeader: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(BrandColor.primary.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: pane.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(BrandColor.primaryBright)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(pane.title)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                Text(pane.subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }

            Spacer(minLength: 0)

            if settings.isRunning && settings.clientConnected {
                HStack(spacing: 10) {
                    MetricChip(label: "FPS", value: String(format: "%.0f", settings.currentFPS), color: BrandColor.live)
                    MetricChip(label: "RATE", value: String(format: "%.0f Mbps", settings.currentBitrate), color: BrandColor.primaryBright)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.ultraThinMaterial)
    }

    // MARK: - Page Router

    @ViewBuilder
    private var paneContent: some View {
        switch pane {
        case .home: homePane
        case .displays: displaysPane
        case .audioTouch: audioTouchPane
        case .wireless: wirelessPane
        case .settings: settingsPane
        }
    }

    // MARK: - 1. HOME PANE

    @ViewBuilder
    private var homePane: some View {
        // Hero Status Card
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill((settings.isRunning ? (settings.clientConnected ? BrandColor.live : BrandColor.warn) : BrandColor.primary).opacity(0.16))
                    .frame(width: 48, height: 48)
                Image(systemName: settings.isRunning
                      ? (settings.clientConnected ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                      : "display.2")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(settings.isRunning ? (settings.clientConnected ? BrandColor.live : BrandColor.warn) : BrandColor.primaryBright)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(heroHeadline)
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                Text(heroSubtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button(action: {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                    settings.toggleServer()
                }
            }) {
                Text(settings.isRunning ? "Stop" : "Start")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(settings.isRunning ? BrandColor.danger : BrandColor.primary)
            .controlSize(.large)
            .disabled(!settings.hasScreenRecordingPermission)
        }
        .frostedCard()

        // Guided Actionable Setup Warnings (only shown when action is actually needed)
        if !settings.hasScreenRecordingPermission {
            SetupNoticeCard(
                icon: "exclamationmark.triangle.fill",
                tint: BrandColor.warn,
                title: ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
                    ? "Allow Screen & System Audio Recording"
                    : "Allow Screen Recording",
                message: "macOS needs this permission to create and stream your virtual display and system sound. If Side Screen is already toggled ON from a previous install, remove it with “−”, add /Applications/SideScreen.app with “+”, then click Restart App.",
                actionLabel: "Open Privacy Settings",
                secondaryActionLabel: "Check Again",
                secondaryAction: {
                    (NSApp.delegate as? AppDelegate)?.refreshPermissions()
                },
                tertiaryActionLabel: "Restart App",
                tertiaryAction: {
                    restartApp()
                }
            ) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
        }

        if settings.anyUSBEnabled && !settings.adbInstalled {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "cable.connector.slash")
                        .foregroundColor(BrandColor.warn)
                    Text("Install ADB for USB-C Mode")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                }
                Text("USB-C streaming uses Android Platform Tools (`adb`). Run this command once in Terminal, or switch your display to Wi-Fi.")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text("brew install --cask android-platform-tools")
                        .font(.system(size: 11.5, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.06))
                        .cornerRadius(8)
                    Button(copiedADBCommand ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("brew install --cask android-platform-tools", forType: .string)
                        copiedADBCommand = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedADBCommand = false }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(14)
            .background(BrandColor.warn.opacity(0.10))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(BrandColor.warn.opacity(0.28), lineWidth: 1))
            .cornerRadius(12)
        }

        if !settings.displaysHaveSeparateSpaces {
            SetupNoticeCard(
                icon: "rectangle.on.rectangle.slash",
                tint: BrandColor.warn,
                title: "Turn on “Displays have separate Spaces”",
                message: "With this macOS setting off, entering fullscreen on your Mac turns the tablet black. Enable it under Mission Control, then log out and back in.",
                actionLabel: "Open Desktop & Dock Settings"
            ) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")!)
            }
        }

        // Active Displays Card (Quick Switch USB / Wi-Fi + Count + Live Telemetry)
        FrostedGroupBox(
            title: settings.displayCount == 1 ? "Active Display" : "Active Displays (\(settings.displayCount))",
            subtitle: "Switch between USB-C and Wi-Fi right here — up to 3 tablets at once",
            icon: "display.2",
            content: {
                VStack(spacing: 10) {
                    ForEach(0..<settings.displayCount, id: \.self) { idx in
                        let slot = settings.slot(at: idx)
                        let status = settings.status(at: idx)
                        HomeDisplayCard(
                            slot: slot,
                            status: status,
                            port: slot.port(basePort: settings.port),
                            isServerRunning: settings.isRunning,
                            onModeChange: { mode in
                                settings.updateSlot(idx) { $0.connectionMode = mode }
                            },
                            onConfigure: {
                                settings.selectedDisplayIndex = idx
                                select(.displays)
                            },
                            onOpenWireless: {
                                select(.wireless)
                            }
                        )
                    }
                }
            },
            trailing: {
                Button("Add / Edit") {
                    select(.displays)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        )

        // Quick 3-Step Guide (shown when not yet streaming to a tablet)
        if !settings.clientConnected {
            FrostedGroupBox(
                title: settings.anyWirelessEnabled && !settings.anyUSBEnabled
                    ? "How to Connect over Wi-Fi"
                    : "Quick Start",
                icon: "sparkles"
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    if settings.anyUSBEnabled {
                        StepRow(number: "1", title: "Plug in your Android tablet via USB-C",
                                detail: "Enable USB Debugging on the tablet and tap Allow when prompted.")
                        StepRow(number: "2", title: "Click Start Streaming on your Mac",
                                detail: "Side Screen creates the virtual monitor and opens the USB bridge automatically.")
                        StepRow(number: "3", title: "Open Side Screen on Android & tap Connect",
                                detail: settings.displayCount > 1
                                    ? "Pick Display 1, 2, or 3 on each tablet to attach multiple screens."
                                    : "Your tablet becomes an extended macOS monitor immediately.")
                    } else {
                        StepRow(number: "1", title: "Connect both devices to the same 5 GHz Wi-Fi",
                                detail: "5 GHz Wi-Fi keeps motion smooth with minimal jitter.")
                        StepRow(number: "2", title: "Click Start Streaming, then open the Wireless tab",
                                detail: "A scannable QR code and 8-digit pairing code appear automatically.")
                        StepRow(number: "3", title: "Scan the QR in Side Screen on Android",
                                detail: "Your tablet remembers this Mac for one-tap reconnection next time.")
                    }
                }
            }
        }

        // Quick Audio & Touch Toggles
        FrostedGroupBox(title: "Quick Controls", icon: "slider.horizontal.3") {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 14))
                        .foregroundColor(settings.audioEnabled ? BrandColor.primaryBright : .secondary)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sound to Tablet")
                            .font(.system(size: 13, weight: .medium))
                        Text(settings.audioEnabled
                             ? "Streaming macOS system audio (48 kHz Stereo)"
                             : "Play Mac audio through your tablet's speakers")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $settings.audioEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                Divider()

                HStack(spacing: 12) {
                    Image(systemName: "hand.tap.fill")
                        .font(.system(size: 14))
                        .foregroundColor(settings.touchEnabled ? BrandColor.primaryBright : .secondary)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Touch Control")
                            .font(.system(size: 13, weight: .medium))
                        Text(settings.hasAccessibilityPermission
                             ? "Tap, scroll, drag, and pinch directly on your tablet"
                             : "Grant Accessibility permission to control your Mac by touch")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if !settings.hasAccessibilityPermission {
                        Button("Enable…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    } else {
                        Toggle("", isOn: Binding(
                            get: { settings.slot(at: 0).touchEnabled },
                            set: { val in
                                for idx in 0..<settings.displayCount {
                                    settings.updateSlot(idx) { $0.touchEnabled = val }
                                }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                }
            }
        }

        // Calm Collapsible System Diagnostics (keeps Home uncluttered for beginners)
        FrostedGroupBox(
            title: "System Diagnostics",
            subtitle: hasSetupBlocker ? "Attention required — expand for details" : "All permissions and bridges look healthy",
            icon: "stethoscope",
            content: {
                if showDiagnostics {
                    VStack(alignment: .leading, spacing: 10) {
                        StatusRow(title: ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 ? "Screen & System Audio" : "Screen Recording",
                                  status: settings.hasScreenRecordingPermission ? "Granted" : "Required",
                                  color: settings.hasScreenRecordingPermission ? BrandColor.live : BrandColor.danger)
                        StatusRow(title: "Accessibility (Touch)",
                                  status: settings.hasAccessibilityPermission ? "Granted" : "Optional",
                                  color: settings.hasAccessibilityPermission ? BrandColor.live : BrandColor.warn)
                        StatusRow(title: "Separate Spaces",
                                  status: settings.displaysHaveSeparateSpaces ? "Enabled" : "Disabled",
                                  color: settings.displaysHaveSeparateSpaces ? BrandColor.live : BrandColor.warn)
                        if settings.anyUSBEnabled {
                            Divider()
                            StatusRow(title: "ADB Tool",
                                      status: settings.adbInstalled ? "Installed" : "Missing",
                                      color: settings.adbInstalled ? BrandColor.live : BrandColor.danger)
                            StatusRow(title: "USB Android Device",
                                      status: settings.usbDeviceConnected ? "Detected" : "Not detected",
                                      color: settings.usbDeviceConnected ? BrandColor.live : .secondary)
                            StatusRow(title: "USB Bridge (adb reverse)",
                                      status: settings.adbReverseConfigured ? "Ready" : "Waiting",
                                      color: settings.adbReverseConfigured ? BrandColor.live : BrandColor.warn)
                        }
                        if settings.anyWirelessEnabled {
                            Divider()
                            StatusRow(title: "Wi-Fi Network",
                                      status: settings.wifiConnected ? "Connected" : "Offline",
                                      color: settings.wifiConnected ? BrandColor.live : BrandColor.danger)
                            StatusRow(title: "Mac LAN Address",
                                      status: settings.listeningAddress.map { "\($0):\(settings.port)" } ?? "Unavailable",
                                      color: settings.listeningAddress != nil ? BrandColor.live : .secondary)
                        }
                        if settings.isRunning {
                            Divider()
                            StatusRow(title: "Capture Engine",
                                      status: settings.captureMethod,
                                      color: settings.captureMethod.contains("fallback") ? BrandColor.warn : BrandColor.live)
                        }
                    }
                    .padding(.top, 2)
                }
            },
            trailing: {
                Button(showDiagnostics ? "Hide" : "Show") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showDiagnostics.toggle()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        )
    }

    private var heroHeadline: String {
        if !settings.hasScreenRecordingPermission {
            return "One Permission Needed"
        }
        if !settings.isRunning {
            return settings.displayCount == 1
                ? "Ready to Extend Your Mac"
                : "Ready for \(settings.displayCount) Extended Displays"
        }
        let connected = settings.connectedDisplayCount
        if connected > 0 {
            if settings.displayCount == 1 {
                let device = settings.slotStatuses[0].connectedDeviceName ?? "Android Tablet"
                return "Streaming to \(device)"
            }
            return "Streaming to \(connected) of \(settings.displayCount) Tablets"
        }
        return settings.displayCount == 1
            ? "Waiting for Your Tablet…"
            : "Waiting for Tablets (0 of \(settings.displayCount))"
    }

    private var heroSubtitle: String {
        if !settings.hasScreenRecordingPermission {
            return "Grant Screen Recording access once so macOS allows Side Screen to stream your virtual monitor."
        }
        if !settings.isRunning {
            return "Click Start to create your virtual display\(settings.displayCount > 1 ? "s" : "") and begin listening for connections."
        }
        if settings.clientConnected {
            let slot0 = settings.slot(at: 0)
            let audioNote = settings.audioEnabled ? " · Audio On" : ""
            return "\(slot0.resolution.replacingOccurrences(of: "x", with: " × ")) @ \(slot0.effectiveRefreshRate) Hz\(audioNote)"
        }
        let portsDesc = settings.displayCount == 1
            ? "port \(settings.port)"
            : "ports \(settings.port)–\(settings.port + UInt16(settings.displayCount - 1))"
        return "Listening on \(portsDesc). Open Side Screen on your Android device to connect."
    }

    // MARK: - 2. DISPLAYS PANE

    @ViewBuilder
    private var displaysPane: some View {
        let activeIndex = min(settings.selectedDisplayIndex, settings.displayCount - 1)
        let currentSlot = settings.slot(at: activeIndex)
        let currentStatus = settings.status(at: activeIndex)

        // Multi-Display Count (FULLY UNLOCKED: 1, 2, or 3 simultaneous displays)
        FrostedGroupBox(
            title: "Number of Displays",
            subtitle: "Use 1, 2, or 3 Android tablets simultaneously — each as its own independent screen",
            icon: "rectangle.3.group"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ForEach(1...3, id: \.self) { count in
                        DisplayCountCard(
                            count: count,
                            isSelected: settings.displayCount == count,
                            portSummary: count == 1
                                ? "Port \(settings.port)"
                                : "Ports \(settings.port)–\(settings.port + UInt16(count - 1))"
                        ) {
                            settings.displayCount = count
                        }
                    }
                }

                // Slot selector bar when editing multiple displays
                if settings.displayCount > 1 {
                    HStack(spacing: 6) {
                        ForEach(0..<settings.displayCount, id: \.self) { idx in
                            let slotStatus = settings.status(at: idx)
                            let isSelected = activeIndex == idx
                            Button(action: { settings.selectedDisplayIndex = idx }) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(slotStatus.clientConnected ? BrandColor.live : (settings.isRunning ? BrandColor.warn : Color.secondary.opacity(0.4)))
                                        .frame(width: 7, height: 7)
                                    Text("Display \(idx + 1)")
                                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                    Text(":\(settings.slot(at: idx).port(basePort: settings.port))")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundColor(isSelected ? .white.opacity(0.85) : .secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isSelected ? BrandColor.primary : Color.primary.opacity(0.05))
                                }
                                .foregroundColor(isSelected ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }

        // Per-Display Connection & Tablet Pinning (FULLY UNLOCKED!)
        FrostedGroupBox(
            title: settings.displayCount == 1 ? "Connection & Tablet Assignment" : "Display \(activeIndex + 1) — Connection & Tablet",
            subtitle: "Port \(currentSlot.port(basePort: settings.port)) · Choose how and which tablet connects to this screen",
            icon: "ipad.landscape"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Connection Method")
                            .font(.system(size: 13, weight: .medium))
                        Text("USB-C gives lowest latency; Wi-Fi needs no cable")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    ConnectionModePicker(selection: currentSlot.connectionMode) { mode in
                        settings.updateSlot(activeIndex) { $0.connectionMode = mode }
                    }
                }

                Divider()

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Assigned Tablet")
                            .font(.system(size: 13, weight: .medium))
                        Text("Keep this display open to any tablet, or reserve it for a specific one")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Picker("", selection: Binding(
                        get: { currentSlot.assignedDeviceId },
                        set: { newId in
                            let matchName = knownTablets.first(where: { $0.id == newId })?.name ?? ""
                            settings.updateSlot(activeIndex) {
                                $0.assignedDeviceId = newId
                                $0.assignedDeviceName = matchName
                            }
                        }
                    )) {
                        Text("Any Tablet (Automatic)").tag("")
                        if !knownTablets.isEmpty {
                            Divider()
                            ForEach(knownTablets) { tablet in
                                Text(tablet.name).tag(tablet.id)
                            }
                        }
                        if !currentSlot.assignedDeviceId.isEmpty,
                           !knownTablets.contains(where: { $0.id == currentSlot.assignedDeviceId }) {
                            Text(currentSlot.assignedDeviceName.isEmpty ? "Pinned Tablet" : currentSlot.assignedDeviceName)
                                .tag(currentSlot.assignedDeviceId)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(width: 190)
                }

                if let pinNotice = currentStatus.lastPinNotice {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .foregroundColor(BrandColor.warn)
                        Text(pinNotice)
                            .font(.system(size: 11.5))
                            .foregroundColor(BrandColor.warn)
                    }
                }
            }
        }

        // Resolution & HiDPI
        FrostedGroupBox(
            title: "Resolution & Sharpness",
            subtitle: "Current: \(currentSlot.resolution.replacingOccurrences(of: "x", with: " × ")) (\(DisplaySettings.aspectBadge(for: currentSlot.resolution)))",
            icon: "viewfinder"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Presets")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                    Spacer()
                    Toggle("All presets & custom", isOn: $settings.showAllResolutions)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if settings.showAllResolutions {
                            if !DisplaySettings.allResolutions.contains(currentSlot.resolution) {
                                ResolutionGroupHeader(name: "Custom", ratio: "User defined")
                                ResolutionRow(resolution: currentSlot.resolution, isSelected: true) {}
                            }
                            ForEach(DisplaySettings.resolutionGroups) { group in
                                ResolutionGroupHeader(name: group.name, ratio: group.ratio)
                                ForEach(group.resolutions, id: \.self) { res in
                                    ResolutionRow(resolution: res, isSelected: currentSlot.resolution == res) {
                                        settings.updateSlot(activeIndex) { $0.resolution = res }
                                    }
                                }
                            }
                        } else {
                            ForEach(DisplaySettings.commonResolutions, id: \.self) { res in
                                ResolutionRow(resolution: res, isSelected: currentSlot.resolution == res) {
                                    settings.updateSlot(activeIndex) { $0.resolution = res }
                                }
                            }
                            if !DisplaySettings.commonResolutions.contains(currentSlot.resolution) {
                                ResolutionRow(resolution: currentSlot.resolution, isSelected: true) {}
                            }
                        }
                    }
                }
                .frame(height: settings.showAllResolutions ? 190 : 148)
                .background(.ultraThinMaterial)
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                )

                if settings.showAllResolutions {
                    HStack(spacing: 8) {
                        Text("Custom")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                        TextField("Width", text: $customWidthText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 78)
                        Text("×")
                            .foregroundColor(.secondary)
                        TextField("Height", text: $customHeightText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 78)
                        Button("Apply") {
                            guard customResolutionValid,
                                  let w = customWidthValue,
                                  let h = customHeightValue else { return }
                            settings.customWidth = w
                            settings.customHeight = h
                            settings.applyCustomResolution(to: activeIndex)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(BrandColor.primary)
                        .controlSize(.small)
                        .disabled(!customResolutionValid)
                        Spacer()
                    }
                    .onAppear {
                        customWidthText = String(settings.customWidth)
                        customHeightText = String(settings.customHeight)
                    }
                    if !customResolutionValid {
                        Text("Supported range: 640–7680 × 480–4320")
                            .font(.system(size: 11))
                            .foregroundColor(BrandColor.warn)
                    }
                }

                Divider()

                // HiDPI Toggle
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("HiDPI (Retina 2×)")
                            .font(.system(size: 13, weight: .medium))
                        Text("Renders text and UI at 2× pixel density for crisp clarity on high-res tablets.")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { currentSlot.hiDPI },
                        set: { val in settings.updateSlot(activeIndex) { $0.hiDPI = val } }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }
        }

        // Orientation & Mirroring
        FrostedGroupBox(
            title: "Orientation & Arrangement",
            icon: "rotate.right"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 18) {
                    // Live orientation preview
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(BrandColor.primary.opacity(0.10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(BrandColor.primaryBright.opacity(0.65), lineWidth: 1.5)
                            )
                            .frame(width: 84, height: 54)
                            .scaleEffect(x: currentSlot.flipHorizontal ? -1 : 1,
                                         y: currentSlot.flipVertical ? -1 : 1)
                            .rotationEffect(.degrees(Double(currentSlot.rotation)))
                            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: currentSlot.rotation)

                        Text(currentSlot.rotation == 90 || currentSlot.rotation == 270 ? "Portrait" : "Landscape")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(BrandColor.primaryBright)
                    }
                    .frame(width: 104, height: 90)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Screen Rotation")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                        HStack(spacing: 8) {
                            ForEach([0, 90, 180, 270], id: \.self) { deg in
                                RotationButton(degrees: deg, label: "\(deg)°", isSelected: currentSlot.rotation == deg) {
                                    settings.updateSlot(activeIndex) { $0.rotation = deg }
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Flip Horizontally")
                            .font(.system(size: 13, weight: .medium))
                        Text("Mirror left and right (useful for teleprompters)")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { currentSlot.flipHorizontal },
                        set: { val in settings.updateSlot(activeIndex) { $0.flipHorizontal = val } }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Flip Vertically")
                            .font(.system(size: 13, weight: .medium))
                        Text("Mirror top and bottom")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { currentSlot.flipVertical },
                        set: { val in settings.updateSlot(activeIndex) { $0.flipVertical = val } }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                Divider()

                HStack {
                    Text("Position your tablet left, right, or above your Mac screen.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button(action: {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.displays?displayArrangement")!)
                    }) {
                        HStack(spacing: 5) {
                            Image(systemName: "rectangle.connected.to.line.below")
                            Text("Arrange in macOS…")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }

        // Smoothness, Gaming Mode & Encoding
        FrostedGroupBox(
            title: "Smoothness & Streaming Quality",
            icon: "speedometer"
        ) {
            VStack(alignment: .leading, spacing: 16) {
                // Gaming Boost Toggle (highlighted clearly)
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill((currentSlot.gamingBoost ? BrandColor.warn : Color.primary.opacity(0.06)).opacity(currentSlot.gamingBoost ? 0.18 : 1))
                            .frame(width: 32, height: 32)
                        Image(systemName: currentSlot.gamingBoost ? "bolt.fill" : "bolt")
                            .foregroundColor(currentSlot.gamingBoost ? BrandColor.warn : .secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gaming Boost")
                            .font(.system(size: 13, weight: .semibold))
                        Text(currentSlot.gamingBoost
                             ? "Active: locks 120 Hz, 1000 Mbps, and Ultra-Low Latency"
                             : "One-click preset for fastest response (120 Hz · 1000 Mbps)")
                            .font(.system(size: 11.5))
                            .foregroundColor(currentSlot.gamingBoost ? BrandColor.warn : .secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { currentSlot.gamingBoost },
                        set: { val in settings.updateSlot(activeIndex) { $0.gamingBoost = val } }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                Divider()

                // Frame Rate
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Refresh Rate")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text("\(currentSlot.effectiveRefreshRate) Hz")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundColor(BrandColor.primaryBright)
                    }

                    HStack(spacing: 6) {
                        ForEach([30, 60, 90, 120], id: \.self) { rate in
                            SelectableChipButton(
                                label: "\(rate) Hz",
                                isSelected: currentSlot.effectiveRefreshRate == rate,
                                disabled: currentSlot.gamingBoost
                            ) {
                                settings.updateSlot(activeIndex) { $0.refreshRate = rate }
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        Text("15 Hz")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(.secondary)
                        Slider(
                            value: Binding(
                                get: { Double(currentSlot.refreshRate) },
                                set: {
                                    let r = Int($0.rounded())
                                    if r != currentSlot.refreshRate {
                                        settings.updateSlot(activeIndex) { $0.refreshRate = r }
                                    }
                                }
                            ),
                            in: 15...120,
                            step: 1
                        )
                        .disabled(currentSlot.gamingBoost)
                        Text("120 Hz")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }

                Divider()

                // Bitrate
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Video Bitrate")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text("\(currentSlot.effectiveBitrate) Mbps")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundColor(BrandColor.primaryBright)
                    }

                    HStack(spacing: 6) {
                        ForEach([100, 300, 500, 1000, 2000], id: \.self) { mbps in
                            SelectableChipButton(
                                label: "\(mbps)",
                                isSelected: currentSlot.effectiveBitrate == mbps,
                                disabled: currentSlot.gamingBoost
                            ) {
                                settings.updateSlot(activeIndex) { $0.bitrate = mbps }
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        Text("20")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(.secondary)
                        Slider(
                            value: Binding(
                                get: { Double(currentSlot.bitrate) },
                                set: {
                                    let b = Int($0)
                                    if b != currentSlot.bitrate {
                                        settings.updateSlot(activeIndex) { $0.bitrate = b }
                                    }
                                }
                            ),
                            in: 20...5000,
                            step: 10
                        )
                        .disabled(currentSlot.gamingBoost)
                        Text("5000")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }

                Divider()

                // Encoding Priority (clear human-understandable labels instead of confusing "Ultra Low")
                VStack(alignment: .leading, spacing: 8) {
                    Text("Encoding Priority")
                        .font(.system(size: 13, weight: .medium))

                    Picker("", selection: Binding(
                        get: { currentSlot.effectiveQuality },
                        set: { val in settings.updateSlot(activeIndex) { $0.quality = val } }
                    )) {
                        Text("Fastest").tag("ultralow")
                        Text("Low Latency").tag("low")
                        Text("Balanced").tag("medium")
                        Text("Best Detail").tag("high")
                    }
                    .pickerStyle(.segmented)
                    .disabled(currentSlot.gamingBoost)

                    Text(encodingPriorityHint(for: currentSlot.effectiveQuality))
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func encodingPriorityHint(for quality: String) -> String {
        switch quality {
        case "ultralow": return "Instant response with minimal latency — recommended for touch and daily use."
        case "low": return "Slightly higher visual polish while keeping delay very low."
        case "medium": return "Balanced clarity and responsiveness for reading and media."
        default: return "Maximum visual sharpness for static text and detailed artwork."
        }
    }

    // MARK: - 3. AUDIO & TOUCH PANE

    @ViewBuilder
    private var audioTouchPane: some View {
        // Unlocked System Audio Streaming Card
        FrostedGroupBox(
            title: "Sound to Tablet",
            subtitle: "Stream your Mac's audio directly to connected tablet speakers — no extra drivers needed",
            icon: "speaker.wave.2.fill",
            content: {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Enable System Audio Streaming")
                                .font(.system(size: 13, weight: .medium))
                            Text("Captures macOS audio via ScreenCaptureKit (48 kHz Stereo PCM) with low latency.")
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Toggle("", isOn: $settings.audioEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    if settings.audioEnabled {
                        Divider()

                        if settings.displayCount > 1 {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Play Audio On")
                                        .font(.system(size: 13, weight: .medium))
                                    Text("Route Mac sound to all connected tablets or one specific display.")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Picker("", selection: $settings.audioTargetDisplayIndex) {
                                    Text("All Tablets").tag(-1)
                                    ForEach(0..<settings.displayCount, id: \.self) { idx in
                                        Text("Display \(idx + 1)").tag(idx)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .frame(width: 150)
                            }
                        }

                        HStack(spacing: 8) {
                            Circle()
                                .fill(settings.clientConnected ? BrandColor.live : BrandColor.primaryBright)
                                .frame(width: 8, height: 8)
                            Text(settings.clientConnected
                                 ? "Audio live · 48 kHz Stereo · Mute anytime from the tablet overlay"
                                 : "Ready · Audio starts automatically as soon as your tablet connects")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(settings.clientConnected ? BrandColor.live : .secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background((settings.clientConnected ? BrandColor.live : BrandColor.primary).opacity(0.09))
                        .cornerRadius(8)
                    }
                }
            }
        )

        // Touch Control & Gesture Reference
        FrostedGroupBox(
            title: "Touch Control",
            subtitle: "Use your tablet's screen as a direct macOS touchscreen",
            icon: "hand.tap.fill"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable Touch Input")
                            .font(.system(size: 13, weight: .medium))
                        Text("Forward taps, drags, scrolling, and pinch-to-zoom from tablet to Mac.")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { settings.slot(at: 0).touchEnabled },
                        set: { val in
                            for idx in 0..<settings.displayCount {
                                settings.updateSlot(idx) { $0.touchEnabled = val }
                            }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                if !settings.hasAccessibilityPermission {
                    SetupNoticeCard(
                        icon: "hand.raised.fill",
                        tint: BrandColor.primaryBright,
                        title: "Accessibility Permission Required for Touch",
                        message: "Streaming works without it, but macOS requires Accessibility permission to simulate clicks and scrolling. If already toggled ON from a previous install, remove it with “−” and re-add /Applications/SideScreen.app.",
                        actionLabel: "Open Accessibility Settings",
                        secondaryActionLabel: "Check Again",
                        secondaryAction: {
                            (NSApp.delegate as? AppDelegate)?.refreshPermissionsQuietly()
                        }
                    ) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Supported Touch Gestures")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        GestureTile(icon: "hand.tap", title: "Tap / Double-Tap", detail: "Left click & double-click")
                        GestureTile(icon: "hand.point.up.left", title: "Press & Hold", detail: "Right-click menu")
                        GestureTile(icon: "hand.draw", title: "Hold & Drag", detail: "Drag windows & files")
                        GestureTile(icon: "arrow.up.and.down", title: "Drag / 2-Finger Pinch", detail: "Scroll & Cmd-Zoom")
                    }
                }
            }
        }
    }

    // MARK: - 4. WIRELESS PANE

    @ViewBuilder
    private var wirelessPane: some View {
        WirelessSection(
            settings: settings,
            pairedDeviceStore: (NSApp.delegate as? AppDelegate)?.pairedDeviceStore ?? PairedDeviceStore()
        )
    }

    // MARK: - 5. SETTINGS & ABOUT PANE

    @ViewBuilder
    private var settingsPane: some View {
        // Startup / Headless Mac
        FrostedGroupBox(
            title: "Startup & Headless Mac",
            subtitle: "Great for Mac Mini, Mac Studio, or clamshell laptops using a tablet as the main screen",
            icon: "power"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if #available(macOS 13.0, *) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Launch at Login")
                                .font(.system(size: 13, weight: .medium))
                            Text("Start Side Screen automatically in the background after logging in.")
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { daemonEnabled },
                            set: { newValue in
                                do {
                                    if newValue {
                                        try DaemonManager.shared.enable()
                                    } else {
                                        try DaemonManager.shared.disable()
                                    }
                                } catch {
                                    print("Daemon toggle failed: \(error)")
                                }
                                daemonEnabled = DaemonManager.shared.isEnabled
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                    Divider()
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auto-Start Streaming on Launch")
                            .font(.system(size: 13, weight: .medium))
                        Text("Start serving immediately on launch so your tablet can connect without touching the Mac.")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $settings.autoStartStreamingOnLaunch)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Default Startup Mode")
                            .font(.system(size: 13, weight: .medium))
                        Text("Connection mode activated automatically when auto-starting.")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Picker("", selection: $settings.startupMode) {
                        Text("USB-C").tag(ConnectionMode.usb)
                        Text("Wi-Fi").tag(ConnectionMode.wireless)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 160)
                    .disabled(!settings.autoStartStreamingOnLaunch)
                }
            }
        }
        .onAppear {
            if #available(macOS 13.0, *) {
                daemonEnabled = DaemonManager.shared.isEnabled
            }
        }

        // Network Base Port
        FrostedGroupBox(
            title: "Network Port",
            subtitle: "Default 54321. Extra displays automatically use consecutive ports.",
            icon: "network"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Base Server Port")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    TextField("Port", value: $settings.port, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                        .disabled(settings.isRunning)
                }

                if settings.isRunning {
                    Text("Stop streaming before changing the base port.")
                        .font(.system(size: 11.5))
                        .foregroundColor(BrandColor.warn)
                } else if settings.displayCount > 1 {
                    Text("Active ports: \(settings.activeSlots.map { String($0.port(basePort: settings.port)) }.joined(separator: ", "))")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }
        }

        // App Controls
        FrostedGroupBox(title: "Application", icon: "macwindow") {
            VStack(alignment: .leading, spacing: 12) {
                appActionRow(
                    title: "Restart Side Screen",
                    detail: "Closes and reopens the app cleanly.",
                    button: "Restart"
                ) {
                    restartApp()
                }
                Divider()
                appActionRow(
                    title: "Reset All Settings",
                    detail: "Restores all display, audio, and connection settings to defaults.",
                    button: "Reset…",
                    role: .destructive
                ) {
                    showResetConfirmation = true
                }
                Divider()
                appActionRow(
                    title: "Quit Side Screen",
                    detail: "Stops all active streams and closes the app (⌘Q).",
                    button: "Quit"
                ) {
                    NSApp.terminate(nil)
                }
            }
        }
        .alert("Reset All Settings?", isPresented: $showResetConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                settings.resetToDefaults()
                if let window = NSApp.windows.first(where: { $0.title == "Side Screen" }) {
                    window.center()
                }
            }
        } message: {
            Text("All display slots, audio preferences, and network port settings will return to their default values.")
        }

        // Unified Single-Edition About Card (No Free/Pro badges or upsells)
        AboutContent(updater: updater)
    }

    private func appActionRow(
        title: String,
        detail: String,
        button: String,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button(button, role: role, action: action)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    private func restartApp() {
        let appPath = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5 && open \"\(appPath)\""]
        do {
            try task.run()
            NSApp.terminate(nil)
        } catch {
            print("❌ Failed to restart: \(error)")
        }
    }
}

// MARK: - Supporting Components

private struct HomeDisplayCard: View {
    let slot: DisplaySlotConfig
    let status: DisplaySlotRuntimeStatus
    let port: UInt16
    let isServerRunning: Bool
    let onModeChange: (ConnectionMode) -> Void
    let onConfigure: () -> Void
    let onOpenWireless: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(status.clientConnected ? BrandColor.live : (isServerRunning ? BrandColor.warn : Color.secondary.opacity(0.4)))
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(slot.displayTitle)
                            .font(.system(size: 13, weight: .semibold))
                        Text(":\(port)")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.06))
                            .cornerRadius(5)
                        if slot.isPinned {
                            Text("Pinned: \(slot.assignedDeviceName.isEmpty ? "Tablet" : slot.assignedDeviceName)")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(BrandColor.primaryBright)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(BrandColor.primary.opacity(0.12))
                                .cornerRadius(5)
                        }
                    }

                    Text(statusSummary)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }

                Spacer(minLength: 8)

                ConnectionModePicker(selection: slot.connectionMode, onSelect: onModeChange)
            }

            HStack(spacing: 8) {
                Text("\(slot.resolution.replacingOccurrences(of: "x", with: "×")) · \(slot.effectiveRefreshRate) Hz")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)

                if status.clientConnected {
                    Text("·")
                        .foregroundColor(.secondary)
                    Text(String(format: "%.0f fps · %.0f Mbps", status.currentFPS, status.currentBitrate))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(BrandColor.live)
                }

                if status.audioStreaming {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 10.5))
                        .foregroundColor(BrandColor.primaryBright)
                }

                Spacer()

                if slot.connectionMode == .wireless {
                    Button("Pair QR") { onOpenWireless() }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }

                Button("Configure") { onConfigure() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.035))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(status.clientConnected ? BrandColor.live.opacity(0.32) : Color.primary.opacity(0.07), lineWidth: 1)
        )
        .cornerRadius(10)
    }

    private var statusSummary: String {
        if status.clientConnected {
            let name = status.connectedDeviceName ?? "Android Tablet"
            return "Connected to \(name)"
        }
        if isServerRunning {
            return slot.connectionMode == .usb
                ? "Waiting for USB-C tablet…"
                : "Listening over Wi-Fi…"
        }
        return "Idle — click Start Streaming to activate"
    }
}

private struct DisplayCountCard: View {
    let count: Int
    let isSelected: Bool
    let portSummary: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 3) {
                    ForEach(0..<count, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(isSelected ? Color.white : BrandColor.primaryBright.opacity(0.85))
                            .frame(width: count == 3 ? 13 : 16, height: 11)
                    }
                }
                .frame(height: 16)

                Text(count == 1 ? "1 Display" : "\(count) Displays")
                    .font(.system(size: 12.5, weight: .semibold))
                Text(portSummary)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(isSelected ? .white.opacity(0.82) : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 8)
            .foregroundColor(isSelected ? .white : .primary)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? BrandColor.primary : Color.primary.opacity(0.045))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? BrandColor.primaryBright : Color.primary.opacity(0.09), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct SetupNoticeCard: View {
    let icon: String
    let tint: Color
    let title: String
    let message: String
    let actionLabel: String
    var secondaryActionLabel: String? = nil
    var secondaryAction: (() -> Void)? = nil
    var tertiaryActionLabel: String? = nil
    var tertiaryAction: (() -> Void)? = nil
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(tint)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(message)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(actionLabel, action: action)
                        .buttonStyle(.borderedProminent)
                        .tint(tint == BrandColor.warn ? BrandColor.primary : tint)
                        .controlSize(.small)
                    if let secondaryLabel = secondaryActionLabel, let secondary = secondaryAction {
                        Button(secondaryLabel, action: secondary)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    if let tertiaryLabel = tertiaryActionLabel, let tertiary = tertiaryAction {
                        Button(tertiaryLabel, action: tertiary)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(tint.opacity(0.10))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(0.28), lineWidth: 1)
        )
        .cornerRadius(12)
    }
}

private struct StepRow: View {
    let number: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(BrandColor.primary))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct GestureTile: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(BrandColor.primaryBright)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.primary.opacity(0.04))
        .cornerRadius(9)
    }
}

private struct MetricChip: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                .foregroundColor(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.05))
        .cornerRadius(8)
    }
}

private struct ResolutionGroupHeader: View {
    let name: String
    let ratio: String

    var body: some View {
        HStack(spacing: 6) {
            Text(name)
                .font(.system(size: 11.5, weight: .semibold))
            Text(ratio)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04))
    }
}

struct ConnectionModePicker: View {
    let selection: ConnectionMode
    let onSelect: (ConnectionMode) -> Void
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ConnectionMode.allCases, id: \.self) { mode in
                Button(action: { if mode != selection { onSelect(mode) } }) {
                    HStack(spacing: 4) {
                        Image(systemName: mode == .usb ? "cable.connector" : "wifi")
                            .font(.system(size: 10, weight: .semibold))
                        Text(mode == .usb ? "USB-C" : "Wi-Fi")
                            .font(.system(size: 11, weight: selection == mode ? .semibold : .medium))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .foregroundColor(selection == mode ? .white : .primary)
                    .background {
                        if selection == mode {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(BrandColor.primary)
                                .matchedGeometryEffect(id: "highlight", in: highlight)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.07))
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.82), value: selection)
        .fixedSize()
    }
}

struct ResizeGrip: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            for offset in stride(from: 3, through: w - 1, by: 4) {
                var path = Path()
                path.move(to: CGPoint(x: w, y: w - offset))
                path.addLine(to: CGPoint(x: w - offset, y: w))
                context.stroke(path, with: .color(.secondary.opacity(0.35)), lineWidth: 1)
            }
        }
        .frame(width: 12, height: 12)
        .help("Drag to resize")
    }
}

struct SidebarItem: View {
    let pane: SettingsPane
    let isSelected: Bool
    var badge: String? = nil
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: pane.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(isSelected ? .white : BrandColor.primaryBright)
                    .frame(width: 20)
                Text(pane.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                Spacer(minLength: 0)
                if let badge = badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundColor(isSelected ? .white : (badge == "!" ? BrandColor.warn : BrandColor.primaryBright))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background {
                            Capsule().fill(isSelected ? Color.white.opacity(0.22) : (badge == "!" ? BrandColor.warn.opacity(0.18) : BrandColor.primary.opacity(0.14)))
                        }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .foregroundColor(isSelected ? .white : .primary)
            .background(isSelected ? BrandColor.primary : Color.primary.opacity(hovering ? 0.06 : 0))
            .cornerRadius(8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct AboutContent: View {
    @ObservedObject var updater: AppUpdater

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 50, height: 50)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .shadow(color: Color.black.opacity(0.24), radius: 7, y: 3)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Side Screen")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        Text("Version \(AppInfo.version) · All features included")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    Button("Check for Updates…") {
                        AppUpdater.shared.checkForUpdates(nil)
                    }
                    .controlSize(.small)
                    .disabled(!updater.canCheckForUpdates)
                    .help(updater.canCheckForUpdates
                          ? "Check for a newer release now. Side Screen also checks once a day."
                          : "Automatic update checks are enabled in packaged release builds.")
                }

                Divider()

                Text("Turns up to three Android tablets or phones into extended macOS displays with touch input and system audio — over USB-C or Wi-Fi. Open source, single edition, no license required.")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frostedCard()

            FrostedGroupBox(title: "Author & Contact", icon: "person.crop.circle") {
                VStack(spacing: 10) {
                    HStack {
                        Text("Author")
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Text(AppInfo.authorName)
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    Divider()
                    linkRow("Email", AppInfo.email, AppInfo.mailto)
                    Divider()
                    linkRow("Phone", AppInfo.phone, AppInfo.tel)
                    Divider()
                    linkRow("GitHub", "github.com/khuglog/side-screen", AppInfo.github)
                    Divider()
                    linkRow("Release Notes", "CHANGELOG.md", AppInfo.changelog)
                    Divider()
                    linkRow("Report a Problem", "Open an issue", AppInfo.reportProblem)
                }
            }
        }
    }

    private func linkRow(_ title: String, _ label: String, _ url: URL) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
            Spacer()
            Link(destination: url) {
                HStack(spacing: 4) {
                    Text(label)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9.5, weight: .semibold))
                }
                .font(.system(size: 12.5))
                .foregroundColor(BrandColor.primaryBright)
            }
        }
    }
}

extension View {
    func frostedCard() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.ultraThinMaterial)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            }
    }
}

struct StatusRow: View {
    let title: String
    let status: String
    let color: Color

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 12.5))
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                Text(status)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(color)
            }
        }
    }
}

struct ResolutionRow: View {
    let resolution: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(resolution.replacingOccurrences(of: "x", with: " × "))
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular, design: .monospaced))
                Spacer()
                Text(DisplaySettings.aspectBadge(for: resolution))
                    .font(.system(size: 10.5))
                    .foregroundColor(isSelected ? .white.opacity(0.85) : .secondary)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isSelected ? BrandColor.primary : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
            .foregroundColor(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

struct SelectableChipButton: View {
    let label: String
    let isSelected: Bool
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(BrandColor.primary)
                    } else {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                            }
                    }
                }
                .foregroundColor(isSelected ? .white : (disabled ? .secondary : .primary))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }
}

struct RotationButton: View {
    let degrees: Int
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 2.5)
                    .stroke(isSelected ? Color.white : Color.secondary.opacity(0.7), lineWidth: 1.4)
                    .frame(width: degrees == 90 || degrees == 270 ? 15 : 22,
                           height: degrees == 90 || degrees == 270 ? 22 : 15)

                Text(label)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
            }
            .frame(width: 54, height: 48)
            .foregroundColor(isSelected ? .white : .primary)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? BrandColor.primary : Color.primary.opacity(0.05))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isSelected ? BrandColor.primaryBright : Color.primary.opacity(0.09), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Wireless Pairing Section (Multi-Display Aware)

struct WirelessSection: View {
    @ObservedObject var settings: DisplaySettings
    let pairedDeviceStore: PairedDeviceStore
    @State private var selectedWirelessSlot: Int = 0
    @State private var qrImage: NSImage?
    @State private var pairedDevices: [PairedDevice] = []
    @State private var showResetConfirm = false
    @State private var copiedCode = false
    @State private var nowTick: Date = Date()

    private var wirelessSlots: [DisplaySlotConfig] {
        settings.activeWirelessSlots
    }

    private var activeSlot: DisplaySlotConfig {
        if let match = wirelessSlots.first(where: { $0.id == selectedWirelessSlot }) {
            return match
        }
        return wirelessSlots.first ?? settings.slot(at: 0)
    }

    var body: some View {
        VStack(spacing: 16) {
            if wirelessSlots.isEmpty {
                FrostedGroupBox(
                    title: "Wi-Fi Pairing",
                    subtitle: "None of your active displays are set to Wi-Fi yet",
                    icon: "wifi"
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Switch Display 1 (or any extra display) to Wi-Fi to generate a scannable QR code and one-time 8-digit pairing code.")
                            .font(.system(size: 12.5))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Button(action: {
                            settings.updateSlot(0) { $0.connectionMode = .wireless }
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "wifi")
                                Text("Switch Display 1 to Wi-Fi")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(BrandColor.primary)
                        .controlSize(.regular)
                    }
                }
            } else {
                if !settings.isRunning {
                    SetupNoticeCard(
                        icon: "play.circle.fill",
                        tint: BrandColor.warn,
                        title: "Start Streaming Before Pairing",
                        message: "The Mac only listens on Wi-Fi while streaming is running. Click Start Streaming in the sidebar, then scan the QR code below.",
                        actionLabel: "Start Streaming Now"
                    ) {
                        settings.toggleServer()
                    }
                }

                FrostedGroupBox(
                    title: wirelessSlots.count > 1
                        ? "Pair Tablet — \(activeSlot.displayTitle)"
                        : "Pair a Tablet over Wi-Fi",
                    subtitle: "Scan with Side Screen Android (Wi-Fi tab) — 5 GHz Wi-Fi recommended",
                    icon: "qrcode"
                ) {
                    VStack(spacing: 14) {
                        if wirelessSlots.count > 1 {
                            Picker("", selection: $selectedWirelessSlot) {
                                ForEach(wirelessSlots) { slot in
                                    Text("\(slot.displayTitle) (:\(slot.port(basePort: settings.port)))").tag(slot.id)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        if let qr = qrImage {
                            Image(nsImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 184, height: 184)
                                .padding(10)
                                .background(Color.white)
                                .cornerRadius(12)
                                .shadow(color: Color.black.opacity(0.14), radius: 8, y: 3)
                        } else {
                            ProgressView()
                                .frame(width: 184, height: 184)
                        }

                        let slotPort = activeSlot.port(basePort: settings.port)
                        HStack(spacing: 6) {
                            Image(systemName: settings.listeningAddress != nil ? "network" : "wifi.slash")
                                .font(.system(size: 11))
                                .foregroundColor(settings.listeningAddress != nil ? BrandColor.live : BrandColor.danger)
                            Text(LANAddressResolver.primaryIPv4().map { "\($0):\(slotPort)" } ?? "No Wi-Fi LAN address")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .textSelection(.enabled)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.06))
                        .cornerRadius(8)

                        if let code = settings.status(at: activeSlot.id).pairingCode {
                            Divider()

                            VStack(spacing: 8) {
                                Text("No camera on your tablet? Enter this one-time code:")
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)

                                HStack(spacing: 10) {
                                    Text(PairingCode.display(code))
                                        .font(.system(size: 26, weight: .bold, design: .monospaced))
                                        .kerning(2.5)
                                        .textSelection(.enabled)

                                    Button(copiedCode ? "Copied" : "Copy") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(PairingCode.display(code), forType: .string)
                                        copiedCode = true
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedCode = false }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }

                                Text("Rotates automatically after each pairing.")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            // Paired Devices Card
            FrostedGroupBox(
                title: "Paired Tablets (\(pairedDevices.count))",
                subtitle: "Paired devices reconnect with one tap without rescanning",
                icon: "ipad.and.iphone",
                content: {
                    if pairedDevices.isEmpty {
                        Text("No tablets paired over Wi-Fi yet.")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(pairedDevices, id: \.name) { device in
                                let isLive = settings.activeStatuses.contains { $0.clientConnected && $0.connectedDeviceName == device.name }
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(device.name)
                                            .font(.system(size: 13, weight: .medium))
                                        HStack(spacing: 5) {
                                            Circle()
                                                .fill(isLive ? BrandColor.live : Color.secondary)
                                                .frame(width: 6, height: 6)
                                            Text(isLive ? "Connected now" : relativeTimeString(from: device.lastConnected, to: nowTick))
                                                .font(.system(size: 11))
                                                .foregroundColor(isLive ? BrandColor.live : .secondary)
                                        }
                                    }
                                    Spacer()
                                    Button("Forget") {
                                        pairedDeviceStore.forget(name: device.name)
                                        refreshPaired()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                                .padding(10)
                                .background(Color.primary.opacity(0.04))
                                .cornerRadius(9)
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        Button("Reset Auth Token (Forget All)", role: .destructive) {
                            showResetConfirm = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.top, 4)
                },
                trailing: {
                    Button(action: {
                        nowTick = Date()
                        refreshPaired()
                        refreshQR()
                    }) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .help("Refresh paired list and QR")
                }
            )
        }
        .onAppear {
            selectedWirelessSlot = wirelessSlots.first?.id ?? 0
            refreshQR()
            refreshPaired()
            nowTick = Date()
        }
        .onChange(of: settings.port) { _ in refreshQR() }
        .onChange(of: selectedWirelessSlot) { _ in refreshQR() }
        .onChange(of: settings.displayCount) { _ in refreshQR() }
        .onReceive(Timer.publish(every: 5, on: .main, in: .common).autoconnect()) { now in
            nowTick = now
            refreshPaired()
        }
        .alert("Reset Auth Token?", isPresented: $showResetConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                _ = WirelessAuth.reset()
                pairedDeviceStore.clear()
                refreshQR()
                refreshPaired()
            }
        } message: {
            Text("All paired tablets will be disconnected and must scan the new QR code to reconnect.")
        }
    }

    private func refreshQR() {
        let token = WirelessAuth.loadOrCreate()
        let host = LANAddressResolver.primaryIPv4() ?? "0.0.0.0"
        let name = Host.current().localizedName ?? "Mac"
        let port = activeSlot.port(basePort: settings.port)
        let url = PairingURL.build(host: host, port: port, token: token, name: name)
        qrImage = QRRenderer.render(url: url, size: 184)
    }

    private func refreshPaired() {
        pairedDevices = pairedDeviceStore.all()
    }

    private func relativeTimeString(from past: Date, to now: Date) -> String {
        let elapsed = max(0, now.timeIntervalSince(past))
        if elapsed < 30 { return "Just now" }
        if elapsed < 60 { return "\(Int(elapsed))s ago" }
        if elapsed < 3600 {
            let m = Int(elapsed / 60)
            return "\(m)m ago"
        }
        if elapsed < 86400 {
            let h = Int(elapsed / 3600)
            return "\(h)h ago"
        }
        let d = Int(elapsed / 86400)
        return "\(d)d ago"
    }
}

// MARK: - Window Controller

class SettingsWindowController: NSWindowController, NSWindowDelegate {
    convenience init(settings: DisplaySettings) {
        let window = ConstrainedWindow(
            contentRect: NSRect(origin: .zero, size: SettingsView.windowSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )

        window.title = "Side Screen"
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .windowBackgroundColor
        window.isMovableByWindowBackground = true
        window.center()
        window.contentView = NSHostingView(rootView: SettingsView(settings: settings))
        window.contentMinSize = SettingsView.minWindowSize
        window.contentMaxSize = SettingsView.maxWindowSize
        window.setFrameAutosaveName("SideScreenSettingsWindowV2")
        window.isReleasedWhenClosed = false

        self.init(window: window)
        window.delegate = self
    }

    func windowDidMove(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let screen = window.screen ?? NSScreen.main else { return }

        var frame = window.frame
        let visibleFrame = screen.visibleFrame
        let minVisibleWidth: CGFloat = 100
        let minVisibleHeight: CGFloat = 50

        if frame.maxX < visibleFrame.minX + minVisibleWidth {
            frame.origin.x = visibleFrame.minX - frame.width + minVisibleWidth
        } else if frame.minX > visibleFrame.maxX - minVisibleWidth {
            frame.origin.x = visibleFrame.maxX - minVisibleWidth
        }

        if frame.maxY < visibleFrame.minY + minVisibleHeight {
            frame.origin.y = visibleFrame.minY - frame.height + minVisibleHeight
        } else if frame.minY > visibleFrame.maxY - minVisibleHeight {
            frame.origin.y = visibleFrame.maxY - minVisibleHeight
        }

        if window.frame != frame {
            window.setFrame(frame, display: true)
        }
    }
}

class ConstrainedWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        guard let screen = screen ?? self.screen ?? NSScreen.main else {
            return frameRect
        }

        var constrainedRect = frameRect
        let visibleFrame = screen.visibleFrame
        let minVisibleWidth: CGFloat = 100
        let minVisibleHeight: CGFloat = 50

        if constrainedRect.maxX < visibleFrame.minX + minVisibleWidth {
            constrainedRect.origin.x = visibleFrame.minX - constrainedRect.width + minVisibleWidth
        } else if constrainedRect.minX > visibleFrame.maxX - minVisibleWidth {
            constrainedRect.origin.x = visibleFrame.maxX - minVisibleWidth
        }

        if constrainedRect.maxY < visibleFrame.minY + minVisibleHeight {
            constrainedRect.origin.y = visibleFrame.minY - constrainedRect.height + minVisibleHeight
        } else if constrainedRect.minY > visibleFrame.maxY - minVisibleHeight {
            constrainedRect.origin.y = visibleFrame.maxY - minVisibleHeight
        }

        return constrainedRect
    }
}
