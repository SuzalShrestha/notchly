import ServiceManagement
import SwiftUI

/// Settings sections.
enum SettingsSection: String, CaseIterable, Identifiable {
    case general, nook, music, calendar, tray, clipboard, prompter, agents, liveActivities, shortcuts, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .nook: "Nook"
        case .music: "Music"
        case .calendar: "Calendar & Timers"
        case .tray: "Tray"
        case .clipboard: "Clipboard"
        case .prompter: "Prompter"
        case .agents: "Agents & AI Usage"
        case .liveActivities: "Live Activities"
        case .shortcuts: "Keyboard Shortcuts"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .nook: "square.grid.2x2.fill"
        case .music: "music.note"
        case .calendar: "calendar"
        case .tray: "tray.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .prompter: "text.alignleft"
        case .agents: "sparkles"
        case .liveActivities: "capsule.fill"
        case .shortcuts: "command"
        case .about: "info.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .nook: .indigo
        case .music: .pink
        case .calendar: .red
        case .tray: .blue
        case .clipboard: .teal
        case .prompter: .orange
        case .agents: .purple
        case .liveActivities: .green
        case .shortcuts: .gray
        case .about: .blue
        }
    }
}

/// The Settings pane on show; other parts of the app (a widget's menu, the agents tab) can open a given pane.
@MainActor @Observable
final class SettingsRouter {
    static let shared = SettingsRouter()
    var section: SettingsSection = .general
}

struct SettingsRootView: View {
    var body: some View {
        @Bindable var router = SettingsRouter.shared
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $router.section) { s in
                Label {
                    Text(s.title)
                } icon: {
                    Image(systemName: s.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(s.color.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .tag(s)
            }
            .navigationSplitViewColumnWidth(210)
        } detail: {
            pane.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 760, minHeight: 520)
    }

    @ViewBuilder private var pane: some View {
        switch SettingsRouter.shared.section {
        case .general: GeneralPane()
        case .nook: NookPane()
        case .music: MusicPane()
        case .calendar: CalendarPane()
        case .tray: TrayPane()
        case .clipboard: ClipboardPane()
        case .prompter: PrompterPane()
        case .agents: AgentsPane()
        case .liveActivities: LiveActivitiesPane()
        case .shortcuts: ShortcutsPane()
        case .about: AboutPane()
        }
    }
}

private struct GeneralPane: View {
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    @AppStorage("dismissedWelcomeCard", store: AppPaths.defaults) private var dismissedWelcome = false

    var body: some View {
        let s = Settings.general
        SettingsPane(title: "General") {
            if !dismissedWelcome {
                SettingsCard {
                    HStack(alignment: .center, spacing: 14) {
                        PetView(mood: .idle, size: 54)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Welcome to Notchly").font(.headline)
                            Text("Point at the notch to open it, or press ⌃⌘1 to ⌃⌘7 to jump to a tab. The two-minute tour sets up your Nook and connects Claude Code.")
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 6) {
                            Button("Take the Tour") { AppDelegate.shared?.showOnboarding() }.buttonStyle(.borderedProminent)
                            Button("Dismiss") { withAnimation { dismissedWelcome = true } }.buttonStyle(.link)
                        }
                    }
                    .padding(.vertical, 10)
                }
            }
            SettingsCard(title: "Behavior") {
                SettingsRow(title: "Launch at login", subtitle: AppPaths.layout.mayUseLoginItem ? loginSubtitle : "Only the copy in Applications can launch at login.") {
                    HStack {
                        if loginStatus == .requiresApproval {
                            Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                        }
                        Toggle("", isOn: Binding(get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                                                 set: { setLaunchAtLogin($0) }))
                            .labelsHidden().toggleStyle(.switch)
                            .disabled(!AppPaths.layout.mayUseLoginItem)
                    }
                }
                Divider()
                SettingsRow(title: "Open notch on hover", subtitle: "Off: click the notch to open it.") {
                    Toggle("", isOn: s.binding(\.alwaysOpenNotchOnHover)).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingsRow(title: "Keep open while typing") {
                    Toggle("", isOn: s.binding(\.preventUnhoverCloseWhenTyping)).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingsRow(title: "Haptic feedback") {
                    Toggle("", isOn: Binding(get: { !s.value.disableHaptics }, set: { s.value.disableHaptics = !$0 })).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingsRow(title: "Opening speed") {
                    Picker("", selection: s.binding(\.notchOpenSpeed)) {
                        ForEach(NotchOpenSpeed.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }.labelsHidden().fixedSize()
                }
            }
            SettingsCard(title: "Appearance") {
                SettingsRow(title: "Look of the open notch",
                            subtitle: NotchLook.glassAvailable ? "The closed notch stays black to match the camera." : "Glass needs macOS 26 or later.") {
                    Picker("", selection: s.binding(\.openLook)) {
                        ForEach(NotchLook.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    .disabled(!NotchLook.glassAvailable)
                    .accessibilityLabel("Look of the open notch")
                }
                Divider()
                SettingsRow(title: "Navigation style") {
                    Picker("", selection: s.binding(\.navigationDockStyle)) {
                        ForEach(NavigationDockStyle.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                Divider()
                SettingsRow(title: "Content padding") {
                    Slider(value: s.binding(\.contentPadding), in: 6...20, step: 1).frame(width: 180)
                }
                Divider()
                SettingsRow(title: "Notch width fine-tune", subtitle: "Match the camera housing exactly.") {
                    Slider(value: s.binding(\.notchWidthFineTune), in: -20...20, step: 1).frame(width: 180)
                }
                Divider()
                SettingsRow(title: "Notch height fine-tune") {
                    Slider(value: s.binding(\.notchHeightFineTune), in: -6...6, step: 1).frame(width: 180)
                }
                Divider()
                SettingsRow(title: "Show notch in screenshots",
                            subtitle: "Also shows it in screen recordings and screen sharing, clipboard history included.") {
                    Toggle("", isOn: s.binding(\.showNotchInScreenshots)).labelsHidden().toggleStyle(.switch)
                }
            }
            SettingsCard(title: "Tabs") {
                ForEach(NotchMode.allCases) { mode in
                    SettingsRow(title: mode.title) {
                        Toggle("", isOn: Binding(
                            get: { !s.value.hiddenModes.contains(mode) },
                            set: { on in s.value.hiddenModes.removeAll { $0 == mode }; if !on { s.value.hiddenModes.append(mode) } }
                        )).labelsHidden().toggleStyle(.switch).disabled(mode == .nook)
                    }
                    if mode != NotchMode.allCases.last { Divider() }
                }
            }
            SettingsCard(title: "Displays") {
                SettingsRow(title: "Show on") {
                    Picker("", selection: s.binding(\.displaySelection)) {
                        Text("All displays").tag(DisplaySelection.all)
                        Text("Notched displays").tag(DisplaySelection.notchedOnly)
                        Text("Main display").tag(DisplaySelection.mainOnly)
                    }.labelsHidden().fixedSize()
                }
                Divider()
                SettingsRow(title: "Use on displays without a notch", subtitle: "Shows a small handle at the top.") {
                    Toggle("", isOn: s.binding(\.enableOnNonNotchScreens)).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingsRow(title: "Hide in full screen", subtitle: "Keeps the notch out of full-screen apps and videos. Shortcuts still open it.") {
                    Toggle("", isOn: s.binding(\.hideInFullScreen)).labelsHidden().toggleStyle(.switch)
                        .onChange(of: s.value.hideInFullScreen) { NotchManager.shared.refreshFullScreen() }
                }
            }
        }
        // Display options are read when the notch windows are built: rebuild them on change.
        .onChange(of: Self.displayKey(s.value)) { NotchManager.shared.rebuild() }
        .onAppear { loginStatus = SMAppService.mainApp.status }
    }

    private var loginSubtitle: String? {
        if let loginError { return loginError }
        return loginStatus == .requiresApproval ? "Waiting for approval in System Settings › General › Login Items." : nil
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            try LoginItem.set(on)
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        loginStatus = SMAppService.mainApp.status
    }

    private static func displayKey(_ g: GeneralSettings) -> String {
        "\(g.displaySelection.rawValue)|\(g.enableOnNonNotchScreens)|\(g.notchWidthFineTune)|\(g.notchHeightFineTune)|\(g.showNotchInScreenshots)"
    }
}

private struct LiveActivitiesPane: View {
    var body: some View {
        let s = LiveActivityCenter.settings
        SettingsPane(title: "Live Activities") {
            SettingsCard {
                SettingsRow(title: "Show live activities", subtitle: "Small status around the closed notch.") {
                    Toggle("", isOn: s.binding(\.enabled)).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingsRow(title: "Show volume in notch") {
                    Toggle("", isOn: s.binding(\.showHUDReplacement)).labelsHidden().toggleStyle(.switch)
                }
            }
            OptionalAccessCard()
            SettingsCard(title: "Activities") {
                ForEach(LiveActivity.Kind.allCases.filter { ![.hud, .bluetooth, .fileDownloading].contains($0) }, id: \.self) { kind in
                    SettingsRow(title: kind.title) {
                        Toggle("", isOn: Binding(
                            get: { !s.value.disabledKinds.contains(kind) },
                            set: { on in s.value.disabledKinds.removeAll { $0 == kind }; if !on { s.value.disabledKinds.append(kind) } }
                        )).labelsHidden().toggleStyle(.switch)
                    }
                    Divider()
                }
            }
        }
    }
}

private struct ShortcutsPane: View {
    var body: some View {
        SettingsPane(title: "Keyboard Shortcuts") {
            SettingsCard {
                SettingsRow(title: "Navigation shortcuts", subtitle: "Open a tab from anywhere.") {
                    Toggle("", isOn: Settings.general.binding(\.navigationShortcutsEnabled)).labelsHidden().toggleStyle(.switch)
                        .onChange(of: Settings.general.value.navigationShortcutsEnabled) { AppDelegate.shared?.updateHotKeys() }
                }
                ForEach(NotchMode.allCases) { mode in
                    Divider()
                    SettingsRow(title: mode.title) {
                        Text("⌃⌘\(mode.shortcutDigit)").font(.system(.body, design: .monospaced))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                Divider()
                SettingsRow(title: "Close the notch") { Text("esc").font(.system(.body, design: .monospaced)) }
            }
        }
    }
}

private struct AboutPane: View {
    var body: some View {
        SettingsPane(title: "About") {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: "rectangle.topthird.inset.filled")
                    .font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(LinearGradient(colors: [Color(hex: 0x6F27C4), Color(hex: 0x12061F)], startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Notchly").font(.system(size: 28, weight: .bold))
                    Text("Version \(AppInfo.version)").foregroundStyle(.secondary).textSelection(.enabled)
                    Text("Free and open source under the MIT license. An independent project, not affiliated with NotchNook or lo.cafe.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                }
            }
            SettingsCard(title: "Project") {
                SettingsRow(title: "Install updates automatically", subtitle: "Checks GitHub at launch and every 6 hours, verifies the download, and asks before it restarts.") {
                    Toggle("", isOn: Updates.automatic.binding(\.self)).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingsRow(title: "Updates", subtitle: "Version \(AppInfo.version)") {
                    Button("Check for Updates…") { Updates.check() }
                }
                Divider()
                SettingsRow(title: "Website") { Link("suzalshrestha.github.io/notchly", destination: AppInfo.website) }
                Divider()
                SettingsRow(title: "Source code") { Link("github.com/\(AppInfo.repository)", destination: AppInfo.sourceCode) }
                Divider()
                SettingsRow(title: "Found a bug or have an idea?") { Link("Open an issue", destination: AppInfo.newIssue) }
                Divider()
                SettingsRow(title: "Welcome tour", subtitle: "Walk through the basics again.") {
                    Button("Show Tour…") { AppDelegate.shared?.showOnboarding() }
                }
            }
            SettingsCard(title: "Your data") {
                SettingsRow(title: "Data folder", subtitle: DataFile.folder.path) {
                    Button("Show in Finder") { NSWorkspace.shared.open(DataFile.folder) }
                }
                Divider()
                Text("Clipboard history, tray, notes, to-dos, timers and scripts are stored here. Settings live in the app's preferences. Nothing is uploaded.")
                    .font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
            }
        }
    }
}

enum NotchUtility { case messages, mixer }

/// Only marked builds can start services. A switch records intent even when access is denied.
private struct OptionalAccessCard: View {
    var body: some View {
        SettingsCard(title: "Optional access") {
            if !AppPaths.layout.isRelease { Text("Available in release builds only.").font(.caption) }
            option("AirPods and Bluetooth", BluetoothMonitor.shared.issue ?? "Bluetooth access shows new connections and reported battery levels.", \.bluetooth, BluetoothMonitor.shared.update)
            option("Downloads", Downloads.shared.issue ?? "Files & Folders access reads names and sizes in ~/Downloads to estimate progress.", \.downloads, Downloads.shared.update)
            option("App volume", Mixer.shared.issue ?? "Audio Capture is requested on the first adjustment. Use the sliders button in the notch. Requires macOS 14.2 and an output-only device.", \.mixer, Mixer.shared.update)
            option("Messages", MessagesStore.shared.issue ?? "Full Disk Access reads recent chats. Sending replies needs Messages Automation. Open the speech bubble in the notch.", \.messages, MessagesStore.shared.update)
            option("Replace volume HUD", VolumeKeys.shared.issue ?? "Accessibility lets Notchly handle volume keys. Brightness and unsupported outputs keep system controls.", \.volume, VolumeKeys.shared.update)
            if [BluetoothMonitor.shared.issue, Downloads.shared.issue, Mixer.shared.issue,
                MessagesStore.shared.issue, VolumeKeys.shared.issue].contains(where: { $0 != nil }) {
                HStack {
                    Link("Open Privacy & Security", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!)
                    Text("After allowing access, turn the switch off and on.").font(.caption)
                }
            }
        }
    }

    private func option(_ name: String, _ detail: String, _ key: WritableKeyPath<OptionalAccess, Bool>, _ action: @escaping (Bool) -> Void) -> some View {
        SettingsRow(title: name, subtitle: detail) {
            Toggle(name, isOn: Binding(get: { OptionalAccess.preferences.value[keyPath: key] }, set: { on in
                guard AppPaths.layout.isRelease else { return }
                OptionalAccess.preferences.value[keyPath: key] = on
                action(on)
            })).labelsHidden().toggleStyle(.switch)
                .accessibilityLabel(name).disabled(!AppPaths.layout.isRelease)
        }
    }
}
