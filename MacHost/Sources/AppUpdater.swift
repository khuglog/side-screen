import Cocoa
import Combine
import Sparkle

/// Sparkle auto-update, one instance for the whole app.
/// Builds without SUFeedURL in Info.plist (swift run, tests) never start it.
final class AppUpdater: NSObject, ObservableObject, NSMenuItemValidation {
    static let shared = AppUpdater()

    @Published private(set) var canCheckForUpdates = false

    private let controller = SPUStandardUpdaterController(
        startingUpdater: false,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )
    private var observation: AnyCancellable?

    private override init() {
        super.init()
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else {
            debugLog("Sparkle: no SUFeedURL in Info.plist — update checks disabled (dev build)")
            return
        }
        controller.startUpdater()
        observation = controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .assign(to: \.canCheckForUpdates, on: self)
    }

    @objc func checkForUpdates(_ sender: Any?) {
        controller.checkForUpdates(sender)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        canCheckForUpdates
    }
}

enum AppInfo {
    static let version: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

    static let authorName = "Hung Nguyen 719"
    static let email = "hungnq719@gmail.com"
    static let phone = "0793334555"

    static let github = URL(string: "https://github.com/khuglog/side-screen")!
    static let changelog = URL(string: "https://github.com/khuglog/side-screen/blob/main/CHANGELOG.md")!
    static let reportProblem = URL(string: "https://github.com/khuglog/side-screen/issues/new/choose")!
    static let mailto = URL(string: "mailto:hungnq719@gmail.com")!
    static let tel = URL(string: "tel:0793334555")!
}
