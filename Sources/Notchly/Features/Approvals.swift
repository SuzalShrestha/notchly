import AppKit
import SwiftUI

// MARK: - Approve an agent's permission request from the notch (opt-in)
//
// Contract: Claude Code and Codex run a PermissionRequest hook and read a `decision` object
// (`behavior` allow or deny) from its stdout. No output means no decision: the agent asks you itself.
// The hook script sends the request over Notchly's user-only socket and waits a fixed time for one
// word, "allow" or "deny". Anything else (no answer, timeout, app closed, error) prints nothing.

/// One PermissionRequest that a hook script waits on.
struct ApprovalRequest: Identifiable, Sendable {
    let id = UUID()
    let harness: Harness
    let tool: String
    /// The full shell command, when the tool has one; shown first and in full.
    let command: String?
    /// Every other field of the tool input, as pretty JSON.
    let details: String
    let cwd: String
    let sessionID: String
    let toolUseID: String?
    /// Seconds the hook script waits; the card goes away 1 s before.
    let wait: TimeInterval

    /// Longer input is not shown in the notch, and Allow is then not offered.
    static let displayLimit = 20_000
    var fitsOnCard: Bool { (command?.count ?? 0) + details.count <= Self.displayLimit }
    var project: String { cwd.isEmpty ? harness.name : URL(fileURLWithPath: cwd).lastPathComponent }

    /// True for the hook script's approval envelope, valid or not (so it never reaches the session parser).
    static func isEnvelope(_ data: Data) -> Bool {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return (o["notchly"] as? [String: Any])?["event"] as? String == "approve"
    }

    /// `{"notchly":{"agent":"…","event":"approve","wait":"90"},"payload":{PermissionRequest input}}`.
    /// nil: not a PermissionRequest from Claude Code or Codex.
    init?(json data: Data) {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let env = o["notchly"] as? [String: Any], env["event"] as? String == "approve",
              let p = o["payload"] as? [String: Any], p["hook_event_name"] as? String == "PermissionRequest",
              let tool = p["tool_name"] as? String, !tool.isEmpty,
              let sid = p["session_id"] as? String, !sid.isEmpty else { return nil }
        guard let agent = env["agent"] as? String, ["-", "codex"].contains(agent),
              let seconds = env["wait"] as? String, let duration = Int(seconds), (1...120).contains(duration),
              var input = p["tool_input"] as? [String: Any], !input.isEmpty,
              input["command"] == nil || input["command"] is String,
              tool != "Bash" || (input["command"] as? String)?.isEmpty == false else { return nil }
        harness = Harness(payload: p, event: "PermissionRequest", agent: agent == "-" ? nil : agent)
        // Only agents whose decision contract is documented; Grok also runs Claude's hooks.
        guard harness == .claude || harness == .codex else { return nil }
        self.tool = tool
        sessionID = sid
        toolUseID = p["tool_use_id"] as? String ?? p["toolUseId"] as? String
        cwd = p["cwd"] as? String ?? ""
        command = input.removeValue(forKey: "command") as? String
        guard let json = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return nil }
        details = input.isEmpty ? "" : String(decoding: json, as: UTF8.self)
        wait = TimeInterval(duration)
    }
}

@MainActor @Observable
final class ApprovalStore {
    static let shared = ApprovalStore()
    static let maxPending = 4
    private(set) var pending: [ApprovalRequest] = []
    @ObservationIgnored private var sockets: [UUID: Int32] = [:]
    @ObservationIgnored private var timers: [UUID: Timer] = [:]

    var isOn: Bool { let s = AgentsFeature.settings.value; return s.enabled && s.approveInNotch }

    /// Takes the socket of one request. Off, too many, or not valid: closed with no answer.
    func receive(_ r: ApprovalRequest?, socket fd: Int32) {
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        guard let r, isOn, r.fitsOnCard, pending.count < Self.maxPending else { close(fd); return }
        pending.append(r)
        sockets[r.id] = fd
        timers[r.id] = Timer.scheduledTimer(withTimeInterval: max(1, r.wait - 1), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.finish(r.id, reply: nil) }
        }
        AgentStore.shared.refreshActivities()
    }

    /// Allow or deny this one request. Nothing is remembered for later requests.
    @discardableResult
    func decide(_ id: UUID, allow: Bool) -> Bool { finish(id, reply: allow ? "allow\n" : "deny\n") }

    /// Back to the agent's own prompt now.
    func handBack(_ id: UUID) { finish(id, reply: nil) }

    /// The agent went on (the tool ran, or the turn stopped): you answered in the terminal, so the card goes.
    func agentMoved(session: String, endedTool: String?, toolUseID: String? = nil) {
        let matches = pending.filter { $0.sessionID == session && (endedTool == nil || endedTool == $0.tool) }
        if endedTool == nil {
            for request in matches { handBack(request.id) }
        } else if let toolUseID, let match = matches.first(where: { $0.toolUseID == toolUseID }) {
            handBack(match.id)
        } else if matches.count == 1, matches[0].toolUseID == nil || toolUseID == nil {
            handBack(matches[0].id)
        }
    }

    func cancelPending(for harness: Harness? = nil) {
        for request in pending where harness == nil || request.harness == harness { handBack(request.id) }
    }

    @discardableResult
    private func finish(_ id: UUID, reply: String?) -> Bool {
        guard let fd = sockets.removeValue(forKey: id) else { return false }
        timers.removeValue(forKey: id)?.invalidate()
        var sent = false
        if let reply, isOn {
            let bytes = Array(reply.utf8)
            sent = write(fd, bytes, bytes.count) == bytes.count
        }
        close(fd)
        pending.removeAll { $0.id == id }
        AgentStore.shared.refreshActivities()
        return sent
    }

    // MARK: Test

    /// The generated hook script against a temporary socket, with hand-made PermissionRequest JSON.
    static func selfTest() async {
        selfTestRan()
        let claudeInput = #"{"session_id":"s1","transcript_path":"/tmp/x/.claude/projects/p/s1.jsonl","cwd":"/tmp/proj","permission_mode":"default","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm -rf node_modules\nls","description":"Remove node_modules"},"permission_suggestions":[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"rm -rf node_modules"}],"behavior":"allow","destination":"localSettings"}]}"#
        // Parser: full command kept, other fields shown, unknown agents and other events refused.
        func env(_ agent: String, _ payload: String) -> Data { Data(#"{"notchly":{"agent":"\#(agent)","event":"approve","wait":"90"},"payload":\#(payload)}"#.utf8) }
        let r = ApprovalRequest(json: env("-", claudeInput))!
        precondition(r.harness == .claude && r.tool == "Bash" && r.command == "rm -rf node_modules\nls" && r.details.contains("Remove node_modules")
                     && r.wait == 90 && r.project == "proj" && r.fitsOnCard)
        precondition(ApprovalRequest(json: env("codex", #"{"session_id":"c","hook_event_name":"PermissionRequest","tool_name":"apply_patch","tool_input":{"command":"*** Begin Patch"}}"#))?.harness == .codex)
        precondition(ApprovalRequest(json: env("-", claudeInput.replacingOccurrences(of: "/.claude/", with: "/.grok/"))) == nil)
        precondition(ApprovalRequest(json: env("-", claudeInput.replacingOccurrences(of: "PermissionRequest", with: "PreToolUse"))) == nil)
        precondition(ApprovalRequest.isEnvelope(env("-", "{}")) && !ApprovalRequest.isEnvelope(Data(claudeInput.utf8)))
        let huge = claudeInput.replacingOccurrences(of: "rm -rf node_modules\\nls", with: String(repeating: "x", count: ApprovalRequest.displayLimit + 1))
        precondition(ApprovalRequest(json: env("-", huge))?.fitsOnCard == false)

        // Hook files: the PermissionRequest hook is added only with the setting on and a new Connect.
        let old = HookInstaller.merged([:], add: true, target: .claude, command: "/x/notchly-hook.sh")!
        precondition(HookInstaller.isInstalled(old, .claude) && !HookInstaller.isInstalled(old, .claude, approve: true))
        precondition((old["hooks"] as! [String: Any])["PermissionRequest"] == nil)
        let new = HookInstaller.merged(old, add: true, target: .claude, command: "/x/notchly-hook.sh", approve: true)!
        let group = ((new["hooks"] as! [String: Any])["PermissionRequest"] as! [[String: Any]])
        let handler = (group[0]["hooks"] as! [[String: Any]])[0]
        precondition(group.count == 1 && group[0]["matcher"] as? String == "*" && handler["command"] as? String == "/x/notchly-hook.sh approve - 90"
                     && handler["timeout"] as? Int == 100 && handler["onFailure"] == nil && HookInstaller.isInstalled(new, .claude, approve: true))
        let codex = HookTarget.all.first { $0.harness == .codex }!
        let c = HookInstaller.merged([:], add: true, target: codex, command: "/x/notchly-hook.sh", approve: true)!
        precondition(((c["hooks"] as! [String: Any])["PermissionRequest"] as! [[String: Any]])[0]["matcher"] == nil)
        // Turning the setting off and connecting again takes the hook out.
        precondition((HookInstaller.merged(new, add: true, target: .claude, command: "/x/notchly-hook.sh")!["hooks"] as! [String: Any])["PermissionRequest"] == nil)
        for t in HookTarget.all where t.harness != .claude && t.harness != .codex {
            precondition(!t.events(approve: true).contains("PermissionRequest"), "\(t.harness)")
        }

        // End to end: script → nc → temporary socket → store → answer → script output.
        let dir = AppPaths.sandbox ?? FileManager.default.temporaryDirectory
        let sock = dir.appendingPathComponent("approve-\(getpid()).sock").path
        let store = ApprovalStore.shared
        let before = AgentsFeature.settings.value
        var on = before; on.enabled = true; on.approveInNotch = true
        AgentsFeature.settings.value = on
        precondition(AgentBridgeServer.start(path: sock) { data, fd in
            guard ApprovalRequest.isEnvelope(data) else { return false }
            let r = ApprovalRequest(json: data)
            DispatchQueue.main.async { MainActor.assumeIsolated { store.receive(r, socket: fd) } }
            return true
        })
        let script = HookInstaller.script(socket: sock)
        /// Runs the hook as the agent would (stdin JSON, args), off the main thread; returns stdout and exit code.
        @Sendable func hook(_ input: String, _ args: [String], socket: String? = nil) async -> (out: String, code: Int32) {
            let s = socket.map { HookInstaller.script(socket: $0) } ?? script
            return await Task.detached {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/sh")
                p.arguments = ["-c", s, "notchly-hook.sh"] + args
                let i = Pipe(), o = Pipe()
                p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
                try! p.run()
                i.fileHandleForWriting.write(Data(input.utf8)); try? i.fileHandleForWriting.close()
                let out = o.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                return (String(decoding: out, as: UTF8.self), p.terminationStatus)
            }.value
        }
        func answer(_ act: @escaping @MainActor (UUID) -> Void) async -> (out: String, code: Int32) {
            async let result = hook(claudeInput, ["approve", "-", "10"])
            for _ in 0..<500 where store.pending.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
            precondition(store.pending.count == 1 && store.pending[0].command == "rm -rf node_modules\nls")
            act(store.pending[0].id)
            let r = await result
            precondition(store.pending.isEmpty)
            return r
        }
        precondition(!AgentsSettings().approveInNotch)
        for invalid in [claudeInput.replacingOccurrences(of: "tool_input", with: "missing"),
                        claudeInput.replacingOccurrences(of: #""command":"#, with: #""command":123,"other":"#),
                        huge, "{}"] {
            let result = await hook(invalid, ["approve", "-", "2"])
            precondition(result == ("", 0) && store.pending.isEmpty)
        }
        let switchedOff = await answer { id in
            AgentsFeature.settings.value.approveInNotch = false
            store.cancelPending()
            AgentsFeature.settings.value = on
            precondition(!store.decide(id, allow: true))
        }
        precondition(switchedOff == ("", 0))
        let allow = await answer {
            precondition(store.decide($0, allow: true))
            precondition(!store.decide($0, allow: true))
        }
        let allowJSON = (try? JSONSerialization.jsonObject(with: Data(allow.out.utf8))) as? [String: Any]
        let allowDecision = (allowJSON?["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any]
        precondition(allow.code == 0 && allowDecision?["behavior"] as? String == "allow" && allowDecision?.count == 1, allow.out)
        precondition(((allowJSON?["hookSpecificOutput"] as? [String: Any])?["hookEventName"] as? String) == "PermissionRequest")
        let deny = await answer { precondition(store.decide($0, allow: false)) }
        precondition(deny.code == 0 && deny.out.contains(#""behavior":"deny""#) && !deny.out.contains("allow"), deny.out)
        // Ask in Terminal, the agent moving on, a timeout, no app, another word, the setting off: no output at all.
        let back = await answer { store.handBack($0) }
        let moved = await answer { _ in store.agentMoved(session: "s1", endedTool: "Bash") }
        precondition(back == ("", 0) && moved == ("", 0))
        // Two commands from the same session can finish in either order.
        @Sendable func parallel(_ token: String) async -> (out: String, code: Int32) {
            await hook(claudeInput.replacingOccurrences(of: #""tool_name""#, with: #""tool_use_id":"\#(token)","tool_name""#), ["approve", "-", "10"])
        }
        async let first = parallel("one")
        async let second = parallel("two")
        for _ in 0..<500 where store.pending.count < 2 { try? await Task.sleep(for: .milliseconds(10)) }
        store.agentMoved(session: "s1", endedTool: "Bash")
        precondition(store.pending.count == 2)
        store.agentMoved(session: "s1", endedTool: "Bash", toolUseID: "two")
        precondition(store.pending.count == 1 && store.pending.first?.toolUseID == "one")
        store.cancelPending()
        let pair = await (first, second)
        precondition(pair.0 == ("", 0) && pair.1 == ("", 0))
        let t0 = Date()
        let timedOut = await hook(claudeInput, ["approve", "-", "1"])
        precondition(timedOut == ("", 0) && Date().timeIntervalSince(t0) < 5)
        for _ in 0..<100 where !store.pending.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }   // the card goes by itself
        precondition(store.pending.isEmpty)
        let noApp = await hook(claudeInput, ["approve", "-", "2"], socket: dir.appendingPathComponent("none.sock").path)
        precondition(noApp == ("", 0))
        let wrongWord = await answer { id in
            let fd = store.sockets[id]!
            _ = write(fd, Array("allow it\n".utf8), 9)
            store.handBack(id)
        }
        precondition(wrongWord == ("", 0))
        let truncated = await answer { id in
            _ = write(store.sockets[id]!, Array("allow".utf8), 5)
            store.handBack(id)
        }
        precondition(truncated == ("", 0))
        var off = on; off.approveInNotch = false
        AgentsFeature.settings.value = off
        let disabled = await hook(claudeInput, ["approve", "-", "10"])
        precondition(disabled == ("", 0) && store.pending.isEmpty)
        AgentsFeature.settings.value = before
        unlink(sock)
        print("approval test: allow and deny answered; hand back, agent moved on, timeout, no app, wrong word, invalid input, oversized input and setting off gave no output")
    }
}

// MARK: - Card

/// One request: who asks, the full input, then Deny, Ask in Terminal and Allow Once.
/// No default button and no key equivalent; Allow works only after the card has been visible for 1 s.
struct ApprovalCard: View {
    let request: ApprovalRequest
    @State private var armed = false

    var body: some View {
        let store = ApprovalStore.shared
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 22, height: 22).background(Theme.warning, in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(request.harness.short) asks to use \(request.tool)").font(Theme.title(12)).foregroundStyle(Theme.warning)
                    Text(request.project).font(Theme.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            if request.fitsOnCard {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if let command = request.command { Text(command).font(Theme.mono(11, weight: .semibold)).foregroundStyle(.white) }
                        if !request.details.isEmpty { Text(request.details).font(Theme.mono(10)).foregroundStyle(.white.opacity(0.75)) }
                    }
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                .frame(maxHeight: 96)
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityLabel("Request: \(request.command ?? "") \(request.details)")
            } else {
                Text("This request is too long to show here. Answer it in the terminal.")
                    .font(Theme.caption).foregroundStyle(.white.opacity(0.8))
            }
            HStack(spacing: Space.s) {
                Button("Deny") { store.decide(request.id, allow: false) }
                    .buttonStyle(GhostButtonStyle(compact: true))
                Button("Ask in Terminal") { store.handBack(request.id); TerminalFocus.activate() }
                    .buttonStyle(GhostButtonStyle(compact: true))
                Spacer(minLength: 0)
                Button("Allow Once") { store.decide(request.id, allow: true) }
                    .buttonStyle(FilledButtonStyle(tint: Theme.warning, compact: true))
                    .disabled(!armed || !request.fitsOnCard)
                    .accessibilityHint("Allows only this request")
            }
            .focusable(false)
        }
        .padding(Space.m)
        .background(Theme.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.warning.opacity(0.35), lineWidth: 0.5))
        .task(id: request.id) {
            armed = false
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { armed = true }
        }
    }
}
