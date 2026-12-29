import Foundation

private actor MemoryVault: UsageVault {
    var calls = 0
    var keys: [Organization: String] = [:]
    var failRemoval = false
    func failOnce() { failRemoval = true }
    func read(_ provider: Organization) throws -> String {
        calls += 1
        guard let key = keys[provider] else { throw ReportError.vault }
        return key
    }
    func save(_ key: String, for provider: Organization) { calls += 1; keys[provider] = key }
    func remove(_ provider: Organization) throws {
        calls += 1
        if failRemoval { failRemoval = false; throw ReportError.vault }
        keys[provider] = nil
    }
}

extension OrganizationUsage {
    static func selfTest() async {
        selfTestRan()
        precondition(AppPaths.isTestRun)
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd,$0,len) } }
        precondition(bound == 0 && listen(fd, 4) == 0)
        _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd,$0,&len) } }
        let port = UInt16(bigEndian: addr.sin_port)
        let api = OrganizationAPI(loopback: port, at: Date(timeIntervalSince1970: 1735732800))
        let vault = MemoryVault()
        let name = UUID().uuidString
        defer { AppPaths.defaults.removeObject(forKey: name) }
        func reload() -> OrganizationUsage {
            OrganizationUsage(vault: vault, api: api, settings: Setting(name, default: UsageConnection()))
        }
        let usage = reload()
        await usage.refresh()
        await usage.connect(.openAI, key: "sk-ant-admin-fixture")
        precondition(usage.issue == .credentials)
        await usage.connect(.anthropic, key: "sk-admin-fixture")
        precondition(usage.issue == .credentials)
        let initial = await vault.calls
        var pending = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        precondition(initial == 0 && poll(&pending, 1, 0) == 0)
        let usagePath = "organization/usage/completions"
        let messagePath = "organizations/usage_report/messages"
        let rows: [(String, Int, String)] = [
            (usagePath, 401, ""), (usagePath, 403, ""), (usagePath, 429, ""),
            (usagePath, 302, ""), (messagePath, 307, ""),
            (usagePath, 200, #"{"has_more":false,"data":[{"results":[{"input_tokens":1000,"output_tokens":200}]}]}"#),
            ("organization/costs", 200, #"{"has_more":false,"data":[{"results":[{"amount":{"value":2.5,"currency":"usd"}}]}]}"#),
            (usagePath, 429, ""),
            (messagePath, 200, #"{"has_more":false,"data":[{"results":[{"uncached_input_tokens":20,"output_tokens":10,"cache_read_input_tokens":5,"cache_creation":{"ephemeral_1h_input_tokens":2,"ephemeral_5m_input_tokens":3}}]}]}"#),
            ("organizations/cost_report", 200, #"{"has_more":false,"data":[{"results":[{"amount":"125.00","currency":"USD"}]}]}"#),
            ("organizations/rate_limits", 200, #"{"data":[{"group":{"type":"model_group","display_name":"Demo"},"limits":[{"type":"requests_per_minute","value":50}]}]}"#)
        ]
        let finished = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            defer { close(fd); finished.signal() }
            for (path, status, body) in rows {
                let client = accept(fd,nil,nil)
                precondition(client >= 0)
                defer { close(client) }
                var request = ""
                var bytes = [UInt8](repeating: 0, count: 4096)
                while !request.contains("\r\n\r\n") {
                    let n = read(client, &bytes, bytes.count)
                    precondition(n > 0 && request.count < 16384)
                    request += String(decoding: bytes.prefix(n), as: UTF8.self).lowercased()
                }
                precondition(request.hasPrefix("get /v1/" + path) && !request.contains("/leak"))
                let anthropic = path.hasPrefix("organizations/")
                let query = anthropic ? "starting_at=2025-01-01t00:00:00z" : "start_time=1735689600"
                let suffix = path.hasSuffix("rate_limits") ? "" : "?" + query + "&bucket_width=1d"
                precondition(request.removingPercentEncoding?.hasPrefix("get /v1/" + path + suffix + " http/") == true)
                precondition(request.contains("anthropic-version: 2026-10-21") == anthropic)
                precondition(request.contains("authorization: bearer sk-admin-fixture") == !anthropic)
                precondition(request.contains("x-api-key: sk-ant-admin-fixture") == anthropic)
                let location = (300..<400).contains(status) ? "Location: http://127.0.0.1:\(port)/leak\r\n" : ""
                let reply = "HTTP/1.1 \(status) Stub\r\n\(location)Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                try! FileHandle(fileDescriptor: client, closeOnDealloc: false).write(contentsOf: Data(reply.utf8))
            }
        }
        for failure in [ReportError.credentials, .credentials, .limited, .redirect] {
            await usage.connect(.openAI, key: "sk-admin-fixture")
            precondition(usage.issue == failure && usage.provider == nil)
        }
        await usage.connect(.anthropic, key: "sk-ant-admin-fixture")
        let failed = await vault.calls
        precondition(usage.issue == .redirect && failed == 0)
        await usage.connect(.openAI, key: "sk-admin-fixture")
        precondition(usage.report?.utcDay == "2025-01-01")
        precondition(usage.report?.summary == "1.2K tokens · $2.50")
        precondition(!String(decoding: AppPaths.defaults.data(forKey: name)!, as: UTF8.self).contains("fixture"))
        let restored = reload()
        await restored.refresh()
        precondition(restored.issue == .limited && restored.provider == .openAI)
        await vault.failOnce()
        await restored.disconnect()
        precondition(restored.removing && restored.issue == .vault)
        await reload().refresh()
        await restored.disconnect()
        precondition(reload().provider == nil)
        await restored.connect(.anthropic, key: "sk-ant-admin-fixture")
        precondition(restored.report?.summary == "40 tokens · $1.25" && restored.report?.rate == "Demo · 50 requests/min")
        precondition(finished.wait(timeout: .now() + 2) == .success)
        await restored.refresh()
        precondition(restored.issue == .network && restored.report == nil)
        await restored.disconnect()
        let empty = await vault.keys.isEmpty
        precondition(empty && restored.provider == nil)
        print("organization loopback: offline default, mock vault, costs, rate, 401/403/429, no redirect leak, offline, removal retry passed")
    }
}
