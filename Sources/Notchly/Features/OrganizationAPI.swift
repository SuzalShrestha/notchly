import Foundation

enum Organization: String, Codable, CaseIterable {
    case openAI = "OpenAI", anthropic = "Anthropic"
    var tokenScope: String { self == .openAI ? "Completion" : "Message" }
    var host: String { self == .openAI ? "api.openai.com" : "api.anthropic.com" }
}

struct OrganizationReport: Equatable {
    let tokens: Int
    let dollars: Double
    var rate: String?
    var asOf = Date()
    var utcDay: String { String(ISO8601DateFormatter().string(from: asOf).prefix(10)) }
    var expired: Bool { Date().timeIntervalSince(asOf) >= 600 || utcDay != String(ISO8601DateFormatter().string(from: Date()).prefix(10)) }
    var cost: String { String(format: "$%.2f", dollars) }
    var summary: String { "\(AIUsageStore.compact(tokens)) tokens · \(cost)" }
}

enum ReportError: String, Error {
    case credentials = "Check the Admin key and organization permissions."
    case limited = "Request limit reached. Try again later."
    case network = "Cannot reach the provider. Check your connection."
    case response = "The report is incomplete or unsupported."
    case redirect = "The provider redirected the request. Connection stopped."
    case vault = "Check Keychain access and try again."
}

struct OrganizationAPI {
    private let testPort: UInt16?
    private let testDate: Date?
    init() { testPort = nil; testDate = nil }
    init(loopback port: UInt16, at date: Date) {
        precondition(AppPaths.isTestRun)
        testPort = port
        testDate = date
    }

    func report(_ provider: Organization, key: String) async throws -> OrganizationReport {
        guard (testPort != nil) == AppPaths.isTestRun,
              key.hasPrefix(provider == .openAI ? "sk-admin-" : "sk-ant-admin"), key.utf8.count <= 1024,
              key.utf8.allSatisfy({ (33...126).contains($0) }) else { throw ReportError.credentials }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 15
        configuration.connectionProxyDictionary = testPort == nil ? nil : [:]
        let session = URLSession(configuration: configuration, delegate: DirectOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let now = testDate ?? Date()
        let day = Int(now.timeIntervalSince1970) / 86400 * 86400
        let openAI = provider == .openAI
        let start = openAI ? String(day) : ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(day)))
        func fetch(_ path: String) async throws -> Data {
            try Task.checkCancellation()
            var url = URLComponents()
            url.scheme = testPort == nil ? "https" : "http"
            url.host = testPort == nil ? provider.host : "127.0.0.1"
            url.port = testPort.map(Int.init)
            url.path = "/v1/" + path
            if !path.hasSuffix("rate_limits") {
                url.queryItems = [URLQueryItem(name: openAI ? "start_time" : "starting_at", value: start),
                                  URLQueryItem(name: "bucket_width", value: "1d")]
            }
            guard let target = url.url else { throw ReportError.response }
            var request = URLRequest(url: target)
            if openAI { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
            else {
                request.setValue(key, forHTTPHeaderField: "x-api-key")
                request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
            }
            let (data, response) = try await session.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200: return data
            case 300...399: throw ReportError.redirect
            case 401, 403: throw ReportError.credentials
            case 429: throw ReportError.limited
            default: throw ReportError.response
            }
        }
        do {
            let usage = try await fetch(openAI ? "organization/usage/completions" : "organizations/usage_report/messages")
            let costs = try await fetch(openAI ? "organization/costs" : "organizations/cost_report")
            var report = try Self.parse(provider, usage: usage, costs: costs)
            report.asOf = now
            if !openAI, let data = try? await fetch("organizations/rate_limits") {
                report.rate = Self.firstRate(data)
            }
            return report
        } catch let error as ReportError { throw error }
        catch { throw ReportError.network }
    }

    private struct Page<Row: Decodable>: Decodable {
        struct Bucket: Decodable { let results: [Row] }
        let data: [Bucket]
        let has_more: Bool
        func rows() throws -> [Row] {
            guard !has_more else { throw ReportError.response }
            return data.flatMap(\.results)
        }
    }
    private struct Completion: Decodable { let input_tokens, output_tokens: Int }
    private struct Message: Decodable {
        struct Cache: Decodable { let ephemeral_1h_input_tokens, ephemeral_5m_input_tokens: Int }
        let uncached_input_tokens, cache_read_input_tokens, output_tokens: Int
        let cache_creation: Cache
    }
    private struct Cost: Decodable {
        struct Amount: Decodable { let currency: String; let value: Double }
        let amount: Amount
    }
    private struct Cents: Decodable { let currency, amount: String }

    static func parse(_ provider: Organization, usage: Data, costs: Data) throws -> OrganizationReport {
        let decoder = JSONDecoder()
        var count = 0, usd = 0.0
        func add(_ values: Int...) throws {
            for n in values {
                guard n >= 0, n <= Int.max - count else { throw ReportError.response }
                count += n
            }
        }
        do {
            switch provider {
            case .openAI:
                for row in try decoder.decode(Page<Completion>.self, from: usage).rows() {
                    try add(row.input_tokens, row.output_tokens)
                }
                for row in try decoder.decode(Page<Cost>.self, from: costs).rows() {
                    guard row.amount.currency.lowercased() == "usd" else { throw ReportError.response }
                    usd += row.amount.value
                }
            case .anthropic:
                for row in try decoder.decode(Page<Message>.self, from: usage).rows() {
                    try add(row.uncached_input_tokens, row.cache_read_input_tokens, row.output_tokens,
                            row.cache_creation.ephemeral_1h_input_tokens, row.cache_creation.ephemeral_5m_input_tokens)
                }
                for row in try decoder.decode(Page<Cents>.self, from: costs).rows() {
                    guard row.currency.lowercased() == "usd", let cents = Double(row.amount) else { throw ReportError.response }
                    usd += cents / 100
                }
            }
            guard usd.isFinite else { throw ReportError.response }
            return OrganizationReport(tokens: count, dollars: usd)
        } catch { throw ReportError.response }
    }

    private static func firstRate(_ data: Data) -> String? {
        struct Rates: Decodable {
            struct Entry: Decodable {
                struct Group: Decodable { let type: String; let display_name: String? }
                struct Limit: Decodable { let type: String; let value: Int? }
                let group: Group
                let limits: [Limit]
            }
            let data: [Entry]
        }
        guard let rates = try? JSONDecoder().decode(Rates.self, from: data) else { return nil }
        for entry in rates.data where entry.group.type == "model_group" {
            if let name = entry.group.display_name,
               let rpm = entry.limits.first(where: { $0.type == "requests_per_minute" })?.value {
                return "\(name) · \(rpm) requests/min"
            }
        }
        return nil
    }
}
