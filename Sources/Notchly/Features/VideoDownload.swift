import AVFoundation
import SwiftUI

private final class DirectOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

enum DirectVideo {
    enum Failure: Error { case link, response, movie, range, export }
    static func url(_ text: String) -> URL? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: raw, encodingInvalidCharacters: false),
              ["https","http"].contains(u.scheme?.lowercased() ?? ""), u.host?.isEmpty == false,
              u.user == nil, u.password == nil, u.fragment == nil,
              ["mp4","mov","m4v"].contains(u.pathExtension.lowercased()), !u.hasDirectoryPath else { return nil }
        return u
    }

    static func fetch(_ text: String, start: Double?, end: Double?, folder: URL) async throws -> URL {
        guard let link = url(text) else { throw Failure.link }
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 1800
        if AppPaths.isTestRun {
            guard link.host == "127.0.0.1" else { throw Failure.link }
            config.connectionProxyDictionary = [:]
        }
        let session = URLSession(configuration: config, delegate: DirectOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        let (tmp, response) = try await session.download(from: link)
        let fm = FileManager.default
        defer { try? fm.removeItem(at: tmp) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.response }
        try Task.checkCancellation()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let staging = folder.appendingPathComponent(".video-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        let input = staging.appendingPathComponent("source." + link.pathExtension.lowercased())
        try fm.moveItem(at: tmp, to: input)
        let asset = AVURLAsset(url: input, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
        guard try await !asset.loadTracks(withMediaType: .video).isEmpty else { throw Failure.movie }
        var file = input
        if start != nil || end != nil {
            let length = try await asset.load(.duration).seconds
            let a = start ?? 0, b = end ?? length
            guard a.isFinite, b.isFinite, length.isFinite, a >= 0, b > a, b <= length else { throw Failure.range }
            guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { throw Failure.export }
            file = staging.appendingPathComponent("clip.mp4")
            exporter.outputURL = file
            exporter.outputFileType = .mp4
            exporter.timeRange = CMTimeRange(start: CMTime(seconds: a, preferredTimescale: 600),
                                             end: CMTime(seconds: b, preferredTimescale: 600))
            nonisolated(unsafe) let active = exporter
            try Task.checkCancellation()
            await withTaskCancellationHandler {
                await withCheckedContinuation { resume in
                    active.exportAsynchronously { resume.resume() }
                    if Task.isCancelled { active.cancelExport() }
                }
            } onCancel: {
                if active.status == .waiting || active.status == .exporting { active.cancelExport() }
            }
            guard exporter.status == .completed else { throw Failure.export }
        }
        try Task.checkCancellation()
        let output = FileConverter.freeName("Video", file.pathExtension, in: folder)
        try fm.moveItem(at: file, to: output)
        return output
    }

    @MainActor static func selfTest() async {
        selfTestRan()
        for invalid in ["file:///tmp/file.mp4","ftp://example.com/a.mov","https://example.com/page?x=.mp4","/a.mp4","https://name@example.com/a.mov"] {
            precondition(url(invalid) == nil)
        }
        precondition(url("https://example.com/A.M4V?token=x") != nil)
        let dir = DataFile.folder.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let source = dir.appendingPathComponent("sample.mp4")
        try! await FileConverter.makeMovie(source, audio: true)
        let contents = try! Data(contentsOf: source)
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd,$0,len) } }
        precondition(bound == 0 && listen(fd, 4) == 0)
        _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd,$0,&len) } }
        let link = "http://127.0.0.1:\(UInt16(bigEndian: addr.sin_port))/movie.mp4"
        let started = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            defer { close(fd) }
            for n in 0..<3 {
                let client = accept(fd,nil,nil)
                guard client >= 0 else { return }
                defer { close(client) }
                var request = [UInt8](repeating:0,count:4096)
                _ = read(client,&request,request.count)
                var one: Int32 = 1
                setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
                if n == 2 { started.signal(); Thread.sleep(forTimeInterval: 0.5) }
                let reply = Data("HTTP/1.1 200 OK\r\nContent-Type: video/mp4\r\nContent-Length: \(contents.count)\r\nConnection: close\r\n\r\n".utf8) + contents
                try? FileHandle(fileDescriptor:client,closeOnDealloc:false).write(contentsOf: reply)
            }
        }
        let whole = try! await fetch(link,start:nil,end:nil,folder:dir)
        precondition((try! Data(contentsOf: whole)) == contents)
        TrayStore.shared.add([whole])
        precondition(TrayStore.shared.files.contains { $0.url == whole })
        let clip = try! await fetch(link,start:0.2,end:0.7,folder:dir)
        let duration = try! await AVURLAsset(url:clip).load(.duration).seconds
        precondition(abs(duration-0.5) < 0.08)
        let task = Task.detached { try await fetch(link,start:nil,end:nil,folder:dir) }
        let ready = await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: started.wait(timeout: .now()+5) == .success) }
        }
        precondition(ready)
        task.cancel()
        do { _ = try await task.value; preconditionFailure("cancelled request completed") }
        catch is CancellationError {}
        catch let failure as URLError where failure.code == .cancelled {}
        catch { preconditionFailure("unexpected cancellation result: \(error)") }
        precondition((try! FileManager.default.contentsOfDirectory(atPath:dir.path)).count == 3)
        if let item = TrayStore.shared.files.first(where: { $0.url == whole }) { TrayStore.shared.remove(item.id) }
        print("video loopback: original in temporary Tray, trimmed to \(duration)s, in-flight cancellation left no file")
    }
}

@MainActor @Observable
final class VideoTransfer {
    static let shared = VideoTransfer()
    var open = false
    var link = ""
    var start = ""
    var end = ""
    var message: String?
    var task: Task<Void,Never>?
    func begin() {
        guard task == nil, !AppPaths.isTestRun else { return }
        let a = Double(start), b = Double(end)
        guard DirectVideo.url(link) != nil else { message = "Use a direct HTTP or HTTPS link ending in .mp4, .mov or .m4v."; return }
        guard start.isEmpty || a != nil, end.isEmpty || b != nil, (a ?? 0) >= 0, (b ?? .infinity) > (a ?? 0) else {
            message = "Enter a valid range in seconds."; return
        }
        message = nil
        task = Task {
            defer { task = nil }
            do {
                let output = try await DirectVideo.fetch(link, start:a, end:b, folder:DataFile.folder.appendingPathComponent("Videos"))
                if Task.isCancelled { try? FileManager.default.removeItem(at:output); return }
                TrayStore.shared.add([output])
                guard TrayStore.shared.files.contains(where: { $0.url == output }) else {
                    message = "Saved in the Videos data folder. Could not add to the Tray."; return
                }
                link = ""; start = ""; end = ""; open = false
            } catch {
                message = Task.isCancelled ? "Cancelled" : "Check the direct link and trim range. Redirects and web pages are unsupported."
            }
        }
    }
}

struct VideoForm: View {
    @Environment(NotchModel.self) private var notch: NotchModel?
    private enum Field { case link, start, end }
    @FocusState private var focused: Field?
    var body: some View {
        @Bindable var state = VideoTransfer.shared
        VStack(alignment: .leading, spacing: Space.s) {
            WidgetHeader(symbol: "arrow.down.circle", title: "Download video", trailing: "MP4 · MOV · M4V")
            TextField("Direct video URL", text: $state.link).focused($focused, equals: .link).disabled(state.task != nil)
            HStack {
                Text("Trim in seconds").font(Theme.caption)
                TextField("Start", text:$state.start).focused($focused, equals: .start).frame(width:72).disabled(state.task != nil)
                TextField("End", text:$state.end).focused($focused, equals: .end).frame(width:72).disabled(state.task != nil)
                Spacer()
                if let task = state.task {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { task.cancel() }.buttonStyle(GhostButtonStyle(compact:true))
                } else {
                    Button("Back") { state.open = false; state.message = nil }.buttonStyle(GhostButtonStyle(compact:true))
                    Button("Download") { state.begin() }.buttonStyle(FilledButtonStyle(compact:true)).disabled(state.link.isEmpty)
                }
            }
            Text(state.message ?? "Leave both times blank to keep the full video.").font(Theme.caption)
                .foregroundStyle(state.message == nil ? Theme.secondaryText : Theme.warning)
        }
        .onChange(of: focused) { notch?.keyboardPinned = focused != nil }
        .onDisappear { if focused != nil { notch?.keyboardPinned = false } }
        .textFieldStyle(.roundedBorder).foregroundStyle(.white).padding(Space.m).background(Theme.card,in: RoundedRectangle(cornerRadius: Radius.card))
    }
}
