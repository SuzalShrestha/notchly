import Security
import SwiftUI

protocol UsageVault: Actor {
    func read(_ provider: Organization) throws -> String
    func save(_ key: String, for provider: Organization) throws
    func remove(_ provider: Organization) throws
}

private actor UsageKeychain: UsageVault {
    private func query(_ provider: Organization) throws -> [String: Any] {
        guard !AppPaths.isTestRun else { throw ReportError.vault }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: AppPaths.layout.keychainService,
                kSecAttrAccount as String: provider.rawValue,
                kSecAttrSynchronizable as String: false]
    }
    func read(_ provider: Organization) throws -> String {
        var request = try query(provider)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let key = String(data: data, encoding: .utf8) else { throw ReportError.vault }
        return key
    }
    func save(_ key: String, for provider: Organization) throws {
        let request = try query(provider)
        let attributes = [kSecValueData as String: Data(key.utf8), kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly] as [String: Any]
        let status = SecItemAdd(request.merging(attributes) { _, new in new } as CFDictionary, nil)
        if status == errSecDuplicateItem {
            guard SecItemUpdate(request as CFDictionary, attributes as CFDictionary) == errSecSuccess else { throw ReportError.vault }
        } else if status != errSecSuccess { throw ReportError.vault }
    }
    func remove(_ provider: Organization) throws {
        let status = SecItemDelete(try query(provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ReportError.vault }
    }
}

struct UsageConnection: Codable, Equatable {
    var provider: Organization?
    var removing = false
}

@MainActor @Observable
final class OrganizationUsage {
    static let shared = OrganizationUsage(vault: UsageKeychain(), api: OrganizationAPI(),
        settings: Setting("usageConnection", default: UsageConnection()))
    private let vault: any UsageVault
    private let api: OrganizationAPI
    private let settings: Setting<UsageConnection>
    private(set) var report: OrganizationReport?
    private(set) var issue: ReportError?
    private(set) var busy = false
    var provider: Organization? { settings.value.provider }
    var removing: Bool { settings.value.removing }

    init(vault: any UsageVault, api: OrganizationAPI, settings: Setting<UsageConnection>) {
        self.vault = vault
        self.api = api
        self.settings = settings
    }

    func refresh() async {
        guard let provider, !busy, !removing else { return }
        await load(provider, newKey: nil)
    }
    func connect(_ choice: Organization, key: String) async {
        guard provider == nil, !busy else { return }
        await load(choice, newKey: key.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    private func load(_ choice: Organization, newKey: String?) async {
        busy = true
        defer { busy = false }
        do {
            let key: String
            if let newKey { key = newKey } else { key = try await vault.read(choice) }
            let result = try await api.report(choice, key: key)
            if newKey != nil {
                try await vault.save(key, for: choice)
                settings.value = UsageConnection(provider: choice)
            }
            report = result
            issue = nil
        } catch {
            report = nil
            issue = error as? ReportError ?? .vault
        }
    }
    func disconnect() async {
        guard let provider, !busy else { return }
        busy = true
        defer { busy = false }
        report = nil
        settings.value.removing = true
        do {
            try await vault.remove(provider)
            settings.value = UsageConnection()
            issue = nil
        } catch { issue = .vault }
    }
}

struct OrganizationCard: View {
    @State private var choice = Organization.openAI
    @State private var key = ""
    var body: some View {
        let usage = OrganizationUsage.shared
        SettingsCard(title: "AI Usage · Organization API") {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Local counts work offline. An Admin key shows daily OpenAI completion or Anthropic message tokens and organization-wide USD costs (UTC). These APIs omit Claude Pro/Max and ChatGPT Plus rolling limits.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                if let provider = usage.provider {
                    Text(provider.rawValue + " · " + (usage.report.map { $0.utcDay + " UTC" } ?? "No current report")).font(.headline)
                    if let report = usage.report {
                        Text("\(provider.tokenScope) tokens · \(report.tokens)    Organization cost · \(report.cost)").font(.callout)
                    }
                    if let rate = usage.report?.rate { Text(rate).font(.callout) }
                    HStack {
                        Button("Refresh") { Task { await usage.refresh() } }.disabled(usage.removing)
                        Button("Disconnect and remove key") { Task { await usage.disconnect() } }
                    }
                    if usage.removing { Text("Sync stopped. Retry removal to delete the Keychain item.").font(.caption) }
                } else {
                    Picker("Provider", selection: $choice) {
                        ForEach(Organization.allCases, id: \.self) { Text($0.rawValue) }
                    }.pickerStyle(.segmented).onChange(of: choice) { key = "" }
                    HStack {
                        SecureField("Admin API key", text: $key).accessibilityLabel(choice.rawValue + " Admin API key")
                        Button("Connect") {
                            let secret = key, provider = choice
                            key = ""
                            Task { await usage.connect(provider, key: secret) }
                        }.disabled(key.isEmpty)
                    }
                    Text("Connect sends your key to \(choice.host) and saves it in this Mac’s Keychain. The AI Usage widget refreshes every 10 minutes.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if usage.busy { Text("Working…").font(.caption) }
                else if let issue = usage.issue { Text(issue.rawValue).font(.callout).foregroundStyle(.red) }
            }.padding(.vertical, Space.s).disabled(usage.busy).onDisappear { key = "" }
        }
        .task {
            guard !AppPaths.isTestRun, usage.provider != nil else { return }
            if usage.report?.expired != false, usage.issue == nil { await usage.refresh() }
        }
    }
}

struct OrganizationSummary: View {
    let provider: Organization
    let report: OrganizationReport?
    let local: AIProviderStatus?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(provider.rawValue + (report.map { " · " + $0.utcDay.suffix(5) + " UTC" } ?? "")).font(Theme.caption).foregroundStyle(Theme.secondaryText)
            if let report {
                Text("\(AIUsageStore.compact(report.tokens)) \(provider.tokenScope.lowercased()) tokens").font(Theme.title(13)).foregroundStyle(Theme.green)
                Text("Org cost · \(report.cost)").font(Theme.caption)
            } else { Text("Check Settings").font(Theme.caption) }
            if let rate = report?.rate { Text(rate).font(Theme.caption).foregroundStyle(Theme.secondaryText) }
            Divider()
            Text(local.map { "\($0.provider.title) · \(AIUsageStore.compact($0.tokenCost.todayTokens)) today" } ?? "No local usage")
                .font(Theme.caption)
            if let local { Text("\(AIUsageStore.compact(local.tokenCost.last30DaysTokens)) last 30 days").font(Theme.caption).foregroundStyle(Theme.secondaryText) }
        }.lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine)
    }
}
