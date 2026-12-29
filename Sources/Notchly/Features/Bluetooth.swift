import CoreBluetooth
import SwiftUI

/// AirPods and other Bluetooth devices: a live activity when one connects, with its battery levels when macOS reports
/// them. Opt-in (Settings › Live Activities). Uses the public system_profiler report, polled every 30 s on a
/// background queue only while the setting is on; nothing is read while it is off.
struct BluetoothDevice: Equatable {
    var name: String
    var kind: String
    /// Percent per part ("Left", "Right", "Case", or "" for a single battery).
    var batteries: [(part: String, percent: Int)]

    static func == (a: Self, b: Self) -> Bool { a.name == b.name && a.batteries.map(\.percent) == b.batteries.map(\.percent) }

    var symbol: String {
        let k = kind.lowercased(), n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if k.contains("headset") || k.contains("headphones") { return "headphones" }
        if k.contains("keyboard") { return "keyboard" }
        if k.contains("mouse") || k.contains("trackpad") { return "computermouse" }
        return "dot.radiowaves.left.and.right"
    }

    /// The lowest battery, for the closed-notch wing.
    var lowest: Int? { batteries.map(\.percent).min() }

    /// Connected devices from `system_profiler SPBluetoothDataType -json`.
    static func parse(_ data: Data) -> [BluetoothDevice] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        var out: [BluetoothDevice] = []
        for c in controllers {
            for entry in c["device_connected"] as? [[String: Any]] ?? [] {
                for (name, value) in entry {
                    guard let info = value as? [String: Any] else { continue }
                    var b: [(String, Int)] = []
                    for (key, part) in [("device_batteryLevelLeft", "Left"), ("device_batteryLevelRight", "Right"),
                                        ("device_batteryLevelCase", "Case"), ("device_batteryLevelMain", ""), ("device_batteryLevel", "")] {
                        if let s = info[key] as? String, let p = Int(s.filter(\.isNumber)) { b.append((part, p)) }
                    }
                    out.append(BluetoothDevice(name: name, kind: info["device_minorType"] as? String ?? "", batteries: b))
                }
            }
        }
        return out.sorted { $0.name < $1.name }
    }
}

@MainActor @Observable
final class BluetoothMonitor {
    static let shared = BluetoothMonitor()
    private(set) var enabled = false
    private(set) var issue: String?
    private var generation = 0
    private(set) var connected: [BluetoothDevice] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var first = true

    /// Starts or stops polling to match the setting.
    func update(_ on: Bool) {
        guard !on || AppPaths.layout.isRelease else { return }
        issue = nil
        guard on != enabled else { return }
        enabled = on
        generation += 1
        if enabled, timer == nil {
            first = true
            let t = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in MainActor.assumeIsolated { BluetoothMonitor.shared.poll() } }
            t.tolerance = 5
            timer = t
            poll()
        } else if !enabled {
            timer?.invalidate(); timer = nil
            connected = []
            LiveActivityCenter.shared.remove(.bluetooth)
        }
    }

    private func poll() {
        guard enabled else { return }
        guard CBManager.authorization != .denied, CBManager.authorization != .restricted else {
            update(false)
            issue = "Check Bluetooth access in Privacy & Security."
            return
        }
        let ticket = generation
        DispatchQueue.global(qos: .utility).async {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            p.arguments = ["SPBluetoothDataType", "-json", "-detailLevel", "basic"]
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let devices = BluetoothDevice.parse(data)
            Task { @MainActor in if self.enabled && ticket == self.generation { self.apply(devices) } }
        }
    }

    private func apply(_ devices: [BluetoothDevice]) {
        let new = devices.filter { d in !connected.contains { $0.name == d.name } }
        connected = devices
        // The first read only learns what is already connected; later reads announce new connections.
        defer { first = false }
        guard !first, let d = new.first else { return }
        LiveActivityCenter.shared.show(Self.activity(d), duration: 4)
    }

    static func activity(_ d: BluetoothDevice) -> LiveActivity {
        LiveActivity(
            kind: .bluetooth, priority: 55, leadingWidth: 26, trailingWidth: 56,
            leading: AnyView(Image(systemName: d.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                .accessibilityLabel("\(d.name) connected")),
            trailing: AnyView(Text(d.lowest.map { "\($0)%" } ?? "On").font(Theme.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle((d.lowest ?? 100) <= 20 ? Theme.danger : Theme.green))
        )
    }

    static func selfTest() {
        selfTestRan()
        precondition(!shared.enabled)
        let sample = #"{"SPBluetoothDataType":[{"device_connected":[{"Sam's AirPods Pro":{"device_minorType":"Headphones","device_batteryLevelLeft":"80%","device_batteryLevelRight":"76%","device_batteryLevelCase":"40%"}},{"Desk Keyboard":{"device_minorType":"Keyboard","device_batteryLevelMain":"15%"}}],"device_not_connected":[{"Old Speaker":{"device_minorType":"Speaker"}}]}]}"#
        let d = BluetoothDevice.parse(Data(sample.utf8))
        precondition(d.map(\.name) == ["Desk Keyboard", "Sam's AirPods Pro"], "\(d.map(\.name))")
        precondition(d[1].batteries.map(\.percent) == [80, 76, 40] && d[1].lowest == 40 && d[1].symbol == "airpodspro")
        precondition(d[0].lowest == 15 && d[0].symbol == "keyboard")
        precondition(BluetoothDevice.parse(Data("{}".utf8)).isEmpty && BluetoothDevice.parse(Data("x".utf8)).isEmpty)
    }
}
