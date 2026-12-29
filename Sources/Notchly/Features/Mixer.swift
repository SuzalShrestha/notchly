import CoreAudio
import SwiftUI
import MixIO

struct MixChannel: Identifiable, Equatable {
    let id: AudioObjectID
    let name: String
    var gain: Float = 1
    static func clamp(_ x: Float) -> Float { x.isFinite ? min(1,max(0,x)) : 1 }
}

@available(macOS 14.2, *)
private final class MixRoute {
    private var tap: AudioObjectID = 0
    private var device: AudioObjectID = 0
    private var proc: AudioDeviceIOProcID?
    private var level: OpaquePointer?
    func set(_ gain: Float) { if let level { mixSet(level, gain) } }

    init?(_ process: AudioObjectID, output: AudioObjectID, gain: Float) {
        // Do not include a physical microphone in the aggregate. Only output-only hardware is supported.
        var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeInput, mElement: 0)
        var bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(output,&streams,0,nil,&bytes) == noErr, bytes == 0,
              let uid = Self.read(output,kAudioDevicePropertyDeviceUID,Unmanaged<CFString>?.none)?.takeRetainedValue() as String?,
              let level = mixCreate(gain) else { return nil }
        self.level = level
        let description = CATapDescription(stereoMixdownOfProcesses: [process])
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        guard AudioHardwareCreateProcessTap(description,&tap) == noErr else { return nil }
        let format = Self.read(tap,kAudioTapPropertyFormat,AudioStreamBasicDescription())
        guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32, format.mChannelsPerFrame == 2 else { return nil }
        let config: [String:Any] = [
            kAudioAggregateDeviceNameKey: "Notchly Mixer", kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceMainSubDeviceKey: uid,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]]
        ]
        guard AudioHardwareCreateAggregateDevice(config as CFDictionary,&device) == noErr,
              AudioDeviceCreateIOProcID(device,mixCallback(),UnsafeMutableRawPointer(level),&proc) == noErr,
              AudioDeviceStart(device,proc) == noErr else { return nil }
    }

    deinit {
        if let proc { AudioDeviceStop(device,proc); AudioDeviceDestroyIOProcID(device,proc) }
        if device != 0 { AudioHardwareDestroyAggregateDevice(device) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        if let level { mixFree(level) }
    }

    static func read<T>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> T {
        var a = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var size = UInt32(MemoryLayout<T>.size), value = initial
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(id,&a,0,nil,&size,$0) }
        return status == noErr ? value : initial
    }

    static func channels(keeping routed: [MixChannel]) -> [MixChannel]? {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var bytes: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system,&a,0,nil,&bytes) == noErr else { return nil }
        guard bytes > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(bytes)/4)
        guard AudioObjectGetPropertyData(system,&a,0,nil,&bytes,&ids) == noErr else { return nil }
        return ids.prefix(Int(bytes)/4).compactMap { id in
            if let existing = routed.first(where: { $0.id == id }) { return existing }
            let pid = read(id,kAudioProcessPropertyPID,pid_t(0))
            guard pid > 0, pid != getpid(), read(id,kAudioProcessPropertyIsRunningOutput,UInt32(0)) != 0,
                  let name = NSRunningApplication(processIdentifier: pid)?.localizedName else { return nil }
            return MixChannel(id:id,name:name)
        }.sorted { $0.name < $1.name }
    }
}

@MainActor @Observable
final class Mixer {
    static let shared = Mixer()
    private(set) var enabled = false
    private(set) var channels: [MixChannel] = []
    var issue: String?
    @ObservationIgnored private var routes: [AudioObjectID:AnyObject] = [:]
    @ObservationIgnored private var timer: Timer?
    private var output: AudioObjectID = 0
    func update(_ on: Bool) {
        timer?.invalidate(); timer = nil
        routes.removeAll(); channels = []; issue = nil; enabled = false
        guard on, AppPaths.layout.isRelease else { return }
        guard #available(macOS 14.2, *) else { issue = "Requires macOS 14.2 or later."; return }
        enabled = true
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
            MainActor.assumeIsolated { Mixer.shared.refresh() }
        }
    }
    static func merge(_ old: [MixChannel], _ fresh: [MixChannel]?) -> [MixChannel] {
        // A failed property read is not evidence that all players have stopped.
        guard let fresh else { return old }
        return fresh.map { item in old.first { $0.id == item.id && $0.name == item.name } ?? item }
    }
    func outputChanged() {
        guard enabled, output != VolumeService.shared.currentOutput else { return }
        routes.removeAll()
        channels = []
        refresh()
    }
    private func refresh() {
        guard enabled, #available(macOS 14.2, *) else { return }
        let current = VolumeService.shared.currentOutput
        if current != output { output = current; routes.removeAll(); channels = [] }
        channels = Self.merge(channels, MixRoute.channels(keeping: channels.filter { routes[$0.id] != nil }))
        routes = routes.filter { pair in channels.contains { $0.id == pair.key && $0.gain < 1 } }
    }
    func change(_ id: AudioObjectID, _ value: Float) {
        guard enabled, AppPaths.layout.isRelease, #available(macOS 14.2, *),
              let i = channels.firstIndex(where: { $0.id == id }) else { return }
        guard output == VolumeService.shared.currentOutput else { outputChanged(); return }
        let gain = MixChannel.clamp(value)
        issue = nil
        if gain == 1 { routes[id] = nil }
        else if let route = routes[id] as? MixRoute { route.set(gain) }
        else {
            guard let route = MixRoute(id,output:output,gain:gain) else {
                issue = "Cannot mix this output. Check Audio Capture in Privacy & Security and choose an output-only device."
                return
            }
            routes[id] = route
        }
        channels[i].gain = gain
    }
    static func selfTest() {
        selfTestRan()
        precondition(!shared.enabled && shared.routes.isEmpty)
        let song = MixChannel(id:1,name:"Music",gain:0.2)
        precondition(merge([song],[MixChannel(id:1,name:"Music")]) == [song])
        precondition(merge([song],nil) == [song])
        precondition(merge([song],[]).isEmpty && merge([song],[MixChannel(id:1,name:"Other")])[0].gain == 1)
        precondition(MixChannel.clamp(-1) == 0 && MixChannel.clamp(.nan) == 1 && MixChannel.clamp(3) == 1)
    }
}

struct MixerPanel: View {
    var preview: [MixChannel]? = nil
    var body: some View {
        let mixer = Mixer.shared
        let rows = preview ?? mixer.channels
        VStack(alignment: .leading, spacing: Space.s) {
            WidgetHeader(symbol: "slider.horizontal.3", title: "App volume", trailing: "100% restores normal audio")
            if let error = mixer.issue { Text(error).font(Theme.caption).foregroundStyle(Theme.warning) }
            if rows.isEmpty { Text("Play audio in an app to adjust its volume.").font(Theme.caption).foregroundStyle(Theme.secondaryText) }
            ScrollView {
                ForEach(rows) { channel in
                    HStack {
                        Text(channel.name).lineLimit(1).frame(width: 150,alignment: .leading)
                        Slider(value: Binding(get: { channel.gain }, set: { mixer.change(channel.id,$0) }), in: 0...1)
                            .accessibilityLabel(channel.name + " volume")
                        Text("\(Int(channel.gain*100))%").monospacedDigit().frame(width: 48)
                    }.font(Theme.title(12))
                }
            }
        }.padding(Space.m).foregroundStyle(.white).background(Theme.card, in: RoundedRectangle(cornerRadius: Radius.card))
    }
}
