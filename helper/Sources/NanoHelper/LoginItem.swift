import AppKit

/// "Open at login" is Duo Mac.app's own entry in System Settings › General › Login Items, which you
/// manage there. Earlier versions also wrote a LaunchAgent that opened the app at login; it showed up
/// as "sh" in Background App Activity and did the same job twice, so it is removed here.
enum LoginItem {
    static let label = "com.riccardoconti.duomac.login"
    static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    /// Removes the old LaunchAgent if it is still there. main thread
    static func removeOldAgent() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        _ = try? Process.run(URL(fileURLWithPath: "/bin/launchctl"), arguments: ["bootout", "gui/\(getuid())/\(label)"])
        try? FileManager.default.removeItem(at: file)
        Log.info("Open at login: removed the old LaunchAgent (Login Items opens Duo Mac)")
    }

    /// System Settings › General › Login Items.
    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
