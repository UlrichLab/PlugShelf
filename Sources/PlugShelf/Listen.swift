import AVFoundation
import CoreAudio
import Foundation

/// Lets PlugShelf hear a song: what Ableton Live, a video in the window or the whole Mac plays (macOS 14.2 and later), an input of the
/// sound card, or an audio file.
/// The sound only runs through `Measure`; nothing is written to disk.
final class Listen {
    enum State: String { case idle, waiting, running, done, error }
    static let longest = 3600.0 * 2, quietEnd = 6.0

    private let lock = NSLock(), work = DispatchQueue(label: "plugshelf.listen", qos: .userInitiated), io = DispatchQueue(label: "plugshelf.listen.io", qos: .userInteractive)
    // under the lock
    private var state = State.idle, message = "", name = "", total = 0.0, run = 0, heard = 0.0, silence = 0.0, zeros = true, held = false, still = 0.0, ready = false
    private var kind = ""
    // on `work`
    private var measure: Measure?, finished: [String: Any]?, player: AVAudioPlayer?
    // on `io`
    private var device = AudioObjectID(0), proc: AudioDeviceIOProcID?, tap = AudioObjectID(0), aggregate = AudioObjectID(0)

    // MARK: Core Audio, small helpers

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ e: UInt32 = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: e)
    }
    private static func list(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress) -> [AudioObjectID] {
        var a = a, size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var out = [AudioObjectID](repeating: 0, count: Int(size) / 4)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &out) == noErr else { return [] }
        return Array(out.prefix(Int(size) / 4))
    }
    private static func text(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress) -> String? {
        var a = a, size = UInt32(MemoryLayout<CFString?>.size), s: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &s) == noErr else { return nil }
        return s?.takeRetainedValue() as String?
    }
    private static func number(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> UInt32 {
        var a = address(s), size = UInt32(4), v = UInt32(0)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : 0
    }
    private static func rate(_ id: AudioObjectID) -> Double {
        var a = address(kAudioDevicePropertyNominalSampleRate), size = UInt32(8), v = 0.0
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr && v >= 8000 ? v : 48000
    }
    private static func inputChannels(_ id: AudioObjectID) -> Int {
        var a = address(kAudioDevicePropertyStreamConfiguration, kAudioDevicePropertyScopeInput), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16); defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, raw) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self)).reduce(0) { $0 + Int($1.mNumberChannels) }
    }
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    // MARK: what there is to listen to

    /// The channel names of the driver, and the pair to start with: the monitor mix (MON L / MON R) when there is one.
    static func firstPair(_ names: [String]) -> Int { names.indices.first { $0 + 1 < names.count && names[$0].uppercased() == "MON L" && names[$0 + 1].uppercased() == "MON R" } ?? 0 }

    private static func live() -> [AudioObjectID] {
        guard #available(macOS 14.2, *) else { return [] }
        return list(system, address(kAudioHardwarePropertyProcessObjectList)).filter { (text($0, address(kAudioProcessPropertyBundleID)) ?? "").lowercased().hasPrefix("com.ableton.live") }
    }
    func sources() -> [String: Any] {
        var able = false
        if #available(macOS 14.2, *) { able = true }
        let l = Listen.live(), main = Listen.number(Listen.system, kAudioHardwarePropertyDefaultInputDevice)
        let inputs = Listen.list(Listen.system, Listen.address(kAudioHardwarePropertyDevices)).compactMap { id -> [String: Any]? in
            let n = Listen.inputChannels(id)
            guard n > 0, let uid = Listen.text(id, Listen.address(kAudioDevicePropertyDeviceUID)), !uid.hasPrefix(Listen.mark) else { return nil }
            let names = (0..<n).map { i -> String in
                let t = Listen.text(id, Listen.address(kAudioObjectPropertyElementName, kAudioDevicePropertyScopeInput, UInt32(i + 1))) ?? ""
                return t.isEmpty ? "\(i + 1)" : t
            }
            return ["uid": uid, "name": Listen.text(id, Listen.address(kAudioObjectPropertyName)) ?? "Input", "channels": names, "pair": Listen.firstPair(names), "main": id == main]
        }
        return ["live": ["able": able, "open": !l.isEmpty, "playing": l.contains { Listen.number($0, kAudioProcessPropertyIsRunningOutput) != 0 }], "inputs": inputs]
    }

    // MARK: start and stop

    private static let mark = "plugshelf-listen-"
    private func begin(_ kind: String, _ name: String, _ state: State, held: Bool = false) -> Int {
        work.async { self.player?.stop(); self.player = nil }
        lock.lock(); defer { lock.unlock() }
        run += 1; self.kind = kind; self.name = name; self.state = state; message = ""; total = 0; heard = 0; silence = 0; zeros = true; self.held = held; still = 0; ready = false
        return run
    }
    private func fail(_ n: Int, _ why: String) {
        lock.lock(); if n == run { state = .error; message = why }; lock.unlock()
        io.async { [weak self] in self?.close() }
    }
    private func current(_ n: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return n == run && (state == .waiting || state == .running) }

    /// The sound card: two neighbouring channels of an input.
    func startInput(uid: String, pair: Int) {
        let id = Listen.list(Listen.system, Listen.address(kAudioHardwarePropertyDevices)).first { Listen.text($0, Listen.address(kAudioDevicePropertyDeviceUID)) == uid }
        let n = begin("input", id.flatMap { Listen.text($0, Listen.address(kAudioObjectPropertyName)) } ?? "Input", .waiting)
        guard let id else { return fail(n, "This input is no longer connected.") }
        let go = { [weak self] in
            guard let self else { return }
            self.io.async {
                self.close()
                guard self.current(n) else { return }
                let r = Listen.rate(id)
                self.work.async { self.measure = Measure(rate: r); self.finished = nil }
                if !self.open(id, n, { all in let a = min(max(0, pair), max(0, all.count - 1)); return (all[a], all[min(a + 1, all.count - 1)]) }) { self.fail(n, "macOS could not open this input. Is another app using it alone?") }
            }
        }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: go()
        case .notDetermined: AVCaptureDevice.requestAccess(for: .audio) { [weak self] ok in ok ? go() : self?.fail(n, Listen.noMic) }
        default: fail(n, Listen.noMic)
        }
    }
    private static let noMic = "macOS does not let PlugShelf listen to inputs. Allow it in System Settings › Privacy & Security › Microphone."
    private static let noTap = "No sound arrives. Is it playing? If it is, allow PlugShelf in System Settings › Privacy & Security › Screen & System Audio Recording, then start again."

    /// What Live plays, read from its own output device without changing how it sounds.
    func startLive() {
        let n = begin("live", "Ableton Live", .waiting)
        guard #available(macOS 14.2, *) else { return fail(n, "Listening to Live directly needs macOS 14.2 or later. Use an input of the sound card or an audio file.") }
        let live = Listen.live()
        guard !live.isEmpty else { return fail(n, "Live is not running, or has not played anything yet. Open Live, press play once, then start again.") }
        connect(n, live, "Live")
    }
    /// Everything the Mac plays, whichever app it comes from.
    func startMac() {
        let n = begin("mac", "This Mac", .waiting)
        guard #available(macOS 14.2, *) else { return fail(n, Listen.tooOld) }
        connect(n, nil, "the Mac")
    }
    /// The video in PlugShelf's own window. Its sound comes from a helper process of WebKit, which appears with the first sound.
    /// Nothing is measured before `hold(false)`: the page first makes sure that sound arrives, then plays from the beginning.
    /// `mute`: nothing comes out of the speakers as long as PlugShelf listens; the measurement hears it in full.
    func startWeb(_ title: String, mute: Bool = false) {
        let n = begin("web", title.isEmpty ? "Video" : title, .waiting, held: true)
        guard #available(macOS 14.2, *) else { return fail(n, Listen.tooOld) }
        func look(_ left: Int) {
            guard current(n) else { return }
            let own = Listen.own()
            if !own.isEmpty { return connect(n, own, "the video", mute: mute) }
            if left == 0 { return fail(n, "The video’s sound was not found. Start it again, or choose “Everything this Mac plays” and play it in your browser.") }
            io.asyncAfter(deadline: .now() + 0.25) { look(left - 1) }
        }
        io.async { look(24) }
    }
    /// While held, sound is heard but not measured (the video is paused, loading or being checked).
    func hold(_ on: Bool, from start: Bool = false) {
        work.async { [self] in
            lock.lock(); held = on; still = 0; silence = 0
            if start, state == .waiting { heard = 0 }
            lock.unlock()
        }
    }
    private static let tooOld = "Listening to what the Mac plays needs macOS 14.2 or later. Use an input of the sound card or an audio file."
    /// The WebKit processes that play for this app's window; other apps (Safari, Mail …) have their own.
    private static func own() -> [AudioObjectID] {
        guard #available(macOS 14.2, *) else { return [] }
        typealias Responsible = @convention(c) (pid_t) -> pid_t
        let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid").map { unsafeBitCast($0, to: Responsible.self) }, me = getpid(), mine = f.map { $0(me) }
        return list(system, address(kAudioHardwarePropertyProcessObjectList)).filter {
            let pid = pid_t(bitPattern: number($0, kAudioProcessPropertyPID))
            guard (text($0, address(kAudioProcessPropertyBundleID)) ?? "").hasPrefix("com.apple.WebKit") else { return false }
            return f.map { let r = $0(pid); return r == me || r == mine } ?? (number($0, kAudioProcessPropertyIsRunningOutput) != 0)
        }
    }

    /// Reads along with some processes, or with all of them (nil).
    @available(macOS 14.2, *)
    private func connect(_ n: Int, _ from: [AudioObjectID]?, _ who: String, mute: Bool = false) {
        io.async { [self] in
            close()
            guard current(n) else { return }
            // the output device the sound goes to; a mixdown to stereo would lower the level on interfaces with many outputs
            let out = from.flatMap { $0.lazy.compactMap { Listen.list($0, Listen.address(kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput)).first }.first } ?? Listen.number(Listen.system, kAudioHardwarePropertyDefaultOutputDevice)
            guard let uid = Listen.text(out, Listen.address(kAudioDevicePropertyDeviceUID)) else { return fail(n, "There is no output device for \(who). Check the audio settings.") }
            let d = from.map { CATapDescription(processes: $0, deviceUID: uid, stream: 0) } ?? CATapDescription(excludingProcesses: [], deviceUID: uid, stream: 0)
            d.name = "PlugShelf"; d.uuid = UUID(); d.isPrivate = true; d.muteBehavior = mute ? .mutedWhenTapped : .unmuted
            var status = AudioHardwareCreateProcessTap(d, &tap)
            if status != noErr {
                let m = from.map { CATapDescription(stereoMixdownOfProcesses: $0) } ?? CATapDescription(stereoGlobalTapButExcludeProcesses: []); m.name = "PlugShelf"; m.uuid = d.uuid; m.isPrivate = true; m.muteBehavior = d.muteBehavior
                status = AudioHardwareCreateProcessTap(m, &tap)
            }
            guard status == noErr else { return fail(n, "macOS does not let PlugShelf listen to \(who). Allow it in System Settings › Privacy & Security › Screen & System Audio Recording.") }
            let set: [String: Any] = [kAudioAggregateDeviceNameKey: "PlugShelf", kAudioAggregateDeviceUIDKey: Listen.mark + UUID().uuidString, kAudioAggregateDeviceMainSubDeviceKey: uid,
                                      kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
                                      kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
                                      kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: d.uuid.uuidString]]]
            guard AudioHardwareCreateAggregateDevice(set as CFDictionary, &aggregate) == noErr else { return fail(n, "macOS could not connect to the sound of \(who).") }
            var f = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size), a = Listen.address(kAudioTapPropertyFormat)
            let known = AudioObjectGetPropertyData(tap, &a, 0, nil, &size, &f) == noErr
            let channels = known ? max(1, Int(f.mChannelsPerFrame)) : 2, r = Listen.rate(aggregate)
            work.async { self.measure = Measure(rate: r); self.finished = nil }
            // an interface with inputs brings those along, in front of the tap
            if !open(aggregate, n, { all in let i = max(0, all.count - channels); return (all[i], all[min(i + 1, all.count - 1)]) }) { fail(n, "macOS could not connect to the sound of \(who).") } else { lock.lock(); if n == run { ready = true }; lock.unlock() }
        }
    }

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
    private func open(_ id: AudioObjectID, _ n: Int, _ pick: @escaping ([[Float]]) -> ([Float], [Float])) -> Bool {
        device = id
        let ok = AudioDeviceCreateIOProcIDWithBlock(&proc, id, io) { [weak self] _, input, _, _, _ in
            let all = Listen.channels(input)
            guard !all.isEmpty else { return }
            let (l, r) = pick(all)
            guard !l.isEmpty, l.count == r.count else { return }
            self?.work.async { self?.arrive(l, r, n) }
        }
        guard ok == noErr, let proc else { return false }
        return AudioDeviceStart(id, proc) == noErr
    }
    /// On `io`.
    private func close() {
        if let proc { AudioDeviceStop(device, proc); AudioDeviceDestroyIOProcID(device, proc) }
        proc = nil; device = 0
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate); aggregate = 0 }
        if tap != 0 { if #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tap) }; tap = 0 }
    }

    /// On `work`: waits for the first sound, measures, and ends by itself after a while of silence.
    func arrive(_ l: [Float], _ r: [Float], _ n: Int) {
        guard current(n), let m = measure else { return }
        let top = max(l.map(abs).max() ?? 0, r.map(abs).max() ?? 0), t = Double(l.count) / m.rate
        lock.lock()
        heard += t
        if top > 0 { zeros = false }
        if held {
            if zeros && heard > 5 { message = Listen.noTap } else if !zeros { message = "" }
            still += t; let gone = still > 600
            lock.unlock()
            if gone { stop() }
            return
        }
        if state == .waiting {
            if top < 0.001 {                                             // −60 dBFS
                if zeros && kind != "input" && heard > 5 { message = Listen.noTap }
                lock.unlock(); return
            }
            state = .running; message = ""
        }
        silence = top < 0.001 ? silence + t : 0
        let end = (silence > (kind == "web" ? 30 : Listen.quietEnd) && m.seconds > 10) || m.seconds > Listen.longest
        lock.unlock()
        m.feed(l, r)
        if end { finish(n) }
    }
    private func finish(_ n: Int) {
        guard current(n) else { return }
        player?.stop(); player = nil
        finished = measure?.result()
        lock.lock()
        if (measure?.active ?? 0) < 6 { state = .error; message = "Too short: play at least a few seconds of music." } else { state = .done }
        lock.unlock()
        io.async { [weak self] in self?.close() }
    }
    func stop() {
        lock.lock(); let n = run, s = state; if s == .waiting { run += 1; state = .idle; message = "" }; lock.unlock()
        if s == .waiting { io.async { [weak self] in self?.close() } } else { work.async { [weak self] in self?.finish(n) } }
    }

    /// A finished mix: WAV, AIFF, FLAC, MP3, M4A … Read as fast as the Mac can, or played aloud and measured as it is heard.
    func startFile(_ url: URL, aloud: Bool = false, volume: Float = 1) {
        let n = begin("file", url.deletingPathExtension().lastPathComponent, .running)
        io.async { [weak self] in self?.close() }
        work.async { [self] in
            finished = nil; measure = nil; player?.stop(); player = nil
            guard let f = try? AVAudioFile(forReading: url), f.length > 0, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 65536) else { return fail(n, "This file cannot be read as audio.") }
            let m = Measure(rate: f.processingFormat.sampleRate)
            measure = m
            lock.lock(); total = Double(f.length) / m.rate; lock.unlock()
            if aloud, let p = try? AVAudioPlayer(contentsOf: url) { p.volume = volume; if p.play() { player = p } }
            // chunk by chunk, so that the page can show how far it is and Stop works
            func next() {
                guard current(n) else { return }
                var want = b.frameCapacity
                if let p = player, p.isPlaying {                          // as far as it has been heard
                    let due = AVAudioFramePosition(p.currentTime * m.rate) - f.framePosition
                    guard due > 0 else { return work.asyncAfter(deadline: .now() + 0.02) { next() } }
                    want = AVAudioFrameCount(min(due, AVAudioFramePosition(want)))
                }
                do { try f.read(into: b, frameCount: want) } catch { if m.frames == 0 { return fail(n, "This file cannot be read as audio.") }; return finish(n) }
                let c = Int(b.frameLength)
                guard c > 0, let d = b.floatChannelData else { return finish(n) }
                m.feed(Array(UnsafeBufferPointer(start: d[0], count: c)), Array(UnsafeBufferPointer(start: d[b.format.channelCount > 1 ? 1 : 0], count: c)))
                if f.framePosition >= f.length || m.seconds > Listen.longest { return finish(n) }
                work.async { next() }
            }
            next()
        }
    }

    // MARK: for the page

    /// The newest moments after number `after`, for the moving pictures.
    func moments(after: Int, run seen: Int) -> [String: Any] {
        lock.lock(); let s = state, now = run; lock.unlock()
        var o: [String: Any] = ["state": s.rawValue, "run": now]
        if s == .running { work.sync { o["frames"] = measure?.stage.since(seen == now ? after : 0) ?? [] } }
        return o
    }
    func status(from: Int, run seen: Int) -> [String: Any] {
        lock.lock()
        var o: [String: Any] = ["state": state.rawValue, "msg": message, "name": name, "kind": kind, "run": run, "total": total, "ready": ready, "sound": !zeros]
        let s = state, same = seen == run
        lock.unlock()
        if s == .running { work.sync { if let m = measure { o["live"] = m.live(from: same ? from : 0) } } }
        if s == .done { work.sync { if let finished { o["result"] = finished } } }
        return o
    }
}
