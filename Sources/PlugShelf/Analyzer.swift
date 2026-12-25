import Accelerate
import CoreAudio
import Foundation
import Metal

/// Listens to Live's output all the time and keeps the curves and levels of the analyzer window up to date. It connects by itself:
/// when Live is opened, closed, or changes its sound card. In a pause nothing is calculated.
final class Analyzer {
    enum Source: String { case live, mac }
    enum State: Equatable { case off, closed, waiting, playing, quiet, trouble(String) }
    struct Levels { var peak: [Float] = [0, 0], held: [Float] = [0, 0], rms: [Double] = [0, 0], truePeak: Float = 0, momentary = -70.0, short = -70.0, integrated: Double?, range: Double?, correlation = 0.0 }
    static let points = 1024

    let curves = Curves()
    /// Called on any thread when sound arrives after a pause, or the state changes.
    var changed: (() -> Void)?
    private let io = DispatchQueue(label: "plugshelf.analyzer.io", qos: .userInteractive), care = DispatchQueue(label: "plugshelf.analyzer.care", qos: .utility), work = DispatchQueue(label: "plugshelf.analyzer", qos: .userInteractive)
    private lazy var wire = Wire(queue: io)
    private let lock = NSLock()
    // under the lock
    private var _state = State.off, _levels = Levels(), scope = [SIMD2<Float>](repeating: .zero, count: Analyzer.points), at = 0, arrived = Date.distantPast, _autoClear = true, _detail = FilterBank.Detail.high
    // on `care`: asking Live takes a moment, and the sound must not wait for it
    private var source = Source.live, processes: [AudioObjectID]?, output = AudioObjectID(0), speed = 0.0, watch: DispatchSourceTimer?
    // on `work`
    private var bank: FilterBank?, loud: Loudness?
    private var detail = FilterBank.Detail.high { didSet { lock.lock(); _detail = detail; lock.unlock() } }
    private var rate = 0.0, waiting: [Float] = [], silence = 100.0
    static let sleep = 3.0

    var detailNow: FilterBank.Detail { lock.lock(); defer { lock.unlock() }; return _detail }
    var state: State { lock.lock(); defer { lock.unlock() }; return _state }
    var levels: Levels { lock.lock(); defer { lock.unlock() }; return _levels }
    var autoClear: Bool { get { lock.lock(); defer { lock.unlock() }; return _autoClear } set { lock.lock(); _autoClear = newValue; lock.unlock() } }
    /// The last moments, left and right, oldest first.
    var trace: [SIMD2<Float>] { lock.lock(); defer { lock.unlock() }; return Array(scope[at...] + scope[..<at]) }
    private func set(_ s: State) { lock.lock(); let new = s != _state; _state = s; lock.unlock(); if new { changed?() } }

    func start(_ s: Source) {
        care.async { [self] in
            source = s; disconnect(); look()
            guard watch == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: care)
            t.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(300)); t.setEventHandler { [weak self] in self?.look() }; t.resume(); watch = t
        }
    }
    func stop() { care.async { [self] in watch?.cancel(); watch = nil; disconnect(); set(.off) } }
    func clear() { curves.clear(); work.async { [self] in loud?.clear(); lock.lock(); _levels.integrated = nil; _levels.range = nil; _levels.truePeak = 0; _levels.held = [0, 0]; lock.unlock() } }
    func use(_ d: FilterBank.Detail) { work.async { [self] in guard d != detail else { return }; detail = d; if rate > 0 { begin(rate) } } }
    /// Sound from somewhere else than Core Audio, for the tests.
    func feed(rate r: Double, _ l: [Float], _ rr: [Float]) { work.sync { if r != rate { begin(r) }; take(l, rr) } }

    // MARK: the connection

    private func disconnect() { wire.close(); processes = nil; output = 0 }
    /// With two versions of Live open it is the one PlugShelf loads its plugins into.
    private func mine(_ all: [AudioObjectID]) -> [AudioObjectID] {
        guard #available(macOS 14.2, *), all.count > 1 else { return all }
        if let p = Ableton.send(["op": "ping"], timeout: 0.5)["pid"] as? Int { let l = all.filter { Listen.number($0, kAudioProcessPropertyPID) == UInt32(p) }; if !l.isEmpty { return l } }
        // busy with loading: stay with the one it was
        return processes.flatMap { p in p.allSatisfy(all.contains) ? p : nil } ?? all
    }
    /// Every two seconds: is it still the same Live on the same sound card, and does sound still arrive?
    private func look() {
        guard #available(macOS 14.2, *) else { return set(.trouble(Listen.tooOld)) }
        let now = source == .live ? mine(Listen.live()) : []
        if source == .live && now.isEmpty { if output != 0 { disconnect() }; return set(.closed) }
        let out = Wire.output(of: source == .live ? now : nil), r = Listen.rate(out)
        lock.lock(); let late = arrived.timeIntervalSinceNow < -4; lock.unlock()
        if output == out && processes == now && speed == r && !late { return }
        disconnect()
        lock.lock(); arrived = Date(); lock.unlock()
        do {
            try wire.open(processes: source == .live ? now : nil, ready: { r in work.sync { if r != self.rate { self.begin(r) } } }) { [weak self] l, r in self?.work.async { self?.take(l, r) } }
            output = out; processes = now; speed = r
            if state != .playing { set(.waiting) }
        } catch Wire.Trouble.notAllowed {
            wire.close(); set(.trouble("macOS does not let PlugShelf listen. Allow it in System Settings › Privacy & Security › Screen & System Audio Recording."))
        } catch { wire.close(); set(.trouble("macOS could not connect to the sound output. Trying again …")) }
    }

    // MARK: sound, on `work`

    private func begin(_ r: Double) {
        rate = r; waiting = []; loud = Loudness(rate: r); bank = FilterBank(rate: r, detail: detail); curves.clear()
        if bank == nil { set(.trouble("This Mac has no graphics chip that can run the analyzer.")) }
    }
    private func take(_ a: [Float], _ b: [Float]) {
        guard let bank, let loud, !a.isEmpty else { return }
        let l = a.allSatisfy(\.isFinite) ? a : a.map { $0.isFinite ? $0 : 0 }, r = b.allSatisfy(\.isFinite) ? b : b.map { $0.isFinite ? $0 : 0 }
        let top = max(vDSP.maximumMagnitude(l), vDSP.maximumMagnitude(r)), dt = Double(l.count) / rate, sound = top > 0.0001                // −80 dBFS
        let slept = silence > Analyzer.sleep
        silence = sound ? 0 : silence + dt
        lock.lock(); arrived = Date(); let auto = _autoClear; lock.unlock()
        if !sound && slept { if state == .playing { set(.quiet) }; return }
        if sound && slept && auto { curves.clear(); loud.clear() }
        loud.feed(l, r)
        lock.lock()
        for i in l.indices { scope[at] = SIMD2(l[i], r[i]); at = (at + 1) % Analyzer.points }
        _levels = Levels(peak: loud.peak, held: loud.held, rms: loud.rms, truePeak: loud.truePeak, momentary: loud.momentary, short: loud.short, integrated: loud.integrated, range: loud.range, correlation: loud.correlation)
        lock.unlock()
        if sound { set(.playing) }
        waiting.reserveCapacity(waiting.count + 2 * l.count)
        for i in l.indices { waiting.append(l[i]); waiting.append(r[i]) }
        // about 90 times a second, however big the pieces of the sound card are
        let part = min(FilterBank.longest, Int(rate / 90)), count = silence < 0.4
        var i = 0
        while waiting.count / 2 - i >= part {
            waiting.withUnsafeBufferPointer { p in _ = bank.feed(p.baseAddress! + 2 * i, part) { [curves, rate] o, n in curves.take(o, seconds: Double(n) / rate, count: count) } }
            i += part
        }
        waiting.removeFirst(2 * i)
    }
}
