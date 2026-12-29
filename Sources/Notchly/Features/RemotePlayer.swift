import Foundation

/// Optional system player. Retain the handle for the lifetime of the callbacks.
enum RemotePlayer {
    private static let library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY | RTLD_LOCAL)
    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? { library.flatMap { dlsym($0, name) } }
    typealias Read = @convention(c) (DispatchQueue, @escaping @convention(block) (NSDictionary?) -> Void) -> Void
    typealias Send = @convention(c) (UInt32, CFDictionary?) -> Bool
    typealias Seek = @convention(c) (Double) -> Bool

    static func parse(_ info: NSDictionary?) -> NowPlaying? {
        func field(_ name: String) -> Any? { info?["kMRMediaRemoteNowPlayingInfo" + name] }
        func string(_ name: String) -> String { String((field(name) as? String ?? "").prefix(1024)) }
        let title = string("Title"), artist = string("Artist"), album = string("Album")
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let rate = (field("PlaybackRate") as? NSNumber)?.doubleValue ?? 0
        let duration = (field("Duration") as? NSNumber)?.doubleValue ?? 0
        var elapsed = (field("ElapsedTime") as? NSNumber)?.doubleValue ?? 0
        if let stamp = field("Timestamp") as? Date, rate > 0 { elapsed += max(0, -stamp.timeIntervalSinceNow) * rate }
        let fields = [rate > 0 ? "playing" : "paused", title, artist, album, String(duration), String(elapsed), title + "|" + artist + "|" + album, ""]
        return NowPlaying(parsing: fields.joined(separator: NowPlaying.separator), source: .systemWide)
    }

    static func choose(_ local: NowPlaying?, remote: NowPlaying?) -> NowPlaying? {
        if local?.isPlaying == true { return local }
        return remote?.isPlaying == true ? remote : local ?? remote
    }

    // Called only from the serial player worker. A blocked callback never stalls subsequent polls.
    static func read(_ pointer: UnsafeMutableRawPointer?) -> NowPlaying? {
        guard let pointer else { return nil }
        final class Result: @unchecked Sendable { var track: NowPlaying? }
        let result = Result(), done = DispatchSemaphore(value: 0)
        unsafeBitCast(pointer, to: Read.self)(.global(qos: .utility)) { info in
            result.track = parse(info)
            done.signal()
        }
        return done.wait(timeout: .now() + 0.35) == .success ? result.track : nil
    }
    static func current() -> NowPlaying? { read(symbol("MRMediaRemoteGetNowPlayingInfo")) }

    static func control(_ action: String) {
        if let code = ["playpause": UInt32(2), "next track": 4, "previous track": 5][action],
           let ptr = symbol("MRMediaRemoteSendCommand") { _ = unsafeBitCast(ptr, to: Send.self)(code, nil) }
    }
    static func seek(_ seconds: Double) {
        if seconds.isFinite, seconds >= 0, let ptr = symbol("MRMediaRemoteSetElapsedTime") {
            _ = unsafeBitCast(ptr, to: Seek.self)(seconds)
        }
    }

    static func selfTest() {
        selfTestRan()
        let local = NowPlaying(parsing: ["playing","A","B","","60","0","id",""].joined(separator: NowPlaying.separator), source: .spotify)!
        let remote = parse(["kMRMediaRemoteNowPlayingInfoTitle":"Radio", "kMRMediaRemoteNowPlayingInfoPlaybackRate":1,
                            "kMRMediaRemoteNowPlayingInfoDuration":Double.infinity])!
        precondition(remote.isPlaying && remote.duration == 0 && remote.source == .systemWide)
        precondition(parse(nil) == nil && parse([:]) == nil && read(nil) == nil)
        precondition(choose(local, remote: nil) == local && choose(local, remote: remote) == local)
        var paused = local; paused.isPlaying = false
        precondition(choose(paused, remote: remote) == remote && choose(nil, remote: remote) == remote)
    }
}
