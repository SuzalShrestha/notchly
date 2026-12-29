import AppKit

/// A release build that runs outside Applications (Downloads, a disk image, App Translocation) asks to be moved there.
/// Runs first in main(), before feature startup. Remember the offer once per version across translocated paths.
@MainActor
enum Placement {
    static func offerMoveIfNeeded() {
        guard AppPaths.layout.outsideApplications, !AppPaths.isTestRun else { return }
        // Another copy already runs (the one in Applications, usually): the normal start-up hands over to it.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != .current }) { return }

        guard MoveOffer.shouldAsk(version: AppInfo.version, defaults: AppPaths.defaults) else { return }
        let fm = FileManager.default
        let system = URL(fileURLWithPath: "/Applications", isDirectory: true)
        let user = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        let has = { (dir: URL) in fm.fileExists(atPath: dir.appendingPathComponent("Notchly.app").path) }
        // Use the Applications folder that already has Notchly; never make a second copy; never guess between two.
        let chosen = MoveOffer.folder(systemHasCopy: has(system), userHasCopy: has(user), system: system, user: user)
        let apps = chosen ?? system
        let installedURL = apps.appendingPathComponent("Notchly.app")
        let installed = fm.fileExists(atPath: installedURL.path)
            ? (bundleID: BundleInstaller.bundleID(at: installedURL), version: BundleInstaller.version(at: installedURL) ?? "?") : nil
        let offer = chosen == nil ? .inBothFolders : MoveOffer.decide(thisVersion: AppInfo.version, installed: installed)
        let here = Bundle.main.bundleURL.deletingLastPathComponent().path
        let keep = "This prompt appears once per version. If you choose Not Now, Notchly runs from here with your usual settings, but cannot update itself or open at login until it is in Applications."

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        switch offer {
        case .move:
            alert.messageText = "Move Notchly to Applications?"
            alert.informativeText = "Notchly is running from \(here). It goes to \(apps.path). In Applications it can update itself and open at login. This copy stays where it is; you can delete it later.\n\n\(keep)"
            alert.addButton(withTitle: "Move to Applications")
        case .replaceOlder(let old):
            alert.messageText = "Replace Notchly \(old) in Applications?"
            alert.informativeText = "This copy is version \(AppInfo.version). Applications has version \(old). The old copy goes to the Trash, so you can get it back. Your settings are kept.\n\n\(keep)"
            alert.addButton(withTitle: "Replace")
        case .openInstalled(let v):
            alert.messageText = "Notchly \(v) is already in Applications"
            alert.informativeText = "This copy is version \(AppInfo.version), which is not newer, so Notchly does not replace it. Open the copy in Applications instead.\n\n\(keep)"
            alert.addButton(withTitle: "Open the Copy in Applications")
        case .inBothFolders:
            alert.messageText = "Notchly is in two Applications folders"
            alert.informativeText = "Both /Applications and the Applications folder in your home folder have Notchly. Keep one, move the other to the Trash, and open the one you kept.\n\n\(keep)"
        case .blockedByOtherApp:
            alert.messageText = "Another app named Notchly is in Applications"
            alert.informativeText = "Notchly does not replace an app it does not know. To use this copy from Applications, rename or remove the other app, then move this one there by hand.\n\n\(keep)"
        }
        alert.addButton(withTitle: "Not Now")
        MoveOffer.record(version: AppInfo.version, defaults: AppPaths.defaults)
        let choice = alert.runModal()
        defer { NSApp.setActivationPolicy(CommandLine.arguments.contains("--dock") ? .regular : .accessory) }
        guard choice == .alertFirstButtonReturn, offer != .blockedByOtherApp, offer != .inBothFolders else { return }

        if case .openInstalled = offer { relaunch(installedURL) }
        do {
            let target = try BundleInstaller.install(
                Bundle.main.bundleURL, into: apps, expectedID: PathLayout.releaseBundleID, replace: offer != .move,
                clearQuarantine: true,
                verify: { codesignValid($0) },
                trash: { url in
                    // A running copy of the old version would keep its files open: ask it to quit first.
                    for app in NSRunningApplication.runningApplications(withBundleIdentifier: PathLayout.releaseBundleID)
                    where app.bundleURL?.resolvingSymlinksInPath() == url.resolvingSymlinksInPath() { app.terminate() }
                    var out: NSURL?
                    try FileManager.default.trashItem(at: url, resultingItemURL: &out)
                    return (out as URL?) ?? url
                })
            relaunch(target)
        } catch {
            let fail = NSAlert()
            fail.alertStyle = .warning
            fail.messageText = "Notchly could not be moved"
            fail.informativeText = "\((error as? BundleInstaller.Failure)?.message ?? error.localizedDescription)\n\nNothing was changed. Drag Notchly.app to the Applications folder in Finder, then open it from there. For now, Notchly runs from here."
            fail.runModal()
        }
    }

    private static func codesignValid(_ app: URL) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        p.arguments = ["--verify", "--deep", "--strict", app.path]
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Ends this copy before it has touched any data, then opens the copy in Applications once this process is gone
    /// (the new copy's single-instance check would otherwise see this one and quit).
    private static func relaunch(_ app: URL) -> Never {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"", "notchly-move", "\(getpid())", app.path]
        try? p.run()
        exit(0)
    }
}
