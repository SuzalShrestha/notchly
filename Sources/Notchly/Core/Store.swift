import SwiftUI

/// The paths of this process, from PathLayout.resolve (Paths.swift). Read once at launch.
enum AppPaths {
    static let layout = PathLayout.resolve(
        bundleID: Bundle.main.bundleIdentifier, bundlePath: Bundle.main.bundleURL.path,
        releaseMarker: Bundle.main.object(forInfoDictionaryKey: PathLayout.markerKey) as? String, environment: ProcessInfo.processInfo.environment, arguments: CommandLine.arguments,
        userHome: FileManager.default.homeDirectoryForCurrentUser, temp: FileManager.default.temporaryDirectory, pid: getpid())

    static let releaseBundleID = PathLayout.releaseBundleID
    static var isTestRun: Bool { PathLayout.isTestRun(CommandLine.arguments) }
    /// nil only in a release build (marked at build time, bundle ID com.sujal.notchly).
    static var sandbox: URL? { layout.sandbox }
    /// The user's home, or the sandbox that stands in for it (agent hook files, AI usage logs).
    static var home: URL { layout.home }

    /// Preferences: the app's own domain (release copy only), or a plist inside the sandbox. A path suite reads its
    /// own file and the global domain, not the app's domain (docs/ship/isolation-probe.txt).
    nonisolated(unsafe) static let defaults: UserDefaults = layout.preferencesSuite.flatMap { UserDefaults(suiteName: $0) } ?? {
        // A sandboxed copy must never fall back to the real domain.
        precondition(layout.isRelease, "no preferences suite for a sandboxed copy")
        return .standard
    }()

    /// Deletes the temporary folder of a test run (not a NOTCHLY_HOME folder, which the caller owns).
    static func cleanUpTestRun() {
        guard isTestRun, ProcessInfo.processInfo.environment["NOTCHLY_HOME"] == nil, let sandbox else { return }
        try? FileManager.default.removeItem(at: sandbox)
    }
}

/// One JSON-encoded preferences key per settings struct. A decode failure falls back to the default.
@MainActor @Observable
final class Setting<Value: Codable & Equatable> {
    var value: Value { didSet { if value != oldValue { save() } } }
    private let key: String

    init(_ key: String, default value: Value) {
        self.key = key
        let data = AppPaths.defaults.data(forKey: key)
        if let data, let decoded = Self.decode(data, default: value) {
            self.value = decoded
        } else {
            if let data { AppPaths.defaults.set(data, forKey: key + ".undecodable") }
            self.value = value
        }
    }

    /// Decodes saved JSON. A struct saved by an older version lacks the keys added since then, which the
    /// synthesized decoder rejects: in that case the missing keys come from `fallback`, so an update keeps settings.
    static func decode(_ data: Data, default fallback: Value) -> Value? {
        if let v = try? JSONDecoder().decode(Value.self, from: data) { return v }
        guard let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let base = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(fallback))) as? [String: Any],
              let merged = try? JSONSerialization.data(withJSONObject: base.merging(saved) { _, new in new }) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: merged)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(value) { AppPaths.defaults.set(data, forKey: key) }
    }

    func binding<T>(_ keyPath: WritableKeyPath<Value, T>) -> Binding<T> {
        Binding(get: { self.value[keyPath: keyPath] }, set: { self.value[keyPath: keyPath] = $0 })
    }
}

/// Small JSON file store in Application Support for feature data (tray, clipboard, todos, …).
enum DataFile {
    static let folder: URL = {
        let url = AppPaths.layout.dataFolder
        let fm = FileManager.default
        try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        // Owner only: clipboard history, notes and the agent socket live here (also tightens older installs).
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }()

    /// Keeps `url` out of Time Machine. Set it again after an atomic write, which replaces the file.
    static func excludeFromBackup(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    static func load<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        let url = folder.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(T.self, from: data) { return value }
        // Keep the unreadable file so a later save cannot destroy it, with the same mode and backup rule as saves.
        // ponytail: copies are never pruned; add an age-based cleanup if decode failures ever become common.
        let copy = url.appendingPathExtension("undecodable-\(Int(Date().timeIntervalSince1970))")
        guard (try? data.write(to: copy)) != nil else { return nil }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
        excludeFromBackup(copy)
        return nil
    }

    static func save<T: Encodable>(_ value: T, to name: String, excludeFromBackup exclude: Bool = false) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        let url = folder.appendingPathComponent(name)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        if exclude { excludeFromBackup(url) }
    }
}

// MARK: - General settings

enum NotchOpenSpeed: String, Codable, CaseIterable {
    case standard, slower, slowest
    var multiplier: Double { switch self { case .standard: 1; case .slower: 0.75; case .slowest: 0.55 } }
}

enum NavigationDockStyle: String, Codable, CaseIterable { case compact, icons, dots }
enum DisplaySelection: String, Codable, CaseIterable { case all, notchedOnly, mainOnly }

struct GeneralSettings: Codable, Equatable {
    var alwaysOpenNotchOnHover = true
    var disableHaptics = false
    var enableOnNonNotchScreens = true
    var displaySelection: DisplaySelection = .all
    var notchOpenSpeed: NotchOpenSpeed = .standard
    var navigationDockStyle: NavigationDockStyle = .compact
    var contentPadding: Double = 14          // Theme.contentPadding
    var notchWidthFineTune: Double = 0
    var notchHeightFineTune: Double = 0
    var handleWidth: Double = 200            // a little wider than a camera housing, easy to find
    var handleHeight: Double = 6             // Space.s: visible, but thin enough to stay out of the way
    var preventUnhoverCloseWhenTyping = true
    var hoverOpenDelay: Double = 0.05
    var navigationShortcutsEnabled = true
    /// Off by default: an open notch can show clipboard history, events and agent prompts during a screen share.
    var showNotchInScreenshots = false
    var hiddenModes: [NotchMode] = []
    /// While a full-screen app owns a display, its closed notch shows nothing and hover does not open it.
    var hideInFullScreen = true
    /// Look of the open notch. The closed notch is always black, to blend with the camera housing.
    var openLook: NotchLook = .black
}

enum NotchLook: String, Codable, CaseIterable {
    case black, glass
    var title: String { self == .black ? "Black" : "Glass" }
    /// Glass needs macOS 26 (SwiftUI glassEffect, Swift 6.2 / macOS 26 SDK).
    static var glassAvailable: Bool {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { return true }
        #endif
        return false
    }
}

@MainActor
enum Settings {
    static let general = Setting("generalSettings", default: GeneralSettings())
}

// MARK: - Live activities (closed-notch "wings")

/// A closed-notch activity: content on each side of the camera housing.
struct LiveActivity: Identifiable {
    enum Kind: String, CaseIterable, Codable {
        case hud, media, timerRunning, timerExpired, agentWorking, agentAlert, batteryVisualizer, fileDownloading, tray, calendar, bluetooth
        var title: String {
            switch self {
            case .hud: "Volume HUD"
            case .media: "Now playing"
            case .timerRunning: "Running timer"
            case .timerExpired: "Timer finished"
            case .agentWorking: "Agent working"
            case .agentAlert: "Agent needs you"
            case .batteryVisualizer: "Battery"
            case .fileDownloading: "Downloads"
            case .tray: "Tray files"
            case .calendar: "Upcoming event"
            case .bluetooth: "AirPods and Bluetooth"
            }
        }
    }

    let kind: Kind
    var priority: Int
    var leadingWidth: CGFloat = 30
    var trailingWidth: CGFloat = 30
    var leading: AnyView
    var trailing: AnyView
    var id: Kind { kind }
}

struct LiveActivitiesSettings: Codable, Equatable {
    var enabled = true
    var disabledKinds: [LiveActivity.Kind] = []
    var showHUDReplacement = true
}

@MainActor @Observable
final class LiveActivityCenter {
    static let shared = LiveActivityCenter()
    static let settings = Setting("liveActivitiesSettings", default: LiveActivitiesSettings())

    private(set) var activities: [LiveActivity.Kind: LiveActivity] = [:]
    private var expiry: [LiveActivity.Kind: Task<Void, Never>] = [:]

    /// The activity shown in the closed notch: highest priority among enabled ones.
    var current: LiveActivity? {
        let s = Self.settings.value
        guard s.enabled else { return nil }
        return activities.values
            .filter { activity in
                // These two kinds have their own session switches. Ignore legacy visibility flags.
                if activity.kind == .fileDownloading || activity.kind == .bluetooth { return true }
                return !s.disabledKinds.contains(activity.kind) && (activity.kind != .hud || s.showHUDReplacement)
            }
            .max { $0.priority < $1.priority }
    }

    /// Show or replace an activity; with `duration` it removes itself afterwards.
    func show(_ activity: LiveActivity, duration: TimeInterval? = nil) {
        withAnimation(Motion.respecting(Motion.snappy)) { activities[activity.kind] = activity }
        expiry[activity.kind]?.cancel()
        guard let duration else { return }
        expiry[activity.kind] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.remove(activity.kind)
        }
    }

    func remove(_ kind: LiveActivity.Kind) {
        expiry[kind]?.cancel()
        withAnimation(Motion.respecting(Motion.snappy)) { _ = activities.removeValue(forKey: kind) }
    }
}
