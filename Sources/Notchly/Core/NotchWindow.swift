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

    /// True when leaving the notch should close it.
    static func closesOnLeave(isOpen: Bool, pointerEntered: Bool, keyboardPinned: Bool, keepOpenWhileTyping: Bool) -> Bool {
        isOpen && pointerEntered && !(keyboardPinned && keepOpenWhileTyping)
    }

    /// A screen frame that also holds its top edge, so the pointer at y == maxY maps to that screen.
    static func contains(_ frame: CGRect, _ p: CGPoint) -> Bool {
        p.x >= frame.minX && p.x < frame.maxX && p.y >= frame.minY && p.y <= frame.maxY
    }

    /// A full-screen app has a normal-level window that covers the whole display, menu bar area included.
    /// `windows` and `screen` are in Core Graphics coordinates (origin at the top left of the main display).
    static func isFullScreen(windows: [CGRect], screen: CGRect) -> Bool {
        windows.contains { w in
            abs(w.minX - screen.minX) <= 1 && abs(w.minY - screen.minY) <= 1
                && abs(w.width - screen.width) <= 1 && abs(w.height - screen.height) <= 1
        }
    }

    static func selfTest() {
        let shape = CGRect(x: 800, y: 1100, width: 200, height: 32)   // top edge at y = 1132
        let closed = hoverZone(shape: shape, isOpen: false, physicalNotch: true)
        precondition(closed.contains(CGPoint(x: 900, y: 1132)) && closed.contains(CGPoint(x: 793, y: 1110)))
        precondition(!closed.contains(CGPoint(x: 900, y: 1090)) && !closed.contains(CGPoint(x: 780, y: 1120)))
        let handle = hoverZone(shape: CGRect(x: 808, y: 1124, width: 184, height: 8), isOpen: false, physicalNotch: false)
        precondition(handle.contains(CGPoint(x: 900, y: 1119)) && handle.contains(CGPoint(x: 900, y: 1132)))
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
        precondition(isFullScreen(windows: [CGRect(x: 0, y: 0, width: 1512, height: 982)], screen: screen))
        // A zoomed window stops under the menu bar: not full screen.
        precondition(!isFullScreen(windows: [CGRect(x: 0, y: 39, width: 1512, height: 943)], screen: screen))
        precondition(!isFullScreen(windows: [], screen: screen))
    }
}

/// One notch per screen (WindowsManager.DisplayKit in the original).
@MainActor
final class NotchController {
    static let windowSize = CGSize(width: 960, height: 420)

    private(set) var screen: NSScreen
    let key: NotchLayoutKey
    let model: NotchModel
    let panel: NotchPanel
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?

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
            guard !model.isOpen, !model.fullScreenApp, Settings.general.value.alwaysOpenNotchOnHover, openWork == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                self?.openWork = nil
                guard let self, self.model.hovering, !self.model.isOpen else { return }
                self.model.open()
            }
            openWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Settings.general.value.hoverOpenDelay, execute: work)
        } else {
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
        var old = controllers
        controllers = wantedScreens().map { screen in
            let key = NotchLayoutKey(screen)
            if let i = old.firstIndex(where: { $0.key == key }) {
                let kept = old.remove(at: i)
                kept.adopt(screen)
                return kept
            }
            return NotchController(screen: screen)
        }
        old.forEach { $0.tearDown() }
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
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows: [CGRect] = info.compactMap { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowOwnerPID as String] as? pid_t) != me,
                  let b = w[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: b)
        }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        for c in controllers {
            let f = c.screen.frame
            let cg = CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
            let full = NotchGeometry.isFullScreen(windows: windows, screen: cg)
            if c.model.fullScreenApp != full { withAnimation(Motion.snappy) { c.model.fullScreenApp = full } }
        }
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
        for c in controllers { c.pointerMoved(to: p, draggingFiles: dragHasFiles) }
    }

    private func mouseUp() {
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
            c.closeNow()
            return nil
        }
        return e
    }

    func open(_ mode: NotchMode) { activeController?.model.toggle(mode) }
}
