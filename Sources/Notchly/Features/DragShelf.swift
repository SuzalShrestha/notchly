import SwiftUI

/// Drag Shelf: shake the pointer while dragging files and a small shelf appears under it to hold them. Drop the files
/// in, carry on, and drag them out later (or send them to the Tray). The files stay where they are on disk; the
/// Drag Shelf only keeps references for this session. Uses the pointer monitors the notch already has (no permission).
struct ShakeDetector {
    /// Horizontal direction changes needed, each after at least `minTravel` points, within `window` seconds.
    var reversals = 4
    var minTravel: CGFloat = 28
    var window: TimeInterval = 0.9

    private var anchorX: CGFloat?
    private var direction = 0
    private var turns: [TimeInterval] = []

    /// Feeds one pointer position; true when this move completes a shake.
    mutating func add(x: CGFloat, at t: TimeInterval) -> Bool {
        guard let a = anchorX else { anchorX = x; return false }
        let dx = x - a
        let dir = dx > 0 ? 1 : -1
        if direction == 0 || dir == direction {
            if direction == 0, abs(dx) >= minTravel { direction = dir; anchorX = x }
            else if dir == direction, (dir > 0 ? x > a : x < a) { anchorX = x }   // keep the far point of this stroke
            return false
        }
        guard abs(dx) >= minTravel else { return false }
        direction = dir
        anchorX = x
        turns.append(t)
        turns.removeAll { t - $0 > window }
        if turns.count >= reversals { reset(); return true }
        return false
    }

    mutating func reset() { anchorX = nil; direction = 0; turns = [] }
}

struct DragShelfSettings: Codable, Equatable { var enabled = true }

@MainActor @Observable
final class DragShelfStore {
    static let shared = DragShelfStore()
    static let settings: Setting<DragShelfSettings> = {
        // Import the pre-release key once. Never override an explicit current setting.
        let defaults = AppPaths.defaults
        if defaults.object(forKey: "dragShelfSettings") == nil, let old = defaults.data(forKey: "pocketSettings") {
            defaults.set(old, forKey: "dragShelfSettings")
        }
        return Setting("dragShelfSettings", default: DragShelfSettings())
    }()
    private(set) var files: [URL] = []
    @ObservationIgnored private var panel: NotchPanel?
    @ObservationIgnored private var shake = ShakeDetector()

    /// Called on every pointer move while a file drag is in progress.
    func dragMoved(to p: CGPoint) {
        guard Self.settings.value.enabled, panel == nil else { return }
        if shake.add(x: p.x, at: ProcessInfo.processInfo.systemUptime) { show(at: p) }
    }

    func dragEnded() { shake.reset() }

    func add(_ urls: [URL]) {
        for u in urls where !files.contains(u) { files.append(u) }
    }

    func remove(_ url: URL) {
        files.removeAll { $0 == url }
        if files.isEmpty { close() }
    }

    func moveAllToTray() {
        TrayStore.shared.add(files)
        close()
    }

    func close() {
        files = []
        panel?.orderOut(nil); panel?.close(); panel = nil
    }

    // Drag sessions can consume mouse-up. Poll only while the shelf is empty.
    // Give asynchronous drop providers time to start before closing the panel.
    private var pendingDrops = 0
    func load(_ provider: NSItemProvider) {
        pendingDrops += 1
        let target = panel
        _ = provider.loadObject(ofClass: URL.self) { [weak self, weak target] url, _ in
            DispatchQueue.main.async {
                guard let self, let target, self.panel === target else { return }
                self.pendingDrops -= 1
                if let url, url.isFileURL { self.add([url]) }
            }
        }
    }

    private func show(at p: CGPoint) {
        let size = CGSize(width: 236, height: 150)
        let screen = NSScreen.screens.first { $0.frame.contains(p) }?.visibleFrame ?? .zero
        var origin = CGPoint(x: p.x - size.width / 2, y: p.y - size.height - 24)
        origin.x = min(max(origin.x, screen.minX + 8), screen.maxX - size.width - 8)
        origin.y = min(max(origin.y, screen.minY + 8), screen.maxY - size.height - 8)
        let w = NotchPanel(frame: CGRect(origin: origin, size: size))
        w.level = .floating
        w.ignoresMouseEvents = false
        w.sharingType = Settings.general.value.showNotchInScreenshots ? .readOnly : .none
        w.contentView = NSHostingView(rootView: DragShelfView().frame(width: size.width, height: size.height))
        w.orderFrontRegardless()
        panel = w
        pendingDrops = 0
        Task { @MainActor [weak w] in
            while let window = w, panel === window, files.isEmpty {
                try? await Task.sleep(for: .seconds(1))
                guard panel === window, files.isEmpty else { return }
                if NSEvent.pressedMouseButtons & 1 == 0 && pendingDrops == 0 { close() }
            }
        }
    }

    static func selfTest() {
        selfTestRan()
        var d = ShakeDetector()
        var t = 0.0, shook = false
        // Four quick left-right strokes of 60 pt: a shake.
        for x in [500.0, 560, 500, 560, 500, 560] { t += 0.08; shook = d.add(x: x, at: t) || shook }
        precondition(shook, "quick shake")
        // Slow strokes (0.5 s apart) and tiny wobbles are not a shake.
        var slow = ShakeDetector(); t = 0; shook = false
        for x in [500.0, 560, 500, 560, 500, 560] { t += 0.5; shook = slow.add(x: x, at: t) || shook }
        precondition(!shook, "slow strokes")
        var tiny = ShakeDetector(); t = 0; shook = false
        for x in [500.0, 510, 500, 510, 500, 510, 500, 510] { t += 0.05; shook = tiny.add(x: x, at: t) || shook }
        precondition(!shook, "tiny wobble")
        // A straight drag is not a shake.
        var straight = ShakeDetector(); t = 0; shook = false
        for x in stride(from: 100.0, to: 900, by: 40) { t += 0.03; shook = straight.add(x: x, at: t) || shook }
        precondition(!shook, "straight drag")
    }
}

/// The Drag Shelf: a drop target, then the held files, each draggable out again.
struct DragShelfView: View {
    @State private var targeted = false
    var body: some View {
        let store = DragShelfStore.shared
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                WidgetHeader(symbol: "tray.and.arrow.down.fill", title: "Drag Shelf",
                             trailing: store.files.isEmpty ? nil : "\(store.files.count)")
                if !store.files.isEmpty {
                    Button("To Tray") { store.moveAllToTray() }
                        .buttonStyle(GhostButtonStyle(compact: true))
                        .help("Move these files to the Tray")
                }
                RoundButton(symbol: "xmark", size: 22, label: "Close Drag Shelf") { store.close() }
            }
            if store.files.isEmpty {
                VStack(spacing: Space.xs) {
                    Image(systemName: "arrow.down.doc").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.secondaryText)
                    Text("Drop files here").font(Theme.title(13)).foregroundStyle(.white.opacity(0.85))
                    Text("They wait here until you drag them out.").font(Theme.caption).foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s) {
                        ForEach(store.files, id: \.self) { url in
                            VStack(spacing: Space.xxs) {
                                TrayThumbnail(url: url, size: 44)
                                Text(url.lastPathComponent).font(Theme.micro).foregroundStyle(Theme.secondaryText).lineLimit(1).frame(width: 60)
                            }
                            .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                            .copyOnlyFileDrag()
                            .contextMenu { Button("Remove from Drag Shelf") { store.remove(url) } }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(url.lastPathComponent)
                            .accessibilityHint("Drag out to use it")
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.panel.opacity(0.92), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(targeted ? Theme.blue : Theme.hairlineStrong, lineWidth: targeted ? 1.5 : 0.5))
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            for p in providers { store.load(p) }
            return true
        }
    }
}
