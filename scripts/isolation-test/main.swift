// Path isolation test. Compiles Sources/Notchly/Core/Paths.swift alone; it never starts Notchly and never opens a path.
// Run: scripts/isolation-test.sh   (exit 0 = pass)
// Each case says how a process was started; a non-release copy must not resolve any real data, preference, socket,
// hook or usage-log path. The same cases also run against the rule of commit 0dafb84, to show it fails.
import Foundation

let home = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
let temp = URL(fileURLWithPath: "/private/var/folders/xx/T", isDirectory: true)
let worktree = "/Users/someone/src/notchly"

struct Case { let name: String; let id: String?; let path: String; let env: [String: String]; let args: [String]; let release: Bool }
let cases = [
    Case(name: "open/Finder launch of a dev build, no environment", id: "com.sujal.notchly.dev", path: "\(worktree)/build/Notchly.app", env: [:], args: ["Notchly"], release: false),
    Case(name: "dev bundle ID copied into /Applications", id: "com.sujal.notchly.dev", path: "/Applications/Notchly.app", env: [:], args: ["Notchly"], release: false),
    Case(name: "default bundle ID in build/ (make-app.sh without NOTCHLY_BUNDLE_ID)", id: "com.sujal.notchly", path: "\(worktree)/build/Notchly.app", env: [:], args: ["Notchly"], release: false),
    Case(name: "bare binary in .build (no bundle ID)", id: nil, path: "\(worktree)/.build/arm64-apple-macosx/debug", env: [:], args: ["Notchly"], release: false),
    Case(name: "release ID run from Downloads (App Translocation)", id: "com.sujal.notchly", path: "/private/var/folders/xx/AppTranslocation/ABC/d/Notchly.app", env: [:], args: ["Notchly"], release: false),
    Case(name: "NOTCHLY_HOME set", id: "com.sujal.notchly", path: "/Applications/Notchly.app", env: ["NOTCHLY_HOME": "/tmp/nh"], args: ["Notchly"], release: false),
    Case(name: "--selftest inside the installed copy", id: "com.sujal.notchly", path: "/Applications/Notchly.app", env: [:], args: ["Notchly", "--selftest"], release: false),
    Case(name: "--snapshot inside a build in build/", id: "com.sujal.notchly", path: "\(worktree)/build/Notchly.app", env: [:], args: ["Notchly", "--snapshot", "/tmp/s"], release: false),
    Case(name: "installed release copy in /Applications", id: "com.sujal.notchly", path: "/Applications/Notchly.app", env: [:], args: ["Notchly"], release: true),
    Case(name: "installed release copy in ~/Applications", id: "com.sujal.notchly", path: "/Users/someone/Applications/Notchly.app", env: [:], args: ["Notchly"], release: true),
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
    PathLayout.resolve(bundleID: c.id, bundlePath: c.path, environment: c.env, arguments: c.args, userHome: home, temp: temp, pid: 1)
}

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
        } else if l.dataFolder.path != home.appendingPathComponent("Library/Application Support/Notchly").path || l.preferencesSuite != nil {
            problems.append("release copy lost its existing data paths")
        }
        if l.socket.path.utf8.count >= 104 { problems.append("socket path too long for sun_path") }
        failures += problems.isEmpty ? 0 : 1
        print(problems.isEmpty ? "PASS" : "FAIL", "-", c.name, problems.isEmpty ? "" : "\n       " + problems.prefix(3).joined(separator: "\n       ") + (problems.count > 3 ? "\n       (+\(problems.count - 3) more)" : ""))
    }
    print("\(label): \(failures) of \(cases.count) cases fail\n")
    return failures
}

let mode = CommandLine.arguments.dropFirst().first ?? "current"
let failed = switch mode {
case "legacy": check("old rule (commit 0dafb84)", legacy)
case "legacy-6d027f9": check("old rule (commit 6d027f9)", legacy6d)
default: check("new rule (PathLayout.resolve)", current)
}
exit(failed == 0 ? 0 : 1)
