import Carbon
import SwiftUI
import SQLite3

struct ChatLine: Identifiable, Equatable {
    let id: Int64
    let chat: String
    let name: String
    let text: String
    let mine: Bool
}

enum ChatReader {
    enum Failure: Error { case unavailable }
    static func recent(_ url: URL) throws -> [ChatLine] {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              sqlite3_db_readonly(db, "main") == 1 else { throw Failure.unavailable }
        sqlite3_busy_timeout(db, 300)
        let sql = """
        SELECT m.ROWID,c.guid,COALESCE(NULLIF(c.display_name,''),c.chat_identifier,c.guid),
               COALESCE(NULLIF(m.text,''),'[Attachment or rich message]'),m.is_from_me
        FROM message m JOIN chat_message_join j ON j.message_id=m.ROWID
        JOIN chat c ON c.ROWID=j.chat_id WHERE length(c.guid)>0
        ORDER BY m.date DESC, m.ROWID DESC LIMIT 100
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw Failure.unavailable }
        func value(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
        var lines: [ChatLine] = []
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW:
                lines.append(ChatLine(id: sqlite3_column_int64(stmt, 0), chat: value(1), name: value(2),
                                      text: value(3), mine: sqlite3_column_int(stmt, 4) != 0))
            case SQLITE_DONE: return lines
            default: throw Failure.unavailable
            }
        }
    }
}

@MainActor @Observable
final class MessagesStore {
    static let shared = MessagesStore()
    private(set) var enabled = false
    private(set) var lines: [ChatLine] = []
    var issue: String?
    var sending = false
    private var generation = 0
    func update(_ on: Bool) {
        generation += 1
        enabled = on && AppPaths.layout.isRelease
        lines = []; issue = nil
        if enabled { refresh() }
    }

    func refresh() {
        guard enabled, AppPaths.layout.isRelease else { return }
        generation += 1
        let ticket = generation
        Task {
            let result = await Task.detached {
                try? ChatReader.recent(AppPaths.home.appendingPathComponent("Library/Messages/chat.db"))
            }.value
            guard enabled, ticket == generation else { return }
            lines = result ?? []
            issue = result == nil ? "Cannot read Messages. Check Full Disk Access for Notchly, then reopen the app. The database format may also be unsupported." : nil
        }
    }

    // Pass values as Apple event descriptors. Neither value enters script source or a process argument.
    nonisolated static let script = """
    on replytochat(chatID, replyText)
        tell application "Messages"
            set destinationChat to chat id chatID
            if (id of destinationChat) is not chatID then error "Chat unavailable"
            send replyText to destinationChat
        end tell
    end replytochat
    """
    nonisolated static func event(_ chat: String, _ text: String) -> NSAppleEventDescriptor {
        let call = NSAppleEventDescriptor(eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASSubroutineEvent),
                                          targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        call.setParam(.init(string: "replytochat"), forKeyword: AEKeyword(keyASSubroutineName))
        let args = NSAppleEventDescriptor.list()
        args.insert(.init(string: chat), at: 1)
        args.insert(.init(string: text), at: 2)
        call.setParam(args, forKeyword: AEKeyword(keyDirectObject))
        return call
    }

    func send(_ chat: String, _ body: String) async -> Bool {
        guard enabled, AppPaths.layout.isRelease, !sending, lines.contains(where: { $0.chat == chat }),
              !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        sending = true
        defer { sending = false }
        let ticket = generation
        let sent = await withCheckedContinuation { continuation in
            MediaService.queue.async {
                var error: NSDictionary?
                guard let handler = NSAppleScript(source: Self.script) else { continuation.resume(returning: false); return }
                _ = handler.executeAppleEvent(Self.event(chat, body), error: &error)
                continuation.resume(returning: error == nil)
            }
        }
        guard enabled, ticket == generation else { return sent }
        guard sent else {
            issue = "Reply not confirmed. Check Messages and Privacy & Security → Automation → Notchly before retrying."
            return false
        }
        refresh()
        return true
    }

    static func selfTest() {
        selfTestRan()
        precondition(!shared.enabled && shared.lines.isEmpty)
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        precondition((try? ChatReader.recent(path)) == nil && !FileManager.default.fileExists(atPath: path.path))
        var db: OpaquePointer?
        precondition(sqlite3_open(path.path, &db) == SQLITE_OK)
        let fixture = """
        CREATE TABLE chat(guid,display_name,chat_identifier);
        CREATE TABLE message(text,is_from_me,date);
        CREATE TABLE chat_message_join(chat_id,message_id);
        INSERT INTO chat VALUES('one','','Alex'),('two','Group','x');
        INSERT INTO message VALUES('hello',0,1),(NULL,1,2),('new',0,3);
        INSERT INTO chat_message_join VALUES(1,1),(1,2),(2,3);
        """
        precondition(sqlite3_exec(db,fixture,nil,nil,nil) == SQLITE_OK)
        sqlite3_close(db)
        let rows = try! ChatReader.recent(path)
        precondition(rows.map(\.name) == ["Group","Alex","Alex"] && rows[1].mine && rows[0].text == "new")
        let input = "quotes \" & newline\n-- text"
        let args = event("id'foo", input).paramDescriptor(forKeyword: AEKeyword(keyDirectObject))
        precondition(args?.atIndex(1)?.stringValue == "id'foo" && args?.atIndex(2)?.stringValue == input && !script.contains(input))
    }
}

struct MessagesPanel: View {
    @Environment(NotchModel.self) private var notch: NotchModel?
    @FocusState private var composing: Bool
    var preview: [ChatLine]? = nil
    @State private var selected: String?
    @State private var draft = ""
    var body: some View {
        let store = MessagesStore.shared
        let lines = preview ?? store.lines
        let threads = lines.reduce(into: [ChatLine]()) { result, line in
            if !result.contains(where: { $0.chat == line.chat }) { result.append(line) }
        }
        let current = selected
        HStack(spacing: Space.m) {
            VStack(alignment: .leading) {
                HStack {
                    Text("Messages").font(Theme.title(13))
                    Spacer()
                    RoundButton(symbol: "arrow.clockwise", size: 22, label: "Refresh messages") { store.refresh() }
                }
                ScrollView {
                    ForEach(threads) { line in
                        Button {
                            if current != line.chat { selected = line.chat; draft = "" }
                        } label: {
                            Text(line.name).font(Theme.caption).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(6).background(current == line.chat ? Theme.chipHover : .clear, in: RoundedRectangle(cornerRadius: 7))
                        }.buttonStyle(.plain)
                    }
                }
            }.frame(width: 166)
            Divider()
            VStack(alignment: .leading, spacing: Space.s) {
                if let issue = store.issue { Text(issue).font(Theme.caption).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
                if let current, let line = threads.first(where: { $0.chat == current }) {
                    Text(line.name).font(Theme.title(12)).lineLimit(1)
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            ForEach(lines.filter { $0.chat == current }) { item in
                                Text(verbatim: (item.mine ? "You · " : "") + item.text).font(Theme.caption)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    HStack {
                        TextField("Reply to " + line.name, text: $draft).focused($composing).textFieldStyle(.roundedBorder)
                        Button("Send") {
                            let reply = draft
                            Task { @MainActor in
                                if await store.send(current, reply), selected == current, draft == reply { draft = "" }
                            }
                        }
                            .buttonStyle(FilledButtonStyle(compact: true))
                            .disabled(store.sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityLabel("Send reply to " + line.name)
                    }
                } else if store.issue == nil { Text("No recent messages").font(Theme.caption) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.foregroundStyle(.white).padding(Space.s).background(Theme.card, in: RoundedRectangle(cornerRadius: Radius.card))
        .onChange(of: composing) { notch?.keyboardPinned = composing }
        .onDisappear { if composing { notch?.keyboardPinned = false } }
        .onAppear {
            selected = threads.first?.chat
            if preview == nil { store.refresh() }
        }
        .onChange(of: threads.map(\.chat)) { _, chats in
            if !chats.contains(selected ?? "") { draft = ""; selected = chats.first }
        }
    }
}
