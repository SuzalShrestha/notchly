import SwiftUI
import ApplicationServices

struct VolumeKeyState {
    private var consumed: Set<Int> = []
    mutating func process(_ data: Int, active: Bool, change: (Int) -> Bool) -> Bool {
        let key = (data >> 16) & 0xffff, phase = (data >> 8) & 0xff
        if phase == 0x0b { return consumed.remove(key) != nil }
        guard active, phase == 0x0a, [0,1,7].contains(key) else { return false }
        if key == 7, data & 1 != 0 { return consumed.contains(key) }
        guard change(key) else { return false }
        consumed.insert(key)
        return true
    }
}

@MainActor @Observable
final class VolumeKeys {
    static let shared = VolumeKeys()
    private(set) var enabled = false
    var issue: String?
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var state = VolumeKeyState()
    func update(_ on: Bool) {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil; enabled = false; issue = nil; state = VolumeKeyState()
        guard on, AppPaths.layout.isRelease else { return }
        guard AXIsProcessTrusted(), let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: 1 << NSEvent.EventType.systemDefined.rawValue,
            callback: { _, type, event, _ in
                MainActor.assumeIsolated {
                    let keys = VolumeKeys.shared
                    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                        keys.update(false)
                        keys.issue = "macOS stopped the key listener. System controls are active."
                    } else if let e = NSEvent(cgEvent: event), e.type == .systemDefined, e.subtype.rawValue == 8, keys.handle(e) {
                        return nil
                    }
                    return Unmanaged.passUnretained(event)
                }
            }, userInfo: nil), let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            issue = "Allow Notchly in Privacy & Security → Accessibility, then try again. System controls are active."
            return
        }
        tap = port; enabled = true
        CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private func handle(_ e: NSEvent) -> Bool {
        let settings = LiveActivityCenter.settings.value
        let visible = NotchManager.shared.controllers.contains { !$0.model.fullScreenApp && !$0.model.isOpen }
        let active = enabled && visible && settings.enabled && settings.showHUDReplacement &&
            !settings.disabledKinds.contains(.hud) && e.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty
        return state.process(e.data1, active: active) { VolumeService.shared.adjustKey($0) }
    }

    static func selfTest() {
        selfTestRan()
        precondition(!shared.enabled)
        var state = VolumeKeyState()
        func step(_ code: Int, _ active: Bool = true, _ works: Bool = true) -> Bool {
            state.process(code,active:active) { _ in works }
        }
        precondition(!step(0xa00,false) && !step(0xa00,true,false) && !step(0xb00))
        precondition(step(0xa00) && step(0xa01) && step(0xb00,false) && !step(0xb00))
        precondition(step(0x10a00) && step(0x10b00) && step(0x70a00) && step(0x70b00))
        precondition(!step(0x20a00) && !step(0x30a00) && !step(0x100a00))
    }
}
