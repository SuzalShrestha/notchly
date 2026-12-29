import AppKit
import SwiftUI

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// Camera housing size; nil on screens without a notch.
    var physicalNotchSize: CGSize? {
        guard safeAreaInsets.top > 0, let l = auxiliaryTopLeftArea, let r = auxiliaryTopRightArea else { return nil }
        return CGSize(width: frame.width - l.width - r.width, height: safeAreaInsets.top)
    }
}

/// Borderless, non-activating panel that floats over the menu bar on every Space.
final class NotchPanel: NSPanel {
    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar + 1
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        becomesKeyOnlyIfNeeded = true   // buttons do not steal focus; text fields still can
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// What a notch window is built from. A display change that keeps this keeps the window (and an open notch).
struct NotchLayoutKey: Equatable {
    let displayID: CGDirectDisplayID
    let frame: CGRect
    let notch: CGSize?
    let widthFineTune: Double
    let heightFineTune: Double
    let handleWidth: Double
    let showInScreenshots: Bool

    init(displayID: CGDirectDisplayID, frame: CGRect, notch: CGSize?, widthFineTune: Double = 0, heightFineTune: Double = 0,
         handleWidth: Double = 200, showInScreenshots: Bool = false) {
        self.displayID = displayID; self.frame = frame; self.notch = notch; self.widthFineTune = widthFineTune
        self.heightFineTune = heightFineTune; self.handleWidth = handleWidth; self.showInScreenshots = showInScreenshots
    }

    /// For each wanted layout, the index of an existing window to keep (nil: build a new one). Each old window is
    /// used at most once.
    static func match(old: [NotchLayoutKey], wanted: [NotchLayoutKey]) -> [Int?] {
        var free = Array(old.indices)
        return wanted.map { k in
            guard let pos = free.firstIndex(where: { old[$0] == k }) else { return nil }
            return free.remove(at: pos)
        }
    }

    @MainActor init(_ screen: NSScreen) {
        let g = Settings.general.value
        displayID = screen.displayID
        frame = screen.frame
        notch = screen.physicalNotchSize
        widthFineTune = g.notchWidthFineTune
        heightFineTune = g.notchHeightFineTune
        handleWidth = g.handleWidth
        showInScreenshots = g.showNotchInScreenshots
    }
}

/// Pointer geometry, kept pure so the self-test can check it.
enum NotchGeometry {
    /// Where the pointer counts as "on the notch". It reaches above the top edge, so a pointer pinned to the top
    /// of the screen (y == maxY, which CGRect.contains leaves out) still counts.
    static func hoverZone(shape: CGRect, isOpen: Bool, physicalNotch: Bool) -> CGRect {
        isOpen ? shape.insetBy(dx: -6, dy: -8) : shape.insetBy(dx: -8, dy: physicalNotch ? -2 : -6)
    }

    /// Hover after a close the user asked for (swipe up, Esc): hover must not open the notch again until the pointer
    /// has left it. Pure, so the whole sequence is tested.
    struct HoverGate {
        private(set) var suppressed = false
        mutating func userClosed(pointerOnNotch: Bool) { suppressed = pointerOnNotch }
        mutating func pointerLeft() { suppressed = false }
        func mayOpen(isOpen: Bool, fullScreenApp: Bool, hoverEnabled: Bool) -> Bool {
            hoverMayOpen(isOpen: isOpen, fullScreenApp: fullScreenApp, hoverEnabled: hoverEnabled, suppressedUntilExit: suppressed)
        }
    }

    /// True when the pointer on the closed notch may open it.
    static func hoverMayOpen(isOpen: Bool, fullScreenApp: Bool, hoverEnabled: Bool, suppressedUntilExit: Bool) -> Bool {
        !isOpen && !fullScreenApp && hoverEnabled && !suppressedUntilExit
    }

    /// True when leaving the notch should close it.
    static func closesOnLeave(isOpen: Bool, pointerEntered: Bool, keyboardPinned: Bool, keepOpenWhileTyping: Bool) -> Bool {
        isOpen && pointerEntered && !(keyboardPinned && keepOpenWhileTyping)
    }

    /// A screen frame that also holds its top edge, so the pointer at y == maxY maps to that screen.
    static func contains(_ frame: CGRect, _ p: CGPoint) -> Bool {
        p.x >= frame.minX && p.x < frame.maxX && p.y >= frame.minY && p.y <= frame.maxY
    }

    /// A full-screen app owns a display when (1) a normal-level window spans its whole width down to the bottom edge,
    /// starting at most `topInset` below the top (full-screen windows sit below the menu bar or camera housing), and
    /// (2) the display shows no desktop-icon window. (2) is what tells a full-screen Space from a zoomed window with
    /// an auto-hidden menu bar and Dock: the menu-bar windows stay listed in both, the desktop does not.
    /// All rects are in Core Graphics coordinates (origin at the top left of the main display).
    /// `desktopSignalReliable` is false when Finder does not draw a desktop (Finder not running, or desktop items turned
    /// off): then a missing desktop window proves nothing, and the notch stays available (not full screen).
    static func isFullScreen(windows: [CGRect], screen: CGRect, topInset: CGFloat, desktopVisible: Bool,
                             desktopSignalReliable: Bool = true) -> Bool {
        guard desktopSignalReliable, !desktopVisible else { return false }
        return windows.contains { w in
            abs(w.minX - screen.minX) <= 1 && abs(w.width - screen.width) <= 1
                && abs(w.maxY - screen.maxY) <= 1 && w.minY >= screen.minY - 1 && w.minY - screen.minY <= topInset + 2
        }
    }

    static func selfTest() {
        selfTestRan()
        let shape = CGRect(x: 800, y: 1100, width: 200, height: 32)   // top edge at y = 1132
        let closed = hoverZone(shape: shape, isOpen: false, physicalNotch: true)
        precondition(closed.contains(CGPoint(x: 900, y: 1132)) && closed.contains(CGPoint(x: 793, y: 1110)))
        precondition(!closed.contains(CGPoint(x: 900, y: 1090)) && !closed.contains(CGPoint(x: 780, y: 1120)))
        let handle = hoverZone(shape: CGRect(x: 800, y: 1126, width: 200, height: 6), isOpen: false, physicalNotch: false)
        precondition(handle.contains(CGPoint(x: 900, y: 1121)) && handle.contains(CGPoint(x: 900, y: 1132)) && !handle.contains(CGPoint(x: 900, y: 1118)))
        // A notch opened with a shortcut does not close when the pointer moves elsewhere.
        precondition(!closesOnLeave(isOpen: true, pointerEntered: false, keyboardPinned: false, keepOpenWhileTyping: true))
        precondition(closesOnLeave(isOpen: true, pointerEntered: true, keyboardPinned: false, keepOpenWhileTyping: true))
        precondition(!closesOnLeave(isOpen: true, pointerEntered: true, keyboardPinned: true, keepOpenWhileTyping: true))
        precondition(closesOnLeave(isOpen: true, pointerEntered: true, keyboardPinned: true, keepOpenWhileTyping: false))
        precondition(!closesOnLeave(isOpen: false, pointerEntered: true, keyboardPinned: false, keepOpenWhileTyping: true))
        // The pointer at the very top of a display belongs to that display, not to the first one.
        let external = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        precondition(contains(external, CGPoint(x: 2000, y: 1080)) && !external.contains(CGPoint(x: 2000, y: 1080)))
        precondition(!contains(external, CGPoint(x: 3432, y: 500)))
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        // Notched display: the full-screen window starts below the camera housing (observed on this Mac with macOS 27: 0,39 on a 38 pt notch).
        precondition(isFullScreen(windows: [CGRect(x: 0, y: 39, width: 1512, height: 943)], screen: screen, topInset: 38, desktopVisible: false))
        precondition(isFullScreen(windows: [screen], screen: screen, topInset: 24, desktopVisible: false))
        // The same frame from a zoomed window (auto-hidden menu bar and Dock) in a normal Space: the desktop is still there.
        precondition(!isFullScreen(windows: [CGRect(x: 0, y: 39, width: 1512, height: 943)], screen: screen, topInset: 38, desktopVisible: true))
        precondition(!isFullScreen(windows: [CGRect(x: 0, y: 39, width: 1512, height: 900)], screen: screen, topInset: 38, desktopVisible: false))
        precondition(!isFullScreen(windows: [CGRect(x: 0, y: 200, width: 1512, height: 782)], screen: screen, topInset: 38, desktopVisible: false))
        precondition(!isFullScreen(windows: [], screen: screen, topInset: 38, desktopVisible: false))
        // No Finder desktop (desktop items off, or Finder quit): a zoomed window with an auto-hidden menu bar looks
        // like full screen. Uncertain, so the notch stays available.
        precondition(!isFullScreen(windows: [CGRect(x: 0, y: 39, width: 1512, height: 943)], screen: screen, topInset: 38,
                                   desktopVisible: false, desktopSignalReliable: false))
        // A window on another display does not count.
        precondition(!isFullScreen(windows: [CGRect(x: 1512, y: 0, width: 1920, height: 1080)], screen: screen, topInset: 38, desktopVisible: false))
        // Display change: an unchanged display keeps its window (and an open notch); a moved, resized or new display
        // gets a new one; a removed display's window goes; two identical layouts never share one window.
        let a = NotchLayoutKey(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982), notch: CGSize(width: 185, height: 32))
        let b = NotchLayoutKey(displayID: 3, frame: CGRect(x: 0, y: 982, width: 1920, height: 1080), notch: nil)
        let bMoved = NotchLayoutKey(displayID: 3, frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), notch: nil)
        precondition(NotchLayoutKey.match(old: [a, b], wanted: [a]) == [0])
        precondition(NotchLayoutKey.match(old: [a], wanted: [a, b]) == [0, nil])
        precondition(NotchLayoutKey.match(old: [a, b], wanted: [a, bMoved]) == [0, nil])
        precondition(NotchLayoutKey.match(old: [b, a], wanted: [a, b]) == [1, 0])
        precondition(NotchLayoutKey.match(old: [a], wanted: [a, a]) == [0, nil])
        let tuned = NotchLayoutKey(displayID: 1, frame: a.frame, notch: a.notch, widthFineTune: 4)
        precondition(NotchLayoutKey.match(old: [a], wanted: [tuned]) == [nil])
        // Swipe or Esc close: hover does not reopen until the pointer has left the notch.
        precondition(!hoverMayOpen(isOpen: false, fullScreenApp: false, hoverEnabled: true, suppressedUntilExit: true))
        precondition(hoverMayOpen(isOpen: false, fullScreenApp: false, hoverEnabled: true, suppressedUntilExit: false))
        precondition(!hoverMayOpen(isOpen: false, fullScreenApp: true, hoverEnabled: true, suppressedUntilExit: false))
        // Full sequence: close by swipe or Esc with the pointer on the notch, move inside the zone (stays closed),
        // leave, enter again (opens).
        var gate = HoverGate()
        gate.userClosed(pointerOnNotch: true)
        precondition(!gate.mayOpen(isOpen: false, fullScreenApp: false, hoverEnabled: true), "moves inside after a swipe close")
        precondition(!gate.mayOpen(isOpen: false, fullScreenApp: false, hoverEnabled: true), "still inside")
        gate.pointerLeft()
        precondition(gate.mayOpen(isOpen: false, fullScreenApp: false, hoverEnabled: true), "entered again")
        // Esc with the pointer elsewhere does not hold hover back.
        var away = HoverGate()
        away.userClosed(pointerOnNotch: false)
        precondition(away.mayOpen(isOpen: false, fullScreenApp: false, hoverEnabled: true))
    }
}

/// One notch per screen.
@MainActor
final class NotchController {
    static let windowSize = CGSize(width: 960, height: 420)

    private(set) var screen: NSScreen
    let key: NotchLayoutKey
    let model: NotchModel
    let panel: NotchPanel
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var gate = NotchGeometry.HoverGate()

    init(screen: NSScreen) {
        self.screen = screen
        key = NotchLayoutKey(screen)
        let g = Settings.general.value
        let physical = screen.physicalNotchSize
        var size = physical ?? CGSize(width: g.handleWidth, height: max(NSStatusBar.system.thickness, 24))
        size.width += g.notchWidthFineTune
        size.height += g.notchHeightFineTune
        model = NotchModel(screenID: screen.displayID, notchSize: size, hasPhysicalNotch: physical != nil)

        panel = NotchPanel(frame: Self.panelFrame(on: screen))
        panel.sharingType = g.showNotchInScreenshots ? .readOnly : .none
        let host = NSHostingView(rootView: NotchRootView(model: model)
            .frame(width: Self.windowSize.width, height: Self.windowSize.height, alignment: .top))
        host.sizingOptions = []
        panel.contentView = host
        panel.orderFrontRegardless()
        model.onClose = { [weak panel] in
            panel?.makeFirstResponder(nil)
            panel?.resignKey()
        }
    }

    private static func panelFrame(on screen: NSScreen) -> CGRect {
        let f = screen.frame
        return CGRect(x: f.midX - windowSize.width / 2, y: f.maxY - windowSize.height, width: windowSize.width, height: windowSize.height)
    }

    /// Same layout, new NSScreen object (AppKit replaces them on every display change).
    func adopt(_ screen: NSScreen) {
        self.screen = screen
        panel.setFrame(Self.panelFrame(on: screen), display: false)
        panel.orderFrontRegardless()
    }

    func tearDown() {
        openWork?.cancel(); closeWork?.cancel()
        panel.orderOut(nil); panel.close()
    }

    /// Closes on the user's request while the pointer may still be on the notch.
    func closeByUser() {
        gate.userClosed(pointerOnNotch: model.hovering)
        closeNow()
    }

    func closeNow() {
        openWork?.cancel(); openWork = nil
        closeWork?.cancel(); closeWork = nil
        model.close()
        if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
    }

    /// Shape rect in screen coordinates.
    var shapeRect: CGRect {
        let s = model.shapeSize, f = screen.frame
        return CGRect(x: f.midX - s.width / 2, y: f.maxY - s.height, width: s.width, height: s.height)
    }

    /// Called for every pointer move (global and local monitors).
    func pointerMoved(to p: CGPoint, draggingFiles: Bool) {
        let rect = shapeRect
        let inside = NotchGeometry.hoverZone(shape: rect, isOpen: model.isOpen, physicalNotch: model.hasPhysicalNotch).contains(p)
        // Assigning this crosses to the window server: only write it when it changes.
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }

        if draggingFiles {
            let dropZone = rect.insetBy(dx: -120, dy: -60)
            if dropZone.contains(p) {
                if panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }
                if !model.isDraggingFiles {
                    model.isDraggingFiles = true
                    model.open(.tray)
                    model.pointerEntered = true
                }
            }
            return
        }

        if inside != model.hovering {
            withAnimation(Motion.snappy) { model.hovering = inside }
        }
        if inside {
            if model.isOpen { model.pointerEntered = true }
            closeWork?.cancel(); closeWork = nil
            guard openWork == nil, gate.mayOpen(isOpen: model.isOpen, fullScreenApp: model.fullScreenApp,
                                                hoverEnabled: Settings.general.value.alwaysOpenNotchOnHover) else { return }
            let work = DispatchWorkItem { [weak self] in
                self?.openWork = nil
                guard let self, self.model.hovering, !self.model.isOpen else { return }
                self.model.open()
            }
            openWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Settings.general.value.hoverOpenDelay, execute: work)
        } else {
            gate.pointerLeft()
            openWork?.cancel(); openWork = nil
            let g = Settings.general.value
            guard closeWork == nil, NotchGeometry.closesOnLeave(isOpen: model.isOpen, pointerEntered: model.pointerEntered,
                                                                keyboardPinned: model.keyboardPinned,
                                                                keepOpenWhileTyping: g.preventUnhoverCloseWhenTyping) else { return }
            let work = DispatchWorkItem { [weak self] in
                self?.closeWork = nil
                guard let self, !self.model.hovering else { return }
                self.closeNow()
            }
            closeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }
    }

    func dragEnded(at p: CGPoint) {
        guard model.isDraggingFiles else { return }
        model.isDraggingFiles = false
        if !shapeRect.insetBy(dx: -6, dy: -8).contains(p) { closeNow() }
    }
}

/// Owns all notch controllers and the pointer monitors.
@MainActor
final class NotchManager {
    static let shared = NotchManager()
    private(set) var controllers: [NotchController] = []
    private var monitors: [Any] = []
    private var dragChangeCount = NSPasteboard(name: .drag).changeCount
    private var dragHasFiles = false
    private var dragStartedInApp = false

    func start() {
        rebuild()
        let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { NotchManager.shared.rebuild() }
        }
        // Sleep: close open notches, so the Mac never wakes to a notch that stays open with no pointer on it.
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { NotchManager.shared.controllers.forEach { $0.closeNow() } }
        }
        // Wake: displays come back one by one and may change; check again once they have settled.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { NotchManager.shared.rebuild() } }
            }
        }
        // A new Space or a full-screen app: keep the panels in front and check which displays are full screen.
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { NotchManager.shared.spaceChanged() }
                // Entering full screen animates; look again when the animation is over.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { MainActor.assumeIsolated { NotchManager.shared.refreshFullScreen() } }
            }
        }
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in self?.handleMove() } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] e in self?.handleMove(); return e } as Any)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in self?.mouseDown(inApp: false) } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] e in self?.mouseDown(inApp: true); return e } as Any)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in self?.mouseUp() } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] e in self?.mouseUp(); return e } as Any)
        // Two-finger swipe on the notch: down opens it, up closes it.
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in self?.scrolled(e) ?? e } as Any)
    }

    /// Screens that get a notch with the current settings. screens.first is the display with the menu bar.
    private func wantedScreens() -> [NSScreen] {
        let g = Settings.general.value
        return NSScreen.screens.filter { screen in
            let notched = screen.physicalNotchSize != nil
            switch g.displaySelection {
            case .notchedOnly where !notched: return false
            case .mainOnly where screen != NSScreen.screens.first: return false
            default: break
            }
            return notched || g.enableOnNonNotchScreens
        }
    }

    /// Matches notch windows to the displays. A display whose layout did not change keeps its window, so a
    /// display change elsewhere (or a wake) does not close an open notch or lose text being typed in it.
    func rebuild() {
        let old = controllers, screens = wantedScreens()
        let reuse = NotchLayoutKey.match(old: old.map(\.key), wanted: screens.map(NotchLayoutKey.init))
        controllers = zip(screens, reuse).map { screen, i in
            guard let i else { return NotchController(screen: screen) }
            old[i].adopt(screen)
            return old[i]
        }
        for (i, c) in old.enumerated() where !reuse.contains(i) { c.tearDown() }
        refreshFullScreen()
    }

    private func spaceChanged() {
        for c in controllers { c.panel.orderFrontRegardless() }
        refreshFullScreen()
    }

    /// Marks each display that a full-screen app owns (Settings › General › Hide in full screen).
    func refreshFullScreen() {
        guard Settings.general.value.hideInFullScreen, !controllers.isEmpty else {
            controllers.forEach { if $0.model.fullScreenApp { $0.model.fullScreenApp = false } }
            return
        }
        let me = getpid()
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
        var windows: [CGRect] = [], desktops: [CGRect] = []
        for w in info {
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { continue }
            let layer = w[kCGWindowLayer as String] as? Int
            if layer == desktopLevel { desktops.append(r) }
            else if layer == 0, (w[kCGWindowOwnerPID as String] as? pid_t) != me { windows.append(r) }
        }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        for c in controllers {
            let f = c.screen.frame
            let cg = CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
            let inset = max(c.screen.safeAreaInsets.top, NSStatusBar.system.thickness)
            let full = NotchGeometry.isFullScreen(windows: windows, screen: cg, topInset: inset,
                                                  desktopVisible: desktops.contains { $0.intersects(cg) },
                                                  desktopSignalReliable: Self.finderDrawsDesktop())
            if c.model.fullScreenApp != full {
                withAnimation(Motion.snappy) { c.model.fullScreenApp = full }
                // One line per change (not per check), so a dev run can show what the detector decided.
                if AppPaths.sandbox != nil { FileHandle.standardError.write(Data("fullscreen display \(c.model.screenID): \(full)\n".utf8)) }
            }
        }
    }

    /// Finder draws the desktop window the full-screen rule relies on: it runs and desktop items are not turned off
    /// (com.apple.finder CreateDesktop, read only).
    static func finderDrawsDesktop() -> Bool {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").isEmpty else { return false }
        let v = CFPreferencesCopyAppValue("CreateDesktop" as CFString, "com.apple.finder" as CFString)
        if let b = v as? Bool { return b }
        if let s = v as? String { return !["0", "false", "no"].contains(s.lowercased()) }
        return true
    }

    /// Controller under the pointer, else the one on the menu-bar display.
    var activeController: NotchController? {
        let p = NSEvent.mouseLocation
        return controllers.first { NotchGeometry.contains($0.screen.frame, p) } ?? controllers.first
    }

    private func mouseDown(inApp: Bool) {
        dragChangeCount = NSPasteboard(name: .drag).changeCount
        dragHasFiles = false
        dragStartedInApp = inApp
        guard !inApp else { return }
        // A click in another app closes an open notch, even one pinned by a text field.
        let p = NSEvent.mouseLocation
        for c in controllers where c.model.isOpen && !c.shapeRect.contains(p) { c.closeNow() }
    }

    private func handleMove() {
        let p = NSEvent.mouseLocation
        if NSEvent.pressedMouseButtons & 1 == 1 {
            // Only drags that start outside the notch can bring files in (a scrubber drag must not open the tray).
            let pb = NSPasteboard(name: .drag)
            if !dragStartedInApp, pb.changeCount != dragChangeCount { dragHasFiles = pb.types?.contains(.fileURL) ?? false }
        } else if dragHasFiles || controllers.contains(where: { $0.model.isDraggingFiles }) {
            // The mouse-up was eaten by a drag session (e.g. dragging a tray file out): end the drag here.
            mouseUp()
        }
        if dragHasFiles { DragShelfStore.shared.dragMoved(to: p) }
        for c in controllers { c.pointerMoved(to: p, draggingFiles: dragHasFiles) }
    }

    private func mouseUp() {
        DragShelfStore.shared.dragEnded()
        let p = NSEvent.mouseLocation
        dragHasFiles = false
        for c in controllers { c.dragEnded(at: p) }
    }

    /// A deliberate vertical swipe on the closed notch opens it; on the open notch's top bar it closes it.
    /// Scrolls inside the content (lists, lyrics) are left alone.
    private func scrolled(_ e: NSEvent) -> NSEvent? {
        guard e.window is NotchPanel, e.hasPreciseScrollingDeltas, e.phase == .began || e.phase == .changed,
              abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX) * 2, abs(e.scrollingDeltaY) >= 4,
              let c = controllers.first(where: { $0.panel === e.window }) else { return e }
        // Natural scrolling: fingers moving down give a positive delta.
        let down = (e.scrollingDeltaY > 0) == e.isDirectionInvertedFromDevice
        if !c.model.isOpen, down {
            c.model.open()
            c.model.pointerEntered = true
            return nil
        }
        let p = NSEvent.mouseLocation
        if c.model.isOpen, !down, p.y >= c.screen.frame.maxY - c.model.topBarHeight {
            c.closeByUser()
            return nil
        }
        return e
    }

    func open(_ mode: NotchMode) { activeController?.model.toggle(mode) }
}
