import ServiceManagement

/// What registers and unregisters a login item. SMAppService.mainApp in the app; a fake in the self-test.
protocol LoginRegistrar {
    func register() throws
    func unregister() throws
    var status: SMAppService.Status { get }
}

extension SMAppService: LoginRegistrar {}

/// The only way Notchly changes its login item. Only a release build in Applications may: a dev or test copy, or a
/// release copy outside Applications, must never register itself (PathLayout.mayUseLoginItem).
enum LoginItem {
    struct NotAllowed: Error {}

    static var allowed: Bool { AppPaths.layout.mayUseLoginItem }

    static func set(_ on: Bool, allowed: Bool = LoginItem.allowed, registrar: LoginRegistrar = SMAppService.mainApp) throws {
        guard allowed else { throw NotAllowed() }
        if on { try registrar.register() } else { try registrar.unregister() }
    }

    /// Whether the switch shows as on (approval pending counts as on).
    static func isOn(_ registrar: LoginRegistrar = SMAppService.mainApp) -> Bool {
        registrar.status == .enabled || registrar.status == .requiresApproval
    }

    static func selfTest() {
        selfTestRan()
        final class Fake: LoginRegistrar {
            var registers = 0, unregisters = 0
            func register() throws { registers += 1 }
            func unregister() throws { unregisters += 1 }
            var status: SMAppService.Status { .notRegistered }
        }
        // The welcome tour before this fix called register() directly: a dev copy registered itself.
        let old = Fake()
        try? old.register()
        precondition(old.registers == 1, "old path registers")
        // Through LoginItem a copy that may not use the login item registers nothing.
        let dev = Fake()
        precondition((try? set(true, allowed: false, registrar: dev)) == nil && (try? set(false, allowed: false, registrar: dev)) == nil)
        precondition(dev.registers == 0 && dev.unregisters == 0, "dev copy must not touch the login item")
        let release = Fake()
        try! set(true, allowed: true, registrar: release); try! set(false, allowed: true, registrar: release)
        precondition(release.registers == 1 && release.unregisters == 1)
        // This test run itself is never allowed.
        precondition(!allowed)
    }
}
