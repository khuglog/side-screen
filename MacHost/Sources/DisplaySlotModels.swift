import Foundation

/// Configuration for one virtual display slot (up to 3 simultaneous tablets).
struct DisplaySlotConfig: Codable, Equatable, Identifiable {
    static let maxDisplays = 3

    /// Zero-based slot index (0 = Display 1, 1 = Display 2, 2 = Display 3).
    let id: Int
    var connectionMode: ConnectionMode
    /// Empty string means Automatic (any tablet may connect).
    /// Non-empty pins this display to a specific remembered tablet profile key or device name.
    var assignedDeviceId: String
    /// Friendly display name of the pinned tablet (empty when Automatic).
    var assignedDeviceName: String
    var resolution: String
    var refreshRate: Int
    var hiDPI: Bool
    var rotation: Int
    var flipHorizontal: Bool
    var flipVertical: Bool
    var bitrate: Int
    var quality: String
    var gamingBoost: Bool
    var touchEnabled: Bool

    var displayNumber: Int { id + 1 }
    var displayTitle: String { "Display \(displayNumber)" }

    func port(basePort: UInt16) -> UInt16 {
        let candidate = Int(basePort) + id
        return UInt16(clamping: min(65535, max(1024, candidate)))
    }

    var effectiveBitrate: Int { gamingBoost ? 1000 : bitrate }
    var effectiveQuality: String { gamingBoost ? "ultralow" : quality }
    var effectiveRefreshRate: Int { gamingBoost ? 120 : refreshRate }

    var resolutionSize: (width: Int, height: Int) {
        let parts = resolution.split(separator: "x")
        let baseWidth = Int(parts.first ?? "") ?? 1920
        let baseHeight = Int(parts.count > 1 ? parts[1] : "") ?? 1200
        if rotation == 90 || rotation == 270 {
            return (baseHeight, baseWidth)
        }
        return (baseWidth, baseHeight)
    }

    var isPinned: Bool { !assignedDeviceId.isEmpty }

    static func makeDefault(id: Int) -> DisplaySlotConfig {
        DisplaySlotConfig(
            id: id,
            connectionMode: .usb,
            assignedDeviceId: "",
            assignedDeviceName: "",
            resolution: "1920x1200",
            refreshRate: 60,
            hiDPI: false,
            rotation: 0,
            flipHorizontal: false,
            flipVertical: false,
            bitrate: 1000,
            quality: "ultralow",
            gamingBoost: false,
            touchEnabled: true
        )
    }
}

/// Live runtime telemetry and connection status for a single display slot.
struct DisplaySlotRuntimeStatus: Equatable, Identifiable {
    let id: Int
    var displayCreated: Bool = false
    var clientConnected: Bool = false
    var connectedDeviceName: String? = nil
    var currentFPS: Double = 0
    var currentBitrate: Double = 0
    var captureMethod: String = "Idle"
    var pairingCode: String? = nil
    var audioStreaming: Bool = false
    var lastPinNotice: String? = nil
}

/// Option displayed in the per-display tablet assignment picker.
struct KnownTabletOption: Identifiable, Equatable {
    let id: String
    let name: String
}

/// Matches an incoming client's identity against a slot's pinned tablet key.
enum DevicePinMatcher {
    static func allows(allowedKey: String?, clientKey: String?, clientName: String?) -> Bool {
        guard let allowed = allowedKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !allowed.isEmpty else {
            return true
        }
        if let key = clientKey, !key.isEmpty, key.caseInsensitiveCompare(allowed) == .orderedSame {
            return true
        }
        if let name = clientName, !name.isEmpty {
            if name.caseInsensitiveCompare(allowed) == .orderedSame {
                return true
            }
            if let fallback = DeviceProfileStore.fallbackKey(deviceName: name),
               fallback.caseInsensitiveCompare(allowed) == .orderedSame {
                return true
            }
        }
        return false
    }
}
