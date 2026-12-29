// Path isolation test. Compiles Sources/Notchly/Core/Paths.swift alone; it never starts Notchly and never opens a path.
// Run: scripts/isolation-test.sh   (exit 0 = pass)
// Each case says how a process was started; a non-release copy must not resolve any real data, preference, socket,
// hook or usage-log path. The same cases also run against the rule of commit 0dafb84, to show it fails.
import Foundation

let home = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
let temp = URL(fileURLWithPath: "/private/var/folders/xx/T", isDirectory: true)
let worktree = "/Users/someone/src/notchly"

struct Case { let name: String; let id: String?; let path: String; var marker: String? = nil; let env: [String: String]; let args: [String]; let release: Bool; var outside = false }
let R = "release"
let cases = [
    Case(name: "open/Finder launch of a dev build, no environment", id: "com.sujal.notchly.dev", path: "\(worktree)/build/Notchly.app", env: [:], args: ["Notchly"], release: false),
    Case(name: "dev bundle ID copied into /Applications", id: "com.sujal.notchly.dev", path: "/Applications/Notchly.app", env: [:], args: ["Notchly"], release: false),
    Case(name: "default bundle ID in build/ (make-app.sh without NOTCHLY_BUNDLE_ID)", id: "com.sujal.notchly", path: "\(worktree)/build/Notchly.app", env: [:], args: ["Notchly"], release: false),
    Case(name: "unmarked build with the release ID copied into /Applications", id: "com.sujal.notchly", path: "/Applications/Notchly.app", env: [:], args: ["Notchly"], release: false),
    Case(name: "bare binary in .build (no bundle ID)", id: nil, path: "\(worktree)/.build/arm64-apple-macosx/debug", env: [:], args: ["Notchly"], release: false),
    Case(name: "NOTCHLY_HOME set (even on a marked release)", id: "com.sujal.notchly", path: "/Applications/Notchly.app", marker: R, env: ["NOTCHLY_HOME": "/tmp/nh"], args: ["Notchly"], release: false),
    Case(name: "--selftest inside the installed release", id: "com.sujal.notchly", path: "/Applications/Notchly.app", marker: R, env: [:], args: ["Notchly", "--selftest"], release: false),
    Case(name: "--snapshot inside a build in build/", id: "com.sujal.notchly", path: "\(worktree)/build/Notchly.app", env: [:], args: ["Notchly", "--snapshot", "/tmp/s"], release: false),
    Case(name: "marked release in /Applications (also: 1.3.0 user after an in-place update)", id: "com.sujal.notchly", path: "/Applications/Notchly.app", marker: R, env: [:], args: ["Notchly"], release: true),
    Case(name: "marked release in ~/Applications", id: "com.sujal.notchly", path: "/Users/someone/Applications/Notchly.app", marker: R, env: [:], args: ["Notchly"], release: true),
    Case(name: "marked release run from Downloads: real data, asks to move, no updates or login item", id: "com.sujal.notchly", path: "/Users/someone/Downloads/Notchly.app", marker: R, env: [:], args: ["Notchly"], release: true, outside: true),
    Case(name: "marked release on App Translocation path", id: "com.sujal.notchly", path: "/private/var/folders/xx/AppTranslocation/ABC/d/Notchly.app", marker: R, env: [:], args: ["Notchly"], release: true, outside: true),
    Case(name: "marked release reached through a symlink into Downloads", id: "com.sujal.notchly", path: "/Applications/../Users/someone/Downloads/Notchly.app", marker: R, env: [:], args: ["Notchly"], release: true, outside: true),
    Case(name: "wrong marker value", id: "com.sujal.notchly", path: "/Applications/Notchly.app", marker: "debug", env: [:], args: ["Notchly"], release: false),
]

/// The rule as it was in commit 0dafb84 (Store.swift AppPaths.sandbox), restated without AppKit.
func legacy(_ c: Case) -> PathLayout {
    if let d = c.env["NOTCHLY_HOME"], !d.isEmpty { return PathLayout(sandbox: URL(fileURLWithPath: d), userHome: home) }
    if PathLayout.isTestRun(c.args) { return PathLayout(sandbox: temp.appendingPathComponent("notchly-test-1"), userHome: home) }
    guard c.id != "com.sujal.notchly" else { return PathLayout(sandbox: nil, userHome: home) }
    return PathLayout(sandbox: home.appendingPathComponent("Library/Application Support/\(c.id ?? "notchly-debug")-home"), userHome: home)
}

/// The rule of commit 6d027f9: only NOTCHLY_HOME or a test run were isolated.
func legacy6d(_ c: Case) -> PathLayout {
    if let d = c.env["NOTCHLY_HOME"], !d.isEmpty { return PathLayout(sandbox: URL(fileURLWithPath: d), userHome: home) }
    if PathLayout.isTestRun(c.args) { return PathLayout(sandbox: temp.appendingPathComponent("notchly-test-1"), userHome: home) }
    return PathLayout(sandbox: nil, userHome: home)
}

func current(_ c: Case) -> PathLayout {
    PathLayout.resolve(bundleID: c.id, bundlePath: c.path, releaseMarker: c.marker, environment: c.env, arguments: c.args,
                       userHome: home, temp: temp, pid: 1)
}

let releaseService = PathLayout(sandbox: nil, userHome: home).keychainService
for c in cases {
    precondition((current(c).keychainService == releaseService) == c.release)
}
let devServices = Set(cases.filter { !$0.release && $0.args.count == 1 }.map { current($0).keychainService })
precondition(cases.filter { $0.args.count > 1 }.allSatisfy { !devServices.contains(current($0).keychainService) })
let overriddenTest = PathLayout.resolve(bundleID: nil, bundlePath: worktree, releaseMarker: nil,
    environment: ["NOTCHLY_HOME": "/tmp/nh"], arguments: ["Notchly", "--snapshot"], userHome: home, temp: temp, pid: 1)
precondition(!devServices.contains(overriddenTest.keychainService) && overriddenTest.keychainService != releaseService)
print("Keychain services isolated for release, development and test layouts")

func check(_ label: String, _ rule: (Case) -> PathLayout) -> Int {
    print("== \(label)")
    let real = PathLayout.realPaths(userHome: home)
    var failures = 0
    for c in cases {
        let l = rule(c)
        var problems: [String] = []
        if l.isRelease != c.release { problems.append("release=\(l.isRelease), want \(c.release)") }
        if !c.release {
            let resolved = [l.dataFolder.path, l.socket.path, l.preferencesSuite ?? "<app's own preferences domain>"] + l.hookURLs.map(\.path) + l.usageLogURLs.map(\.path)
            for p in resolved where p == "<app's own preferences domain>" || real.contains(where: { p == $0 || p.hasPrefix($0 + "/") }) {
                problems.append("resolves real \(p)")
            }
            if l.mayUpdate || l.mayUseLoginItem { problems.append("updater or login item allowed") }
        } else {
            if l.dataFolder.path != home.appendingPathComponent("Library/Application Support/Notchly").path || l.preferencesSuite != nil {
                problems.append("release copy lost its existing data paths")
            }
            if l.outsideApplications != c.outside { problems.append("outsideApplications=\(l.outsideApplications), want \(c.outside)") }
            if c.outside && (l.mayUpdate || l.mayUseLoginItem) { problems.append("updates or login item on outside Applications") }
            if !c.outside && !(l.mayUpdate && l.mayUseLoginItem) { problems.append("release in Applications lost updates or login item") }
        }
        if l.socket.path.utf8.count >= 104 { problems.append("socket path too long for sun_path") }
        failures += problems.isEmpty ? 0 : 1
        print(problems.isEmpty ? "PASS" : "FAIL", "-", c.name, problems.isEmpty ? "" : "\n       " + problems.prefix(3).joined(separator: "\n       ") + (problems.count > 3 ? "\n       (+\(problems.count - 3) more)" : ""))
    }
    print("\(label): \(failures) of \(cases.count) cases fail\n")
    return failures
}

/// Move offer and file installer. File operations only inside a fresh temporary folder; never /Applications.
func moveTests() -> Int {
    print("== move to Applications (temporary folders only)")
    var failures = 0
    func expect(_ ok: Bool, _ name: String) { print(ok ? "PASS" : "FAIL", "-", name); if !ok { failures += 1 } }
    expect(MoveOffer.decide(thisVersion: "1.4.0", installed: nil) == .move, "no copy in Applications: offer move")
    expect(MoveOffer.decide(thisVersion: "1.4.0", installed: ("com.sujal.notchly", "1.3.0")) == .replaceOlder(installed: "1.3.0"), "older copy: offer replace (needs consent)")
    expect(MoveOffer.decide(thisVersion: "1.4.0", installed: ("com.sujal.notchly", "1.4.0")) == .openInstalled(installed: "1.4.0"), "same version: open installed, no replace")
    expect(MoveOffer.decide(thisVersion: "1.4.0", installed: ("com.sujal.notchly", "1.10.0")) == .openInstalled(installed: "1.10.0"), "newer copy (1.10 > 1.4): never replace by default")
    expect(MoveOffer.decide(thisVersion: "1.4.0", installed: ("com.other.app", "9")) == .blockedByOtherApp, "different bundle ID: do not touch")
    expect(MoveOffer.decide(thisVersion: "1.4.0", installed: (nil, "?")) == .blockedByOtherApp, "unreadable bundle: do not touch")

    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("notchly-move-test-\(getpid())")
    defer { try? fm.removeItem(at: root) }
    func makeApp(_ dir: URL, id: String, version: String, payload: String) -> URL {
        let app = dir.appendingPathComponent("Notchly.app")
        try! fm.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        let plist = try! PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id, "CFBundleShortVersionString": version], format: .xml, options: 0)
        try! plist.write(to: app.appendingPathComponent("Contents/Info.plist"))
        try! payload.write(to: app.appendingPathComponent("Contents/payload"), atomically: true, encoding: .utf8)
        return app
    }
    func fresh(_ n: String) -> (src: URL, apps: URL, trash: URL) {
        let d = root.appendingPathComponent(n)
        for s in ["Downloads", "Applications", "Trash"] { try! fm.createDirectory(at: d.appendingPathComponent(s), withIntermediateDirectories: true) }
        return (makeApp(d.appendingPathComponent("Downloads"), id: "com.sujal.notchly", version: "1.4.0", payload: "new"),
                d.appendingPathComponent("Applications"), d.appendingPathComponent("Trash"))
    }
    let trashInto = { (bin: URL) in { (u: URL) throws -> URL in let t = bin.appendingPathComponent(u.lastPathComponent); try fm.moveItem(at: u, to: t); return t } }
    func payload(_ app: URL) -> String? { try? String(contentsOf: app.appendingPathComponent("Contents/payload"), encoding: .utf8) }
    func leftovers(_ dir: URL) -> [String] { ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(".") } }

    var t = fresh("empty")
    let placed = try? BundleInstaller.install(t.src, into: t.apps, expectedID: "com.sujal.notchly", replace: false, verify: { _ in true }, trash: trashInto(t.trash))
    expect(placed.map(payload) == "new" && payload(t.src) == "new" && leftovers(t.apps).isEmpty, "move: copy placed, original left, no temp files")

    t = fresh("older")
    _ = makeApp(t.apps, id: "com.sujal.notchly", version: "1.3.0", payload: "old")
    let noConsent = (try? BundleInstaller.install(t.src, into: t.apps, expectedID: "com.sujal.notchly", replace: false, verify: { _ in true }, trash: trashInto(t.trash))) == nil
    expect(noConsent && payload(t.apps.appendingPathComponent("Notchly.app")) == "old" && leftovers(t.apps).isEmpty, "existing copy without consent: refused, old copy untouched")
    _ = try? BundleInstaller.install(t.src, into: t.apps, expectedID: "com.sujal.notchly", replace: true, verify: { _ in true }, trash: trashInto(t.trash))
    expect(payload(t.apps.appendingPathComponent("Notchly.app")) == "new" && payload(t.trash.appendingPathComponent("Notchly.app")) == "old", "replace with consent: new in place, old in Trash")

    t = fresh("other")
    _ = makeApp(t.apps, id: "com.other.app", version: "9", payload: "other")
    let refused = (try? BundleInstaller.install(t.src, into: t.apps, expectedID: "com.sujal.notchly", replace: true, verify: { _ in true }, trash: trashInto(t.trash))) == nil
    expect(refused && payload(t.apps.appendingPathComponent("Notchly.app")) == "other" && leftovers(t.apps).isEmpty, "different app at target: refused even with consent")

    t = fresh("badsig")
    let badSig = (try? BundleInstaller.install(t.src, into: t.apps, expectedID: "com.sujal.notchly", replace: false, verify: { _ in false }, trash: trashInto(t.trash))) == nil
    expect(badSig && !fm.fileExists(atPath: t.apps.appendingPathComponent("Notchly.app").path) && leftovers(t.apps).isEmpty, "invalid signature: nothing placed, temp copy removed")

    t = fresh("readonly")
    try! fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: t.apps.path)
    let ro = (try? BundleInstaller.install(t.src, into: t.apps, expectedID: "com.sujal.notchly", replace: false, verify: { _ in true }, trash: trashInto(t.trash))) == nil
    try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: t.apps.path)
    expect(ro && ((try? fm.contentsOfDirectory(atPath: t.apps.path)) ?? ["x"]).isEmpty, "no write permission: refused, folder unchanged")

    t = fresh("trashfail")
    _ = makeApp(t.apps, id: "com.sujal.notchly", version: "1.3.0", payload: "old")
    let tf = (try? BundleInstaller.install(t.src, into: t.apps, expectedID: "com.sujal.notchly", replace: true, verify: { _ in true },
                                           trash: { _ in throw BundleInstaller.Failure(message: "trash failed") })) == nil
    expect(tf && payload(t.apps.appendingPathComponent("Notchly.app")) == "old" && leftovers(t.apps).isEmpty, "Trash fails: old copy kept, temp copy removed")

    t = fresh("symlink")
    let link = t.src.deletingLastPathComponent().appendingPathComponent("Link.app")
    try! fm.createSymbolicLink(at: link, withDestinationURL: t.src)
    let viaLink = try? BundleInstaller.install(link, into: t.apps, expectedID: "com.sujal.notchly", replace: false, verify: { _ in true }, trash: trashInto(t.trash))
    let isReal = viaLink.flatMap { try? fm.destinationOfSymbolicLink(atPath: $0.path) } == nil
    expect(viaLink.map(payload) == "new" && isReal, "source is a symlink: the real bundle is copied, not the link")
    // Two Applications folders: use the one that has Notchly; never guess when both do.
    let sys = URL(fileURLWithPath: "/T/Applications"), usr = URL(fileURLWithPath: "/T/home/Applications")
    expect(MoveOffer.folder(systemHasCopy: false, userHasCopy: false, system: sys, user: usr) == sys, "no copy anywhere: /Applications")
    expect(MoveOffer.folder(systemHasCopy: false, userHasCopy: true, system: sys, user: usr) == usr, "copy only in ~/Applications: use it")
    expect(MoveOffer.folder(systemHasCopy: true, userHasCopy: false, system: sys, user: usr) == sys, "copy only in /Applications: use it")
    expect(MoveOffer.folder(systemHasCopy: true, userHasCopy: true, system: sys, user: usr) == nil, "copies in both: do not guess")

    // Quarantine: copyItem keeps it; the installer removes it from the new copy only, and only when asked.
    t = fresh("quarantine")
    let q = "0081;00000000;Test;"
    _ = q.withCString { setxattr(t.src.path, "com.apple.quarantine", $0, strlen($0), 0, XATTR_NOFOLLOW) }
    let qInner = t.src.appendingPathComponent("Contents/payload")
    _ = q.withCString { setxattr(qInner.path, "com.apple.quarantine", $0, strlen($0), 0, XATTR_NOFOLLOW) }
    let kept = try? BundleInstaller.install(t.src, into: t.apps, expectedID: "com.sujal.notchly", replace: false, verify: { _ in true }, trash: trashInto(t.trash))
    expect(kept.map(BundleInstaller.hasQuarantine) == true, "without clearQuarantine the copy keeps quarantine (copyItem keeps it)")
    try? fm.removeItem(at: t.apps.appendingPathComponent("Notchly.app"))
    let cleared = try? BundleInstaller.install(t.src, into: t.apps, expectedID: "com.sujal.notchly", replace: false, clearQuarantine: true, verify: { _ in true }, trash: trashInto(t.trash))
    let innerCleared = cleared.map { !BundleInstaller.hasQuarantine($0.appendingPathComponent("Contents/payload")) } ?? false
    expect(cleared.map { !BundleInstaller.hasQuarantine($0) } == true && innerCleared, "with consent: new copy has no quarantine, inside too")
    expect(BundleInstaller.hasQuarantine(t.src) && BundleInstaller.hasQuarantine(qInner), "the original keeps its quarantine")
    t = fresh("quarantine-badsig")
    _ = q.withCString { setxattr(t.src.path, "com.apple.quarantine", $0, strlen($0), 0, XATTR_NOFOLLOW) }
    let rejected = (try? BundleInstaller.install(t.src, into: t.apps, expectedID: "com.sujal.notchly", replace: false, clearQuarantine: true, verify: { _ in false }, trash: trashInto(t.trash))) == nil
    expect(rejected && BundleInstaller.hasQuarantine(t.src) && leftovers(t.apps).isEmpty, "bad signature: nothing cleared, nothing placed")
    let prefs = UserDefaults(suiteName: root.appendingPathComponent("move-prefs").path)!
    expect(MoveOffer.shouldAsk(version: "1.0", defaults: prefs), "first move offer")
    MoveOffer.record(version: "1.0", defaults: prefs)
    expect(!MoveOffer.shouldAsk(version: "1.0", defaults: prefs), "no second offer for this version")
    expect(MoveOffer.shouldAsk(version: "1.1", defaults: prefs), "a new version may offer again")
    // No loop: the moved copy runs from Applications, so the layout does not ask again.
    let moved = PathLayout.resolve(bundleID: "com.sujal.notchly", bundlePath: "/Applications/Notchly.app", releaseMarker: "release",
                                   environment: [:], arguments: ["Notchly"], userHome: home, temp: temp, pid: 1)
    expect(!moved.outsideApplications, "after the move the prompt does not come back")

    print("move tests: \(failures) failures\n")
    return failures
}

let mode = CommandLine.arguments.dropFirst().first ?? "current"
let failed = switch mode {
case "legacy": check("old rule (commit 0dafb84)", legacy)
case "legacy-6d027f9": check("old rule (commit 6d027f9)", legacy6d)
default: check("new rule (PathLayout.resolve)", current) + moveTests()
}
exit(failed == 0 ? 0 : 1)
