import CoreAudio
import Foundation

/// One connection to Core Audio: an input of the sound card, or a tap that reads along with what other apps play. Everything on `queue`.
final class Wire {
    enum Trouble: Error { case noOutput, notAllowed, noConnection }
    private let queue: DispatchQueue
    private var device = AudioObjectID(0), proc: AudioDeviceIOProcID?, tap = AudioObjectID(0), aggregate = AudioObjectID(0)
    init(queue: DispatchQueue) { self.queue = queue }

    /// Splits what the driver delivers into single channels.
    static func channels(_ list: UnsafePointer<AudioBufferList>) -> [[Float]] {
        var out: [[Float]] = []
        for b in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list)) {
            let c = Int(b.mNumberChannels)
            guard c > 0 else { continue }
            let n = Int(b.mDataByteSize) / 4 / c
            guard let p = b.mData?.assumingMemoryBound(to: Float.self), n > 0 else { out += [[Float]](repeating: [], count: c); continue }
            for k in 0..<c { out.append([Float](unsafeUninitializedCapacity: n) { d, m in for i in 0..<n { d[i] = p[i * c + k] }; m = n }) }
        }
        return out
    }
    /// The output the processes play through, or the Mac's own one.
    static func output(of from: [AudioObjectID]?) -> AudioObjectID {
        if #available(macOS 14.2, *), let from, let d = from.lazy.compactMap({ Listen.list($0, Listen.address(kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput)).first }).first { return d }
        return Listen.number(Listen.system, kAudioHardwarePropertyDefaultOutputDevice)
    }

    func open(_ id: AudioObjectID, _ pick: @escaping ([[Float]]) -> ([Float], [Float]), _ sound: @escaping ([Float], [Float]) -> Void) -> Bool {
        device = id
        let ok = AudioDeviceCreateIOProcIDWithBlock(&proc, id, queue) { _, input, _, _, _ in
            let all = Wire.channels(input)
            guard !all.isEmpty else { return }
            let (l, r) = pick(all)
            if !l.isEmpty, l.count == r.count { sound(l, r) }
        }
        guard ok == noErr, let proc else { return false }
        return AudioDeviceStart(id, proc) == noErr
    }
    /// Reads along with some processes, or with all of them (nil). `ready` gets the sample rate before the first sound.
    @available(macOS 14.2, *)
    func open(processes from: [AudioObjectID]?, mute: Bool = false, ready: (Double) -> Void, _ sound: @escaping ([Float], [Float]) -> Void) throws {
        // the output device the sound goes to; a mixdown to stereo would lower the level on interfaces with many outputs
        guard let uid = Listen.text(Wire.output(of: from), Listen.address(kAudioDevicePropertyDeviceUID)) else { throw Trouble.noOutput }
        let d = from.map { CATapDescription(processes: $0, deviceUID: uid, stream: 0) } ?? CATapDescription(excludingProcesses: [], deviceUID: uid, stream: 0)
        d.name = "PlugShelf"; d.uuid = UUID(); d.isPrivate = true; d.muteBehavior = mute ? .mutedWhenTapped : .unmuted
        var status = AudioHardwareCreateProcessTap(d, &tap)
        if status != noErr {
            let m = from.map { CATapDescription(stereoMixdownOfProcesses: $0) } ?? CATapDescription(stereoGlobalTapButExcludeProcesses: []); m.name = "PlugShelf"; m.uuid = d.uuid; m.isPrivate = true; m.muteBehavior = d.muteBehavior
            status = AudioHardwareCreateProcessTap(m, &tap)
        }
        guard status == noErr else { throw Trouble.notAllowed }
        let set: [String: Any] = [kAudioAggregateDeviceNameKey: "PlugShelf", kAudioAggregateDeviceUIDKey: Listen.mark + UUID().uuidString, kAudioAggregateDeviceMainSubDeviceKey: uid,
                                  kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
                                  kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
                                  kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: d.uuid.uuidString]]]
        guard AudioHardwareCreateAggregateDevice(set as CFDictionary, &aggregate) == noErr else { throw Trouble.noConnection }
        var f = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size), a = Listen.address(kAudioTapPropertyFormat)
        let known = AudioObjectGetPropertyData(tap, &a, 0, nil, &size, &f) == noErr
        let channels = known ? max(1, Int(f.mChannelsPerFrame)) : 2
        ready(Listen.rate(aggregate))
        // an interface with inputs brings those along, in front of the tap
        guard open(aggregate, { all in let i = max(0, all.count - channels); return (all[i], all[min(i + 1, all.count - 1)]) }, sound) else { throw Trouble.noConnection }
    }
    func close() {
        if let proc { AudioDeviceStop(device, proc); AudioDeviceDestroyIOProcID(device, proc) }
        proc = nil; device = 0
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate); aggregate = 0 }
        if tap != 0 { if #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tap) }; tap = 0 }
    }
}
