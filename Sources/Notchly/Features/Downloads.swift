import SwiftUI

struct DownloadScan {
    var previous: [String: Int64] = [:]
    var growth: [String: Date] = [:]
    static func sizes(in folder: URL) throws -> [String: Int64] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey]
        var items: [String: Int64] = [:]
        for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) {
            guard let v = try? url.resourceValues(forKeys: keys), v.isSymbolicLink != true else { continue }
            if v.isRegularFile == true { items[url.lastPathComponent] = Int64(v.fileSize ?? 0) }
            else if url.pathExtension == "download", v.isDirectory == true {
                items[url.lastPathComponent] = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys)))?.reduce(Int64(0)) {
                    let f = try? $1.resourceValues(forKeys: keys)
                    return $0 + (f?.isRegularFile == true && f?.isSymbolicLink != true ? Int64(f?.fileSize ?? 0) : 0)
                } ?? 0
            }
        }
        return items
    }

    mutating func update(_ sizes: [String: Int64], at now: Date) -> [Int64] {
        growth = growth.filter { sizes[$0.key] != nil && now.timeIntervalSince($0.value) < 15 }
        for (name, size) in sizes {
            if let last = previous[name] {
                if size > last { growth[name] = now }
            } else if ["download","crdownload","part"].contains((name as NSString).pathExtension.lowercased()) {
                growth[name] = now
            }
        }
        previous = sizes
        return growth.keys.compactMap { sizes[$0] }
    }
}

@MainActor @Observable
final class Downloads {
    static let shared = Downloads()
    private(set) var enabled = false
    var issue: String?
    @ObservationIgnored private var job: Task<Void, Never>?

    func update(_ on: Bool) {
        job?.cancel()
        enabled = on && AppPaths.layout.isRelease
        issue = nil
        let center = LiveActivityCenter.shared
        center.remove(.fileDownloading)
        guard enabled else { return }
        let folder = AppPaths.home.appendingPathComponent("Downloads")
        job = Task {
            var scan = DownloadScan()
            while !Task.isCancelled {
                let sizes = await Task.detached(priority: .utility) { try? DownloadScan.sizes(in: folder) }.value
                guard !Task.isCancelled else { return }
                guard let sizes else {
                    enabled = false
                    issue = "Allow Downloads in Privacy & Security → Files & Folders, then try again."
                    center.remove(.fileDownloading)
                    return
                }
                let active = scan.update(sizes, at: Date())
                if active.isEmpty { if center.activities[.fileDownloading] != nil { center.remove(.fileDownloading) } }
                else { center.show(Self.activity(active)) }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    static func activity(_ sizes: [Int64]) -> LiveActivity {
        let total = ByteCountFormatter.string(fromByteCount: sizes.reduce(0,+), countStyle: .file)
        return LiveActivity(kind: .fileDownloading, priority: 38, leadingWidth: 42, trailingWidth: 78,
            leading: AnyView(Label("\(sizes.count)", systemImage: "arrow.down.circle.fill").font(Theme.caption).foregroundStyle(Theme.green)
                .accessibilityLabel("\(sizes.count) downloads")),
            trailing: AnyView(Text(total).font(Theme.caption).monospacedDigit().foregroundStyle(.white).accessibilityLabel("\(total) received")))
    }

    static func selfTest() {
        selfTestRan()
        precondition(!shared.enabled)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for name in ["a.part","b.crdownload","c.download","normal"] { try! Data([1]).write(to: dir.appendingPathComponent(name)) }
        var scan = DownloadScan()
        let t = Date()
        precondition(scan.update(try! DownloadScan.sizes(in: dir), at: t).count == 3)
        try! Data([1,2]).write(to: dir.appendingPathComponent("normal"))
        precondition(scan.update(try! DownloadScan.sizes(in: dir), at: t).count == 4)
        precondition(scan.update(try! DownloadScan.sizes(in: dir), at: t.addingTimeInterval(16)).isEmpty)
        precondition(scan.update([:], at: t).isEmpty)
    }
}
