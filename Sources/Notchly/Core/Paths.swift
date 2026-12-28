import Foundation

/// Every place Notchly reads or writes outside its bundle, decided by one pure function of how it was started.
///
/// Fail safe: only the installed release copy (bundle ID `com.sujal.notchly`, bundle directly in /Applications or
/// ~/Applications, not a test run, no NOTCHLY_HOME) uses the real data folder, preferences, agent socket, agent hook
/// files, AI usage logs, login item and updater. Every other process, and any process whose identity is not clear,
/// gets an isolated home. That covers a dev bundle ID, a build in build/ with the release ID, the bare binary in
/// .build (no bundle ID), a copy started with `open` or from Finder (no environment), and a translocated copy.
/// Kept free of AppKit and SwiftUI so scripts/isolation-test.swift can compile it alone and test it without
/// starting the app.
struct PathLayout: Equatable {
    static let releaseBundleID = "com.sujal.notchly"

    /// nil: the installed release copy. Else the folder that stands in for the user's home and data.
    let sandbox: URL?
    let userHome: URL

    /// The decision. `temp` and `pid` only name the throwaway folder of a test run.
    static func resolve(bundleID: String?, bundlePath: String, environment: [String: String], arguments: [String],
                        userHome: URL, temp: URL, pid: Int32) -> PathLayout {
        if let dir = environment["NOTCHLY_HOME"], !dir.isEmpty {
            return PathLayout(sandbox: URL(fileURLWithPath: dir, isDirectory: true).standardizedFileURL, userHome: userHome)
        }
        if isTestRun(arguments) {
            return PathLayout(sandbox: temp.appendingPathComponent("notchly-test-\(pid)", isDirectory: true), userHome: userHome)
        }
        if isInstalledRelease(bundleID: bundleID, bundlePath: bundlePath, userHome: userHome) {
            return PathLayout(sandbox: nil, userHome: userHome)
        }
        // Short name: the agent socket path inside it must stay under the 104-byte sun_path limit.
        let name = (bundleID ?? "bare").filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }
        let root = userHome.appendingPathComponent("Library/Application Support/NotchlyDev", isDirectory: true)
        return PathLayout(sandbox: root.appendingPathComponent(name.isEmpty ? "bare" : name, isDirectory: true), userHome: userHome)
    }

    static func isTestRun(_ arguments: [String]) -> Bool {
        ["--selftest", "--snapshot", "--pet-reel"].contains { arguments.contains($0) }
    }

    /// The release bundle ID, in a bundle named *.app that sits directly in /Applications or ~/Applications.
    static func isInstalledRelease(bundleID: String?, bundlePath: String, userHome: URL) -> Bool {
        guard bundleID == releaseBundleID else { return false }
        let app = URL(fileURLWithPath: bundlePath).standardizedFileURL.resolvingSymlinksInPath()
        guard app.pathExtension == "app" else { return false }
        let parent = app.deletingLastPathComponent().path
        let allowed = ["/Applications", userHome.appendingPathComponent("Applications").standardizedFileURL.resolvingSymlinksInPath().path]
        return allowed.contains(parent)
    }

    var isRelease: Bool { sandbox == nil }
    /// Stands in for ~ for agent hook files and AI usage logs.
    var home: URL { sandbox ?? userHome }
    var dataFolder: URL {
        sandbox?.appendingPathComponent("Data", isDirectory: true)
            ?? userHome.appendingPathComponent("Library/Application Support/Notchly", isDirectory: true)
    }
    var socket: URL { dataFolder.appendingPathComponent("agents.sock") }
    /// Absolute path of the preferences plist for UserDefaults(suiteName:); nil means the app's own domain.
    var preferencesSuite: String? { sandbox?.appendingPathComponent("Preferences/notchly").path }
    /// Only the installed release copy may register as a login item or replace itself with an update.
    var mayUseLoginItem: Bool { isRelease }
    var mayUpdate: Bool { isRelease }

    /// Agent hook files and log folders, relative to `home`. HookTarget and AIUsage read their paths from here.
    static let hookFiles = [".claude/settings.json", ".grok/hooks/notchly.json", ".gemini/config/hooks.json", ".codex/hooks.json",
                            ".gemini/settings.json", ".factory/settings.json"]
    static let usageLogFolders = [".claude/projects", ".codex/sessions"]
    var hookURLs: [URL] { Self.hookFiles.map { home.appendingPathComponent($0) } }
    var usageLogURLs: [URL] { Self.usageLogFolders.map { home.appendingPathComponent($0) } }

    /// Every real path a non-release copy must never resolve.
    static func realPaths(userHome: URL) -> [String] {
        let real = PathLayout(sandbox: nil, userHome: userHome)
        return [real.dataFolder.path, real.socket.path, userHome.appendingPathComponent("Library/Preferences").path]
            + real.hookURLs.map(\.path) + real.usageLogURLs.map(\.path)
    }
}
