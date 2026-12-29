import Foundation
// Read-only capability probe. Never print titles, application IDs or artwork.
let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
guard let lib = dlopen(path, RTLD_LAZY | RTLD_LOCAL) else { print("framework unavailable"); exit(0) }
for name in ["MRMediaRemoteGetNowPlayingInfo", "MRMediaRemoteGetPlaybackQueue", "MRMediaRemoteSendCommand", "MRMediaRemoteSetElapsedTime"] {
    print(name, dlsym(lib, name) != nil)
}
guard let ptr = dlsym(lib, "MRMediaRemoteGetNowPlayingInfo") else { exit(0) }
typealias Read = @convention(c) (DispatchQueue, @escaping @convention(block) (NSDictionary?) -> Void) -> Void
let read = unsafeBitCast(ptr, to: Read.self)
DispatchQueue.main.asyncAfter(deadline: .now() + 3) { print("callback timeout"); exit(0) }
read(.main) { info in
    print("nil payload:", info == nil, "keys:", info?.count ?? 0, "title present:", info?["kMRMediaRemoteNowPlayingInfoTitle"] != nil)
    print("queue-related fields:", (info?.allKeys as? [String] ?? []).filter { $0.lowercased().contains("queue") })
    exit(0)
}
dispatchMain()
