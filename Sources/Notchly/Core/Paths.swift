import Foundation

/// Every place Notchly reads or writes outside its bundle, decided by one pure function of how it was started.
///
/// Fail safe. A release build is bundle ID `com.sujal.notchly` AND the build-time marker
/// `NotchlyDistribution = release` in Info.plist, which only the release path sets (make-app.sh with NOTCHLY_RELEASE=1,
/// CI for a v* tag, scripts/sign-and-notarize.sh). Every other process, and any process whose identity is not clear,
/// gets an isolated home: a dev bundle ID, an unmarked build (in build/ or copied anywhere, even /Applications), the
/// bare binary in .build (no bundle ID), a copy started with `open` or from Finder (no environment).
/// A release build in /Applications or ~/Applications uses the real data folder, preferences, agent socket, hook
/// files, AI usage logs, login item and updater. A release build anywhere else (Downloads, a disk image, an App
/// Translocation path) uses the same real data, so settings are never split, but asks to be moved to Applications
/// before anything is created, and keeps updates and launch at login off while it runs from there.
/// Kept free of AppKit and SwiftUI so scripts/isolation-test.swift can compile it alone and test it without
/// starting the app.
struct PathLayout: Equatable {
    static let releaseBundleID = "com.sujal.notchly"
    static let markerKey = "NotchlyDistribution"
    static let markerValue = "release"

    /// nil: a release build (real data). Else the folder that stands in for the user's home and data.
    let sandbox: URL?
    let userHome: URL
    /// A release build outside Applications: ask to move it, and keep updates and the login item off.
    var outsideApplications = false
    var testRun = false

    /// The decision. `temp` and `pid` only name the throwaway folder of a test run.
    static func resolve(bundleID: String?, bundlePath: String, releaseMarker: String?, environment: [String: String],
                        arguments: [String], userHome: URL, temp: URL, pid: Int32) -> PathLayout {
        if let dir = environment["NOTCHLY_HOME"], !dir.isEmpty {
            return PathLayout(sandbox: URL(fileURLWithPath: dir, isDirectory: true).standardizedFileURL, userHome: userHome, testRun: isTestRun(arguments))
        }
        if isTestRun(arguments) {
            return PathLayout(sandbox: temp.appendingPathComponent("notchly-test-\(pid)", isDirectory: true), userHome: userHome, testRun: true)
        }
        if bundleID == releaseBundleID, releaseMarker == markerValue {
            let inApps = isInApplications(bundlePath: bundlePath, userHome: userHome)
            return PathLayout(sandbox: nil, userHome: userHome, outsideApplications: !inApps)
        }
        // Short name: the agent socket path inside it must stay under the 104-byte sun_path limit.
        let name = (bundleID ?? "bare").filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }
        let root = userHome.appendingPathComponent("Library/Application Support/NotchlyDev", isDirectory: true)
        return PathLayout(sandbox: root.appendingPathComponent(name.isEmpty ? "bare" : name, isDirectory: true), userHome: userHome)
    }

    static func isTestRun(_ arguments: [String]) -> Bool {
        ["--selftest", "--snapshot", "--pet-reel"].contains { arguments.contains($0) }
    }

    /// A bundle named *.app that sits directly in /Applications or ~/Applications (symlinks resolved).
    static func isInApplications(bundlePath: String, userHome: URL) -> Bool {
        let app = URL(fileURLWithPath: bundlePath).standardizedFileURL.resolvingSymlinksInPath()
        guard app.pathExtension == "app" else { return false }
        let parent = app.deletingLastPathComponent().path
        let allowed = ["/Applications", userHome.appendingPathComponent("Applications").standardizedFileURL.resolvingSymlinksInPath().path]
        return allowed.contains(parent)
    }

    var isRelease: Bool { sandbox == nil }
    var keychainService: String {
        let base = Self.releaseBundleID + ".organization-usage"
        guard let sandbox else { return base }
        return base + (testRun ? ".test." : ".dev.") + sandbox.path
    }
    /// Stands in for ~ for agent hook files and AI usage logs.
    var home: URL { sandbox ?? userHome }
    var dataFolder: URL {
        sandbox?.appendingPathComponent("Data", isDirectory: true)
            ?? userHome.appendingPathComponent("Library/Application Support/Notchly", isDirectory: true)
    }
    var socket: URL { dataFolder.appendingPathComponent("agents.sock") }
    /// Absolute path of the preferences plist for UserDefaults(suiteName:); nil means the app's own domain.
    var preferencesSuite: String? { sandbox?.appendingPathComponent("Preferences/notchly").path }
    /// Only a release build in Applications may register as a login item or replace itself with an update.
    var mayUseLoginItem: Bool { isRelease && !outsideApplications }
    var mayUpdate: Bool { isRelease && !outsideApplications }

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

// MARK: - Moving a release copy into Applications

/// What to offer a release build that runs outside Applications. Pure: the caller reads the bundles.
enum MoveOffer: Equatable {
    /// Applications has no Notchly.app: copy this one there.
    case move
    /// Applications has an older Notchly: replace it (the old one goes to the Trash) only if the user agrees.
    case replaceOlder(installed: String)
    /// Applications has the same or a newer Notchly: open that one; never replace it by default.
    case openInstalled(installed: String)
    /// Applications has a different app named Notchly.app: do not touch it; the user moves this copy by hand.
    case blockedByOtherApp
    /// Both /Applications and ~/Applications have Notchly.app: do not guess which one to use; tell the user.
    case inBothFolders

    static func shouldAsk(version: String, defaults: UserDefaults) -> Bool {
        defaults.string(forKey: "lastMoveOfferVersion") != version
    }

    static func record(version: String, defaults: UserDefaults) {
        defaults.set(version, forKey: "lastMoveOfferVersion")
    }

    /// Which Applications folder to use: the one that already has Notchly.app, /Applications when neither has one,
    /// and nil when both have one.
    static func folder(systemHasCopy: Bool, userHasCopy: Bool, system: URL, user: URL) -> URL? {
        switch (systemHasCopy, userHasCopy) {
        case (true, true): nil
        case (false, true): user
        default: system
        }
    }

    static func decide(thisVersion: String, installed: (bundleID: String?, version: String)?) -> MoveOffer {
        guard let installed else { return .move }
        guard installed.bundleID == PathLayout.releaseBundleID else { return .blockedByOtherApp }
        return isNewer(thisVersion, than: installed.version) ? .replaceOlder(installed: installed.version) : .openInstalled(installed: installed.version)
    }

    /// Numeric compare, component by component ("1.10.0" > "1.9.3").
    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) where (i < x.count ? x[i] : 0) != (i < y.count ? y[i] : 0) {
            return (i < x.count ? x[i] : 0) > (i < y.count ? y[i] : 0)
        }
        return false
    }
}

/// Copies a bundle into a folder without ever leaving it half done. File operations only, so the isolation test can
/// run it in temporary folders. The source is never changed.
enum BundleInstaller {
    struct Failure: Error, Equatable { let message: String }

    /// 1. Copy to a hidden temporary name in `folder`. 2. Check the copy's bundle ID (and signature, through
    /// `verify`). 3. If a bundle is already at the target: refuse unless `replace`, refuse if its bundle ID differs,
    /// else move it to the Trash (through `trash`, so it stays recoverable). 4. Move the copy into place; if that fails,
    /// put the old bundle back. Any failure removes the temporary copy and leaves the folder as it was.
    @discardableResult
    /// `clearQuarantine`: copyItem keeps com.apple.quarantine, so a quarantined copy would be translocated again and
    /// ask to move again. With the user's consent (the caller only installs after it), the attribute is removed from
    /// the new copy only, after its bundle ID and signature have been checked. No other file is touched.
    static func install(_ source: URL, into folder: URL, name: String = "Notchly.app", expectedID: String, replace: Bool,
                        clearQuarantine: Bool = false, verify: (URL) -> Bool, trash: (URL) throws -> URL,
                        fm: FileManager = .default) throws -> URL {
        let src = source.resolvingSymlinksInPath()
        let target = folder.appendingPathComponent(name)
        let temp = folder.appendingPathComponent(".\(name).notchly-\(UUID().uuidString)")
        guard fm.isWritableFile(atPath: folder.path) else { throw Failure(message: "\(folder.path) is not writable") }
        do { try fm.copyItem(at: src, to: temp) } catch {
            try? fm.removeItem(at: temp)
            throw Failure(message: "Could not copy Notchly to \(folder.path): \(error.localizedDescription)")
        }
        func fail(_ m: String) -> Failure { try? fm.removeItem(at: temp); return Failure(message: m) }
        guard bundleID(at: temp) == expectedID else { throw fail("The copy has a different bundle ID") }
        guard verify(temp) else { throw fail("The copy's code signature is not valid") }
        if clearQuarantine { removeQuarantine(under: temp, fm: fm) }
        var trashed: URL?
        if fm.fileExists(atPath: target.path) {
            guard replace else { throw fail("\(target.path) exists") }
            guard bundleID(at: target) == expectedID else { throw fail("\(target.path) is a different app") }
            do { trashed = try trash(target) } catch { throw fail("Could not move the old copy to the Trash: \(error.localizedDescription)") }
        }
        do { try fm.moveItem(at: temp, to: target) } catch {
            if let trashed { try? fm.moveItem(at: trashed, to: target) }
            throw fail("Could not put Notchly in place: \(error.localizedDescription)")
        }
        return target
    }

    /// Removes com.apple.quarantine from `root` and everything inside it (never follows links out of it).
    static func removeQuarantine(under root: URL, fm: FileManager = .default) {
        let name = "com.apple.quarantine"
        removexattr(root.path, name, XATTR_NOFOLLOW)
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
        for case let u as URL in e { removexattr(u.path, name, XATTR_NOFOLLOW) }
    }

    static func hasQuarantine(_ url: URL) -> Bool { getxattr(url.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) >= 0 }

    static func bundleID(at app: URL) -> String? {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let d = try? Data(contentsOf: plist),
              let o = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] else { return nil }
        return o["CFBundleIdentifier"] as? String
    }

    static func version(at app: URL) -> String? {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let d = try? Data(contentsOf: plist),
              let o = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] else { return nil }
        return o["CFBundleShortVersionString"] as? String
    }
}
