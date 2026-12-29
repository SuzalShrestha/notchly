import AVFoundation
import SwiftUI

/// Starts every feature service once at launch.
@MainActor
enum Features {
    static func start() {
        MediaFeature.start()
        TrayFeature.start()
        ClipboardFeature.start()
        CalendarFeature.start()
        AgentsFeature.start()
        OptionalAccess.preferences.value.restore()
    }

    /// `Notchly --selftest`: runs each feature's assert-based checks, then exits.
    static func selfTest() {
        selfTestRan()
        // A test run must never read or write the installed app's data, preferences or agent hook files.
        let sandbox = AppPaths.sandbox?.path ?? "/nonexistent"
        precondition(DataFile.folder.path.hasPrefix(sandbox) && AppPaths.home.path == sandbox && AppPaths.defaults != .standard)
        let l = AppPaths.layout
        print("paths: data \(l.dataFolder.path) | prefs \(l.preferencesSuite ?? "app domain") | socket \(l.socket.path) | hooks \(l.hookURLs[0].deletingLastPathComponent().deletingLastPathComponent().path) | update \(l.mayUpdate) | login \(l.mayUseLoginItem)")
        // Hook targets and usage logs come from the same list the path test checks.
        precondition(Set(HookTarget.all.map(\.path)) == Set(PathLayout.hookFiles) && HookTarget.all.allSatisfy { $0.url.path.hasPrefix(sandbox) })
        precondition(!Updates.canInstall)
        // Each check prints its name; the list at the end must match, so a lost call fails the run instead of hiding.
        var ran: [String] = []
        func check(_ name: String, _ body: () -> Void) { body(); ran.append(name) }
        check("notch geometry") { NotchGeometry.selfTest() }
        check("drag shelf shake") { DragShelfStore.selfTest() }
        check("nook move") {
            let row: [NookWidget] = [.calendar, .weather, .timer]
            precondition(NookFeature.reordered(row, moving: .timer, onto: .calendar) == [.timer, .calendar, .weather])
            precondition(NookFeature.reordered(row, moving: .calendar, onto: .timer) == [.weather, .timer, .calendar])
            precondition(NookFeature.reordered(row, moving: .media, onto: .timer) == row)
            precondition(NookFeature.reordered(row, moving: .timer, onto: .timer) == row)
            precondition(NookFeature.moved([.media, .calendar, .timer], .calendar, by: 1) == [.media, .timer, .calendar])
            precondition(NookFeature.moved([.media, .calendar], .media, by: -1) == [.media, .calendar])
        }
        check("login item gate") { LoginItem.selfTest() }
        check("text contrast") {
            // Secondary and tertiary text stay readable on the panel (black) and on cards (white 0.11).
            for a in Theme.textOpacities { precondition(Theme.contrast(whiteAlpha: a, on: 0) >= 4.5 && Theme.contrast(whiteAlpha: a, on: 0.11) >= 4.5) }
            precondition(Theme.contrast(whiteAlpha: 0.32, on: 0) < 4.5)   // the old tertiary value failed AA
        }
        precondition(ran == ["notch geometry", "drag shelf shake", "nook move", "login item gate", "text contrast"], "\(ran)")
        print("selftest checks: " + ran.joined(separator: ", "))
        OptionalAccess.selfTest()
        BluetoothMonitor.selfTest()
        Downloads.selfTest()
        MessagesStore.selfTest()
        VolumeKeys.selfTest()
        Mixer.selfTest()
        RemotePlayer.selfTest()
        MediaFeature.selfTest()
        TrayFeature.selfTest()
        ClipboardFeature.selfTest()
        CalendarFeature.selfTest()
        AgentsFeature.selfTest()
        AppInfo.selfTest()
        // Settings saved before a field existed keep their values; the new field takes its default.
        let old = Setting<GeneralSettings>.decode(Data(#"{"disableHaptics":true,"handleWidth":170}"#.utf8), default: GeneralSettings())
        precondition(old?.disableHaptics == true && old?.handleWidth == 170 && old?.contentPadding == 14)
        precondition(Setting<GeneralSettings>.decode(Data(#"{"notchOpenSpeed":"warp"}"#.utf8), default: GeneralSettings()) == nil)
        precondition(Setting<Bool>.decode(Data("false".utf8), default: true) == false)
        let partial = Setting<GeneralSettings>.decode(Data(#"{"showNotchInScreenshots": true}"#.utf8), default: GeneralSettings())
        precondition(partial?.showNotchInScreenshots == true && partial?.hideInFullScreen == true)
        print("selftest: ok")
    }
}

/// First line of every `selfTest()`: verify.sh checks that each definition in Sources printed this line.
func selfTestRan(_ file: String = #fileID) { print("selftest ran: \(file)") }

enum NookWidget: String, Codable, CaseIterable, Identifiable {
    case media, calendar, weather, timer, todoList, activity, aiUsage, pulse, clipboard, notes, tray, volume, shortcuts, mirror, quickApps
    var id: String { rawValue }

    var title: String {
        switch self {
        case .media: "Music"
        case .calendar: "Calendar"
        case .weather: "Weather"
        case .timer: "Timer"
        case .todoList: "To-dos"
        case .activity: "Activity"
        case .aiUsage: "AI Usage"
        case .pulse: "Pulse"
        case .clipboard: "Clipboard"
        case .notes: "Notes"
        case .tray: "Tray"
        case .volume: "Volume"
        case .shortcuts: "Shortcuts"
        case .mirror: "Mirror"
        case .quickApps: "Quick Apps"
        }
    }

    var symbol: String {
        switch self {
        case .media: "music.note"
        case .calendar: "calendar"
        case .weather: "cloud.sun.fill"
        case .timer: "timer"
        case .todoList: "checklist"
        case .activity: "square.grid.3x3.fill"
        case .aiUsage: "sparkles"
        case .pulse: "waveform.path.ecg"
        case .clipboard: "doc.on.clipboard"
        case .notes: "note.text"
        case .tray: "tray"
        case .volume: "speaker.wave.2.fill"
        case .shortcuts: "square.stack.3d.up.fill"
        case .mirror: "person.crop.square"
        case .quickApps: "app.badge"
        }
    }

    /// Width in Nook grid units: wide for media, standard for lists, compact for single readouts.
    var units: CGFloat {
        switch self {
        case .media: 5.5
        case .calendar, .timer, .todoList, .aiUsage, .clipboard, .notes, .shortcuts: 4
        case .weather, .pulse, .tray, .volume, .quickApps, .activity: 3
        case .mirror: 2.5
        }
    }
}

struct NookSettings: Codable, Equatable {
    var enabledWidgets: [NookWidget] = [.media, .calendar, .timer, .weather]
    var showDividers = false
}

@MainActor
enum NookFeature {
    static let settings = Setting("nookSettings", default: NookSettings())

    static func reordered(_ list: [NookWidget], moving source: NookWidget, onto target: NookWidget) -> [NookWidget] {
        guard let from = list.firstIndex(of: source), let to = list.firstIndex(of: target) else { return list }
        var result = list
        result.insert(result.remove(at: from), at: to)
        return result
    }

    /// Moves a widget one place left (-1) or right (+1) in the Nook row.
    static func move(_ w: NookWidget, by step: Int) {
        withAnimation(Motion.snappy) { settings.value.enabledWidgets = moved(settings.value.enabledWidgets, w, by: step) }
    }

    static func moved(_ list: [NookWidget], _ w: NookWidget, by step: Int) -> [NookWidget] {
        guard let i = list.firstIndex(of: w), list.indices.contains(i + step) else { return list }
        var out = list
        out.swapAt(i, i + step)
        return out
    }
}

struct NookView: View {
    @Environment(NotchModel.self) private var model
    var body: some View {
        let widgets = NookFeature.settings.value.enabledWidgets
        if model.editingWidgets {
            WidgetEditor()
        } else if widgets.isEmpty {
            EmptyState(symbol: "square.grid.2x2", title: "Your Nook is empty") {
                Button("Add Widgets") { model.editingWidgets = true }.buttonStyle(GhostButtonStyle(compact: true))
            }
        } else {
            GeometryReader { geo in
                let gap: CGFloat = 10
                let total = widgets.reduce(0) { $0 + $1.units }
                let fitUnit = (geo.size.width - gap * CGFloat(widgets.count - 1)) / total
                let unit = max(fitUnit, 38)
                let row = HStack(spacing: gap) {
                    ForEach(widgets) { w in
                        NookWidgetView(widget: w).frame(width: w.units * unit, height: geo.size.height)
                            .contextMenu { NookWidgetMenu(widget: w, model: model) }
                    }
                }
                if unit > fitUnit {
                    ScrollView(.horizontal, showsIndicators: false) { row }
                } else {
                    row
                }
            }
        }
    }
}

/// A drag is valid only inside the editor that started it.
private struct WidgetEditor: View {
    @Environment(NotchModel.self) private var model
    @State private var token = UUID().uuidString
    @State private var target: NookWidget?

    var body: some View {
        let settings = NookFeature.settings
        let row = settings.value.enabledWidgets
        let available = NookWidget.allCases.filter { !row.contains($0) }
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.m) {
                Text("Your widgets").font(Theme.title(13))
                Text(row.isEmpty ? "Choose a widget below" : "Drag to reorder or choose a widget below to add it").font(Theme.caption).foregroundStyle(Theme.secondaryText)
                Spacer()
                Button("Done") { withAnimation(Motion.snappy) { model.editingWidgets = false } }
                    .buttonStyle(FilledButtonStyle(compact: true))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s) {
                    ForEach(row) { widget in
                        HStack(spacing: Space.s) {
                            Label(widget.title, systemImage: widget.symbol).font(Theme.title(12))
                            RoundButton(symbol: "minus", size: 19, label: "Remove " + widget.title) {
                                withAnimation(Motion.snappy) { settings.value.enabledWidgets.removeAll { $0 == widget } }
                            }
                        }
                        .padding(.horizontal, Space.m).frame(height: 38)
                        .background(target == widget ? Theme.chipHover : Theme.card, in: RoundedRectangle(cornerRadius: 10))
                        .draggable(token + widget.rawValue)
                        .dropDestination(for: String.self) { values, _ in
                            guard values.count == 1, let source = row.first(where: { token + $0.rawValue == values[0] }) else { return false }
                            withAnimation(Motion.snappy) {
                                settings.value.enabledWidgets = NookFeature.reordered(settings.value.enabledWidgets, moving: source, onto: widget)
                            }
                            return true
                        } isTargeted: { over in target = over ? widget : nil }
                        .contextMenu { NookWidgetMenu(widget: widget, model: model) }
                        .accessibilityAction(named: "Move left") { NookFeature.move(widget, by: -1) }
                        .accessibilityAction(named: "Move right") { NookFeature.move(widget, by: 1) }
                    }
                }
            }
            .frame(height: 38)
            Divider()
            if available.isEmpty {
                Text("All widgets are in your Nook").font(Theme.caption).foregroundStyle(Theme.secondaryText)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: Space.s) {
                        ForEach(available) { widget in
                            Button {
                                guard !settings.value.enabledWidgets.contains(widget) else { return }
                                withAnimation(Motion.snappy) { settings.value.enabledWidgets.append(widget) }
                            } label: {
                                VStack(spacing: Space.xs) {
                                    Image(systemName: widget.symbol).font(.system(size: 15, weight: .medium))
                                    Text(widget.title).font(Theme.caption).lineLimit(1).minimumScaleFactor(0.9)
                                }
                                .frame(width: 62, height: 48)
                                .background(Theme.chip, in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityLabel("Add " + widget.title)
                            .help("Add " + widget.title)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Right-click on a widget: arrange the Nook in place.
private struct NookWidgetMenu: View {
    let widget: NookWidget
    let model: NotchModel
    var body: some View {
        let s = NookFeature.settings
        let list = s.value.enabledWidgets
        let i = list.firstIndex(of: widget) ?? 0
        Button("Move Left") { NookFeature.move(widget, by: -1) }.disabled(i == 0)
        Button("Move Right") { NookFeature.move(widget, by: 1) }.disabled(i == list.count - 1)
        Divider()
        Button("Remove \(widget.title)") { withAnimation(Motion.snappy) { s.value.enabledWidgets.removeAll { $0 == widget } } }
        if !model.editingWidgets {
            Divider()
            Button("Edit Widgets…") { model.editingWidgets = true }
        }
    }
}

struct NookWidgetView: View {
    let widget: NookWidget
    var body: some View {
        switch widget {
        case .media: MediaWidget()
        case .calendar: CalendarWidget()
        case .weather: WeatherWidget()
        case .timer: TimerWidget()
        case .todoList: TodoWidget()
        case .activity: TodoActivityWidget()
        case .aiUsage: AIUsageWidget()
        case .pulse: PulseWidget()
        case .clipboard: ClipboardWidget()
        case .notes: NotesWidget()
        case .tray: TrayWidget()
        case .volume: VolumeWidget()
        case .shortcuts: ShortcutsWidget()
        case .mirror: MirrorWidget()
        case .quickApps: QuickAppsWidget()
        }
    }
}

struct NookPane: View {
    var body: some View {
        let s = NookFeature.settings
        SettingsPane(title: "Nook") {
            SettingsCard(title: "Widgets in your Nook (drag to reorder)") {
                List {
                    ForEach(s.value.enabledWidgets) { w in
                        HStack {
                            Image(systemName: w.symbol).frame(width: 20)
                            Text(w.title)
                            Spacer()
                            Button { s.value.enabledWidgets.removeAll { $0 == w } } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.red) }
                                .buttonStyle(.plain)
                        }
                    }
                    .onMove { s.value.enabledWidgets.move(fromOffsets: $0, toOffset: $1) }
                }
                .frame(height: CGFloat(max(s.value.enabledWidgets.count, 1)) * 30 + 12)
                .scrollDisabled(true)
            }
            SettingsCard(title: "Add widgets") {
                ForEach(NookWidget.allCases.filter { !s.value.enabledWidgets.contains($0) }) { w in
                    SettingsRow(title: w.title) {
                        Button { s.value.enabledWidgets.append(w) } label: { Image(systemName: "plus.circle.fill").foregroundStyle(.green) }
                            .buttonStyle(.plain)
                    }
                }
            }
            SettingsCard(title: "Quick Apps") { QuickAppsSettingsEditor() }
            SettingsCard(title: "Shortcuts widget") { ShortcutsWidgetSettings() }
        }
    }
}

// MARK: - Shortcuts widget (runs macOS Shortcuts by name)

struct ShortcutsSettings: Codable, Equatable { var names: [String] = [] }

@MainActor
enum ShortcutsFeature {
    static let settings = Setting("shortcutsWidgetSettings", default: ShortcutsSettings())

    static func allShortcuts() async -> [String] {
        await Task.detached { (try? Shell.run("/usr/bin/shortcuts", ["list"]))?.split(separator: "\n").map(String.init) ?? [] }.value
    }

    static func run(_ name: String) {
        Task.detached { _ = try? Shell.run("/usr/bin/shortcuts", ["run", name]) }
    }
}

struct ShortcutsWidget: View {
    var body: some View {
        let names = ShortcutsFeature.settings.value.names
        if names.isEmpty {
            WidgetCard { EmptyState(symbol: "square.stack.3d.up", title: "No shortcuts", subtitle: "Pick them in Settings → Nook") }
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(names.prefix(6), id: \.self) { name in
                    Button { ShortcutsFeature.run(name) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles").foregroundStyle(.yellow)
                            Text(name).lineLimit(1)
                        }
                        .font(Theme.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .padding(.horizontal, 12)
                        .background(Theme.card, in: Capsule())
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
    }
}

private struct ShortcutsWidgetSettings: View {
    @State private var all: [String] = []
    var body: some View {
        let s = ShortcutsFeature.settings
        Group {
            if all.isEmpty { Text("No shortcuts found in the Shortcuts app.").foregroundStyle(.secondary).padding(.vertical, 6) }
            ForEach(all, id: \.self) { name in
                SettingsRow(title: name) {
                    Toggle("", isOn: Binding(
                        get: { s.value.names.contains(name) },
                        set: { on in s.value.names.removeAll { $0 == name }; if on { s.value.names.append(name) } }
                    )).labelsHidden()
                }
            }
        }
        .task { all = await ShortcutsFeature.allShortcuts() }
    }
}

// MARK: - Quick Apps widget

struct QuickAppsSettings: Codable, Equatable {
    var paths: [String] = ["/System/Applications/Notes.app", "/System/Applications/Calendar.app",
                           "/System/Applications/Utilities/Terminal.app", "/System/Library/CoreServices/Finder.app"]
}

@MainActor
enum QuickAppsFeature { static let settings = Setting("quickAppsWidgetSettings", default: QuickAppsSettings()) }

struct QuickAppsWidget: View {
    var body: some View {
        let s = QuickAppsFeature.settings
        WidgetCard(padding: Space.m) {
            if s.value.paths.isEmpty {
                WidgetMessage(symbol: "app.badge", title: "Apps", message: "No apps yet") {
                    Button("Add Apps…") { AppDelegate.shared?.openSettings(.nook) }.buttonStyle(GhostButtonStyle(compact: true))
                }
                .padding(Space.xs)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 3), spacing: Space.s) {
                    ForEach(s.value.paths, id: \.self) { path in QuickAppButton(path: path) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

private struct QuickAppButton: View {
    let path: String
    @State private var hovering = false
    var body: some View {
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        Button { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init()) } label: {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().interpolation(.high)
                .frame(width: 34, height: 34)
                .padding(Space.xxs)
                .background(hovering ? Theme.chipHover : .clear, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(Motion.respecting(Motion.snappy)) { hovering = h } }
        .help("Open \(name)")
        .accessibilityLabel("Open \(name)")
        .contextMenu {
            Button("Remove \(name)") { QuickAppsFeature.settings.value.paths.removeAll { $0 == path } }
        }
    }
}

extension QuickAppsSettings {
    @MainActor static func pickApp() -> String? {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}

/// Settings list for Quick Apps (add with an open panel, remove with the minus button).
struct QuickAppsSettingsEditor: View {
    var body: some View {
        let s = QuickAppsFeature.settings
        ForEach(s.value.paths, id: \.self) { path in
            SettingsRow(title: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent) {
                Button { s.value.paths.removeAll { $0 == path } } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.red) }
                    .buttonStyle(.plain)
            }
        }
        HStack { Spacer(); Button("Add App…") { if let p = QuickAppsSettings.pickApp() { s.value.paths.append(p) } } }
            .padding(.vertical, 6)
    }
}

// MARK: - Mirror widget (camera preview, starts on tap: MirrorWidgetSettings.startInstantly = false)

struct MirrorWidget: View {
    @State private var running = false
    var body: some View {
        ZStack {
            if running {
                CameraPreview().clipShape(RoundedRectangle(cornerRadius: Theme.widgetRadius, style: .continuous))
            } else {
                WidgetCard {
                    VStack(spacing: 6) {
                        Image(systemName: "person.crop.square").font(.system(size: 24, weight: .semibold))
                        Text("Mirror").font(Theme.caption.weight(.semibold))
                    }
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { running.toggle() }
    }
}

private struct CameraPreview: NSViewRepresentable {
    final class Coordinator { let session = AVCaptureSession() }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let session = context.coordinator.session
        if let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
        }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))   // mirrored
        view.layer = layer
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        let session = coordinator.session
        DispatchQueue.global().async { session.stopRunning() }
    }
}

// MARK: - Shell helper shared by features

enum Shell {
    /// Runs a tool synchronously and returns stdout. Call off the main thread.
    @discardableResult
    static func run(_ path: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        // An unread stderr pipe fills at 64 KB and blocks the tool forever.
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// Runs AppleScript source and returns the string result, or nil on error.
    static func appleScript(_ source: String) -> String? { appleScriptResult(source).value }

    /// The script's text, or the AppleScript error number (-1743: the user has not allowed Automation).
    static func appleScriptResult(_ source: String) -> (value: String?, error: Int?) {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { return (nil, error[NSAppleScript.errorNumber] as? Int ?? -1) }
        return (result?.stringValue, nil)
    }

    static let notPermitted = -1743
}

/// Bounds for image bytes from other apps, web pages and servers (pasteboard, artwork). A small compressed
/// file can declare huge dimensions, so check the header before any decode and never decode at full size.
enum UntrustedImage {
    static let maxBytes = 20 << 20
    static let maxPixels = 50_000_000      // a 6K-display screenshot is about 20 MP

    /// Whether `data` is an image ImageIO can read whose header is within the byte and pixel limits.
    static func isAcceptable(_ data: Data) -> Bool {
        guard data.count <= maxBytes, let src = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { return false }
        return Double(w) * Double(h) <= Double(maxPixels)
    }

    /// A decoded thumbnail no larger than `maxSide` pixels, or nil if `data` is not acceptable.
    static func thumbnail(_ data: Data, maxSide: Int = 512) -> NSImage? {
        guard isAcceptable(data), let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}
