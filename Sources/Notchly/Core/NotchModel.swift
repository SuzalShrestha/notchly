import SwiftUI

/// Open-notch destinations, one per tab.
enum NotchMode: String, CaseIterable, Codable, Identifiable {
    case nook, music, calendar, tray, prompter, clipboard, agents
    var id: String { rawValue }

    var title: String {
        switch self {
        case .nook: "Nook"
        case .music: "Music"
        case .calendar: "Calendar"
        case .tray: "Tray"
        case .prompter: "Prompter"
        case .clipboard: "Clipboard"
        case .agents: "Agents"
        }
    }

    var symbol: String {
        switch self {
        case .nook: "square.grid.2x2.fill"
        case .music: "music.note"
        case .calendar: "calendar"
        case .tray: "tray.fill"
        case .prompter: "text.alignleft"
        case .clipboard: "doc.on.clipboard.fill"
        case .agents: "sparkles"
        }
    }

    /// Navigation shortcut digit: the tab's place in the dock.
    var shortcutDigit: Int {
        switch self {
        case .nook: 1; case .music: 2; case .calendar: 3; case .tray: 4
        case .prompter: 5; case .clipboard: 6; case .agents: 7
        }
    }

    /// Widest tab; computed once instead of on every layout pass.
    static let maxContentWidth: CGFloat = allCases.map(\.contentSize.width).max() ?? 680

    /// Content area below the top bar, on an 8 pt grid; each tab is as tall as its content needs.
    var contentSize: CGSize {
        switch self {
        case .nook: CGSize(width: 688, height: 160)
        case .music: CGSize(width: 576, height: 160)
        case .calendar: CGSize(width: 640, height: 200)
        case .tray: CGSize(width: 624, height: 152)
        case .prompter: CGSize(width: 608, height: 192)
        case .clipboard: CGSize(width: 752, height: 192)
        case .agents: CGSize(width: 688, height: 224)
        }
    }
}

/// Per-screen notch state.
@MainActor @Observable
final class NotchModel {
    let screenID: CGDirectDisplayID
    var notchSize: CGSize
    var hasPhysicalNotch: Bool
    var isOpen = false
    var editingWidgets = false
    var utility: NotchUtility?
    var mode: NotchMode = .nook
    var hovering = false
    var isDraggingFiles = false
    /// A text field inside the notch has focus; keep it open on unhover.
    var keyboardPinned = false
    /// The pointer has been on the open notch since it opened. Only then does moving away close it: a notch opened
    /// with a shortcut or the menu stays open until the pointer visits it, a click elsewhere, or Esc.
    @ObservationIgnored var pointerEntered = false
    /// A full-screen app owns this display: the closed notch draws nothing and hover does not open it.
    var fullScreenApp = false
    /// The tab being opened sits right of the current one in the dock: its content comes in from that side.
    @ObservationIgnored private(set) var movesForward = true
    /// Last mode the user picked; reopening returns there.
    @ObservationIgnored var lastMode: NotchMode = .nook
    /// Set by the window controller: gives keyboard focus back when the notch closes.
    @ObservationIgnored var onClose: (() -> Void)?

    init(screenID: CGDirectDisplayID, notchSize: CGSize, hasPhysicalNotch: Bool) {
        self.screenID = screenID
        self.notchSize = notchSize
        self.hasPhysicalNotch = hasPhysicalNotch
    }

    var topBarHeight: CGFloat { max(notchSize.height, 28) }

    /// Size of the black shape for the current state.
    var shapeSize: CGSize {
        if isOpen {
            let pad = Settings.general.value.contentPadding
            // One width for every tab so the navigation dock never moves under the pointer.
            let width = NotchMode.maxContentWidth + pad * 2
            return CGSize(width: max(width, notchSize.width + 260), height: topBarHeight + mode.contentSize.height + pad * 2)
        }
        // Full screen: nothing beside the camera, and no handle over the app (shortcuts still open the notch).
        if fullScreenApp {
            return hasPhysicalNotch ? notchSize : CGSize(width: Settings.general.value.handleWidth, height: 0)
        }
        if let a = LiveActivityCenter.shared.current {
            return CGSize(width: notchSize.width + a.leadingWidth + a.trailingWidth + 24, height: notchSize.height)
        }
        if hasPhysicalNotch || hovering { return notchSize }
        // Displays without a notch rest as a thin handle (Settings: handleWidth × handleHeight).
        let g = Settings.general.value
        return CGSize(width: g.handleWidth, height: g.handleHeight)
    }

    func open(_ mode: NotchMode? = nil) {
        let target = mode ?? lastMode
        guard !isOpen || self.mode != target else { return }
        if !isOpen, !Settings.general.value.disableHaptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        if !isOpen { pointerEntered = hovering }
        aim(at: target)
        withAnimation(Motion.open(speed: Settings.general.value.notchOpenSpeed.multiplier)) {
            self.mode = target
            isOpen = true
        }
    }

    func select(_ mode: NotchMode) {
        lastMode = mode
        keyboardPinned = false
        aim(at: mode)
        withAnimation(Motion.snappy) { self.mode = mode }
    }

    private func aim(at target: NotchMode) {
        utility = nil
        if target != .nook { editingWidgets = false }
        let all = NotchMode.allCases
        movesForward = (all.firstIndex(of: target) ?? 0) >= (all.firstIndex(of: mode) ?? 0)
    }

    func close() {
        guard isOpen else { return }
        keyboardPinned = false
        onClose?()
        withAnimation(Motion.close(speed: Settings.general.value.notchOpenSpeed.multiplier)) {
            utility = nil
            editingWidgets = false
            isOpen = false
            isDraggingFiles = false
        }
    }

    func toggle(_ mode: NotchMode) {
        if isOpen && self.mode == mode { close() } else { open(mode); lastMode = mode }
    }
}
