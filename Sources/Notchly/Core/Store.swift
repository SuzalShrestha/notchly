import SwiftUI

/// Where Notchly keeps its state. A test or dev run gets its own folder, so it never touches the installed app's
/// data, preferences or agent hook files: `NOTCHLY_HOME=<dir>` for a launched dev build, and a temporary folder for
/// `--selftest`, `--snapshot` and `--pet-reel`. (A HOME override is not enough: Foundation ignores it.)
enum AppPaths {
    static let isTestRun = ["--selftest", "--snapshot", "--pet-reel"].contains { CommandLine.arguments.contains($0) }

    /// The only bundle ID that may use the real data, preferences, agent hook files and updater.
    static let releaseBundleID = "com.sujal.notchly"

    /// nil in a normal run of the release app.
    static let sandbox: URL? = {
        if let dir = ProcessInfo.processInfo.environment["NOTCHLY_HOME"], !dir.isEmpty {
            return URL(fileURLWithPath: dir, isDirectory: true)
        }
        if isTestRun {
            return FileManager.default.temporaryDirectory.appendingPathComponent("notchly-test-\(getpid())", isDirectory: true)
        }
        return sandbox(forBundleID: Bundle.main.bundleIdentifier)
    }()

    /// Any other copy (a dev bundle ID, or the bare debug binary with none) gets its own home even when it is
    /// started without NOTCHLY_HOME, for example with `open`, which does not pass the environment.
    static func sandbox(forBundleID id: String?) -> URL? {
        guard id != releaseBundleID else { return nil }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("\(id ?? "notchly-debug")-home", isDirectory: true)
    }

    /// The user's home, or the sandbox that stands in for it (agent hook files, AI usage logs).
    static var home: URL { sandbox ?? FileManager.default.homeDirectoryForCurrentUser }

    /// Preferences: the app's own domain, or a plist inside the sandbox.
    nonisolated(unsafe) static let defaults: UserDefaults = {
        guard let sandbox else { return .standard }
        return UserDefaults(suiteName: sandbox.appendingPathComponent("Preferences/notchly").path) ?? .standard
    }()

    /// Deletes the temporary folder of a test run (not a NOTCHLY_HOME folder, which the caller owns).
    static func cleanUpTestRun() {
        guard isTestRun, ProcessInfo.processInfo.environment["NOTCHLY_HOME"] == nil, let sandbox else { return }
        try? FileManager.default.removeItem(at: sandbox)
    }
}

/// One JSON-encoded UserDefaults key per settings struct — same pattern as NotchNook
/// (`generalSettings`, `clipboardSettings`, …). A decode failure falls back to the default.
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
        // Short inside a sandbox: the agent socket path must stay under the 104-byte Unix socket limit.
        let url = AppPaths.sandbox?.appendingPathComponent("Data", isDirectory: true)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Notchly", isDirectory: true)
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

// MARK: - General settings (subset of NotchNook GeneralSettings, same key names)

enum NotchOpenSpeed: String, Codable, CaseIterable {
    case standard, slower, slowest
    var multiplier: Double { switch self { case .standard: 1; case .slower: 0.8; case .slowest: 0.65 } }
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
    var contentPadding: Double = 12
    var notchWidthFineTune: Double = 0
    var notchHeightFineTune: Double = 0
    var handleWidth: Double = 184            // handleSize = [184, 8]
    var handleHeight: Double = 8
    var preventUnhoverCloseWhenTyping = true
    var hoverOpenDelay: Double = 0.05
    var navigationShortcutsEnabled = true
    /// Off by default: an open notch can show clipboard history, events and agent prompts during a screen share.
    var showNotchInScreenshots = false
    var hiddenModes: [NotchMode] = []
    /// While a full-screen app owns a display, its closed notch shows nothing and hover does not open it.
    var hideInFullScreen = true
}

@MainActor
enum Settings {
    static let general = Setting("generalSettings", default: GeneralSettings())
}

// MARK: - Live activities (closed-notch "wings")

/// A closed-notch activity: content on each side of the camera housing.
struct LiveActivity: Identifiable {
    enum Kind: String, CaseIterable, Codable {
        // Same case names as NotchNook's LiveActivity enum (subset).
        case hud, media, timerRunning, timerExpired, agentWorking, agentAlert, batteryVisualizer, fileDownloading, tray, calendar
        var title: String {
            switch self {
            case .hud: "Volume & brightness HUD"
            case .media: "Now playing"
            case .timerRunning: "Running timer"
            case .timerExpired: "Timer finished"
            case .agentWorking: "Agent working"
            case .agentAlert: "Agent needs you"
            case .batteryVisualizer: "Battery"
            case .fileDownloading: "Downloads"
            case .tray: "Tray files"
            case .calendar: "Upcoming event"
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
            .filter { !s.disabledKinds.contains($0.kind) && ($0.kind != .hud || s.showHUDReplacement) }
            .max { $0.priority < $1.priority }
    }

    /// Show or replace an activity; with `duration` it removes itself afterwards.
    func show(_ activity: LiveActivity, duration: TimeInterval? = nil) {
        withAnimation(Motion.snappy) { activities[activity.kind] = activity }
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
        withAnimation(Motion.snappy) { _ = activities.removeValue(forKey: kind) }
    }
}
