import Foundation

/// A user's choice survives temporary permission failures and shutdown of the live services.
struct OptionalAccess: Codable, Equatable {
    var bluetooth = false
    var downloads = false
    var mixer = false
    var messages = false
    var volume = false

    @MainActor static let preferences = Setting("optionalAccess", default: OptionalAccess())

    @MainActor func restore() {
        guard AppPaths.layout.isRelease, !AppPaths.isTestRun else { return }
        if bluetooth { BluetoothMonitor.shared.update(true) }
        if downloads { Downloads.shared.update(true) }
        if mixer { Mixer.shared.update(true) }
        if messages { MessagesStore.shared.update(true) }
        if volume { VolumeKeys.shared.update(true) }
    }

    @MainActor static func selfTest() {
        selfTestRan()
        let key = UUID().uuidString
        defer { AppPaths.defaults.removeObject(forKey: key) }
        func load() -> Setting<Self> { Setting(key, default: Self()) }
        let off = Self(bluetooth: false, downloads: false, mixer: false, messages: false, volume: false)
        precondition(load().value == off)
        AppPaths.defaults.set(Data(#"{"legacy":true}"#.utf8), forKey: key)
        precondition(load().value == off)
        AppPaths.defaults.set(Data(#"{"volume":true}"#.utf8), forKey: key)
        precondition(load().value == Self(volume: true))
        let on = Self(bluetooth: true, downloads: true, mixer: true, messages: true, volume: true)
        load().value = on
        precondition(load().value == on && !AppPaths.layout.isRelease)
        load().value.restore()
        precondition(!BluetoothMonitor.shared.enabled && !Downloads.shared.enabled && !Mixer.shared.enabled &&
                     !MessagesStore.shared.enabled && !VolumeKeys.shared.enabled)
        load().value = off
        precondition(load().value == off)
        print("optional access: fresh, upgrade, on/off reload, test monitors inactive")
    }
}
