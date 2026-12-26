import Accelerate
import Foundation

/// One signal on its way through the filters: Live's master, or one of its tracks. `begin`, `take` and `clear` belong on one queue; the rest can be read from anywhere.
final class Strand {
    enum Heard { case sound, quiet, asleep, broken }
    static let sleep = 3.0, points = 4096
    let curves = Curves()
    private let lock = NSLock()
    private var _levels = Analyzer.Levels(), scope = [SIMD2<Float>](repeating: .zero, count: Strand.points), at = 0
    private var bank: FilterBank?, loud: Loudness?, waiting: [Float] = [], silence = 100.0, blocks = -1, rested = true
    private(set) var rate = 0.0
    /// Nothing has come for a while; the next sound is a new start.
    var asleep: Bool { silence > Strand.sleep }

    var levels: Analyzer.Levels { lock.lock(); defer { lock.unlock() }; return _levels }
    /// The last moments, left and right, oldest first.
    var trace: [SIMD2<Float>] { lock.lock(); defer { lock.unlock() }; return Array(scope[at...] + scope[..<at]) }

    @discardableResult
    func begin(_ r: Double, _ d: FilterBank.Detail) -> Bool {
        rate = r; waiting = []; loud = Loudness(rate: r); blocks = -1; bank = FilterBank(rate: r, detail: d); curves.clear()
        return bank != nil
    }
    func clear() { curves.clear(); loud?.clear(); blocks = -1; lock.lock(); _levels = Analyzer.Levels(); lock.unlock() }

    /// A pause: what shows this moment is empty. What has been measured stays: Energy, Hold, true peak, integrated, range.
    private func rest() {
        curves.rest(); loud?.rest()
        lock.lock(); defer { lock.unlock() }
        for i in scope.indices { scope[i] = .zero }
        if let loud { moment(loud) }
    }
    /// Under the lock.
    private func moment(_ loud: Loudness) {
        _levels.peak = loud.peak; _levels.held = loud.held; _levels.rms = loud.rms; _levels.crest = loud.crest; _levels.truePeak = loud.truePeak; _levels.tops = loud.tops; _levels.momentary = loud.momentary; _levels.short = loud.short; _levels.correlation = loud.correlation; _levels.balance = loud.balance; _levels.ways = loud.ways
    }

    /// `fresh`: a new start after a pause is a new measurement. In a pause nothing is calculated.
    func take(_ a: [Float], _ b: [Float], fresh: Bool) -> Heard {
        guard let bank, let loud else { return .broken }
        guard !a.isEmpty else { return .asleep }
        let l = a.allSatisfy(\.isFinite) ? a : a.map { $0.isFinite ? $0 : 0 }, r = b.allSatisfy(\.isFinite) ? b : b.map { $0.isFinite ? $0 : 0 }
        let top = max(vDSP.maximumMagnitude(l), vDSP.maximumMagnitude(r)), dt = Double(l.count) / rate, sound = top > 0.0001                // −80 dBFS
        let slept = silence > Strand.sleep
        silence = sound ? 0 : silence + dt
        if !sound && slept {
            // the graphics chip may still have been busy with the last moments, so a little later everything that moves goes to zero
            if !rested, silence > Strand.sleep + 0.15 { rested = true; rest() }
            return .asleep
        }
        rested = false
        if sound && slept && fresh { curves.clear(); loud.clear() }
        loud.feed(l, r)
        lock.lock()
        for i in l.indices { scope[at] = SIMD2(l[i], r[i]); at = (at + 1) % Strand.points }
        moment(loud)
        if loud.blocks != blocks {                                       // ten times a second
            blocks = loud.blocks
            _levels.integrated = loud.integrated; _levels.span = loud.span
            _levels.moments = loud.spread(short: false); _levels.shorts = loud.spread(short: true)
        }
        lock.unlock()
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
        return sound ? .sound : .quiet
    }
}
