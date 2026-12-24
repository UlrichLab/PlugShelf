import Accelerate
import Foundation

/// Finds the key and the tempo of a piece of music while it plays. Both are estimates and come with how sure they are.
///
/// Key: the strongest partials of every moment are sorted into the twelve notes (after the tuning of the piece has been found) and compared
/// with the note profiles of Krumhansl & Kessler (1982). Tempo: beats are where the sound suddenly grows; the distance at which these
/// places repeat is the beat, checked over many beats so that the number gets exact.
final class Tonal {
    struct Key { var note: Int, minor: Bool, sure: Double, second: (note: Int, minor: Bool) }
    struct Tempo { var bpm: Double, sure: Double }
    static let names = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]

    // MARK: key

    static let fine = 120                                               // 10 cents
    private var notes = [Double](repeating: 0, count: Tonal.fine), bass = [Double](repeating: 0, count: Tonal.fine)
    private static let major = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    private static let minor = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]

    /// One moment: the power per bin (both channels added), `bin` Hz apart.
    func spectrum(_ p: [Float], bin: Double) {
        let lo = max(2, Int(45 / bin)), hi = min(p.count - 3, Int(2200 / bin))
        guard hi > lo else { return }
        let top = vDSP.maximum(p[lo...hi])
        guard top > 0 else { return }
        var peaks = [(f: Double, p: Double)]()
        for k in lo...hi where p[k] > top * 1e-4 && p[k] > p[k - 1] && p[k] >= p[k + 1] {
            // a note stands out from what lies beside it; noise and drums do not
            let side = max(1e-20, Double(min(p[max(0, k - 5)], p[min(p.count - 1, k + 5)])))
            guard Double(p[k]) > side * 4 else { continue }
            let l = log(max(Double(p[k - 1]), 1e-30)), m = log(Double(p[k])), r = log(max(Double(p[k + 1]), 1e-30)), d = l - 2 * m + r
            let f = (Double(k) + (d < 0 ? max(-0.5, min(0.5, 0.5 * (l - r) / d)) : 0)) * bin
            peaks.append((f, Double(p[k] / top)))
        }
        var add = [(at: Int, w: Double, low: Bool)](), all = 0.0, deep = 0.0
        for (i, x) in peaks.enumerated() {
            // the overtones of a deeper note say nothing new: the third one is a fifth above and would pull the key there
            var own = 1.0
            for y in peaks[..<i] { let n = x.f / y.f, m = n.rounded(); if m >= 2, m <= 8, abs(n / m - 1) < 0.012 { own = min(own, 1 / (1 + 2 * (y.p / x.p).squareRoot())) } }
            let f = x.f, c = 12 * log2(f / 440) + 69, w = pow(x.p, 0.25) * own, low = f < 180
            let at = ((Int((c * 10).rounded()) % Tonal.fine) + Tonal.fine) % Tonal.fine
            add.append((at, w, low)); if low { deep += w } else { all += w }
        }
        // every moment counts the same, loud or not
        for a in add { if a.low { bass[a.at] += a.w / max(deep, 0.5) } else { notes[a.at] += a.w / max(all, 1) } }
    }

    var key: Key? {
        let total = notes.reduce(0, +) + bass.reduce(0, +)
        guard total > 8 else { return nil }
        // the tuning: the offset at which most lies on the twelve notes
        func fold(_ x: [Double], _ off: Int) -> [Double] { (0..<12).map { n in (-3...3).reduce(0) { s, j in s + x[(n * 10 + off + j + Tonal.fine) % Tonal.fine] * (1 - abs(Double(j)) / 5) } } }
        let both = zip(notes, bass).map(+), off = (-5..<5).max { fold(both, $0).reduce(0, +) < fold(both, $1).reduce(0, +) }!
        let a = fold(notes, off), b = fold(bass, off), sa = max(a.reduce(0, +), 1e-9), sb = max(b.reduce(0, +), 1e-9)
        let c = (0..<12).map { a[$0] / sa + 0.35 * b[$0] / sb }, mean = c.reduce(0, +) / 12, spread = c.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
        guard spread > 1e-9 else { return nil }
        var all = [(r: Double, note: Int, minor: Bool)]()
        for (shape, small) in [(Tonal.major, false), (Tonal.minor, true)] {
            let m = shape.reduce(0, +) / 12, s = shape.reduce(0) { $0 + ($1 - m) * ($1 - m) }
            // most of today's music is in minor: with a small advance for it 56 instead of 50 of 91 tagged songs came out right
            for n in 0..<12 { all.append(((0..<12).reduce(0) { $0 + (c[($1 + n) % 12] - mean) * (shape[$1] - m) } / (s * spread).squareRoot() + (small ? 0.1 : 0), n, small)) }
        }
        all.sort { $0.r > $1.r }
        guard all[0].r > 0.35 else { return nil }
        return Key(note: all[0].note, minor: all[0].minor, sure: max(0, min(1, (all[0].r - all[1].r) / 0.12)) * min(1, all[0].r / 0.7), second: (all[1].note, all[1].minor))
    }

    // MARK: tempo

    static let pace = 100.0                                             // looks per second
    private let rate: Double, size = 1024, hop: Double, setup: vDSP.FFT<DSPSplitComplex>, window: [Float]
    private var waiting: [Float] = [], from = 0.0, before: [Float] = [], edges: [Int] = []
    private var rise: [Float] = []                                      // how much the sound grows, 100 times a second
    private var known: (count: Int, tempo: Tempo?) = (0, nil)

    init(rate: Double) {
        self.rate = rate; hop = rate / Tonal.pace
        setup = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 1024, isHalfWindow: false)
        // bands, narrow below and wide above
        var f = 0.0; edges = [1]
        while f < min(14000, rate / 2 - 500) { f = max(f + 90, f * 1.22); let k = Int(f / rate * 1024); if k > edges.last! { edges.append(min(511, k)) } }
    }
    func feed(_ l: [Float], _ r: [Float]) {
        waiting += vDSP.add(l, r)
        var at = Int(from)
        while at + size <= waiting.count { look(waiting[at..<at + size]); from += hop; at = Int(from) }
        let gone = min(Int(from), waiting.count)
        waiting.removeFirst(gone); from -= Double(gone)
    }
    private func look(_ x: ArraySlice<Float>) {
        let w = vDSP.multiply(x, window), half = size / 2
        var re = [Float](repeating: 0, count: half), im = re, p = re
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
            var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
            w.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half)) }
            setup.forward(input: split, output: &split)
            vDSP.squareMagnitudes(split, result: &p)
        } }
        let b = (1..<edges.count).map { i in log10(1e-3 + vDSP.sum(p[edges[i - 1]..<max(edges[i], edges[i - 1] + 1)])) }
        // the lowest bands, where the kick is, count more
        rise.append(before.isEmpty ? 0 : zip(b, before).enumerated().reduce(Float(0)) { $0 + max(0, $1.element.0 - $1.element.1) * ($1.offset < 2 ? 3 : 1) })
        before = b
    }

    /// Worked out anew every four seconds; near the end only what is there counts.
    func tempo(_ last: Bool = false) -> Tempo? {
        if !last && rise.count - known.count < 400 { return known.tempo }
        known = (rise.count, Tonal.find(rise)); return known.tempo
    }
    static func find(_ rise: [Float]) -> Tempo? {
        // ten minutes are enough; the middle of a long piece
        let x = rise.count > 60000 ? Array(rise[(rise.count / 2 - 30000)..<(rise.count / 2 + 30000)]) : rise
        guard x.count > 600 else { return nil }
        // against what is usual around it, so that a loud chorus does not count more
        var y = x, run: Float = 0; let half = 50
        for i in 0..<min(half, x.count) { run += x[i] }
        for i in 0..<x.count {
            if i + half < x.count { run += x[i + half] }; if i - half - 1 >= 0 { run -= x[i - half - 1] }
            let n = Float(min(x.count - 1, i + half) - max(0, i - half) + 1); y[i] = max(0, x[i] - run / n) / max(run / n, 0.3)
        }
        let mean = vDSP.mean(y); y = vDSP.add(-mean, y)
        let power = vDSP.sumOfSquares(y) / Float(y.count)
        guard power > 1e-6 else { return nil }
        let longest = min(y.count * 2 / 3, 3300)
        let ac = (0...longest).map { lag in Double(vDSP.dot(y[0..<(y.count - lag)], y[lag...]) / Float(y.count - lag) / power) }
        func at(_ lag: Double) -> Double { let i = Int(lag); return i + 1 < ac.count ? ac[i] + (ac[i + 1] - ac[i]) * (lag - Double(i)) : 0 }
        func around(_ lag: Double) -> Double { max(at(lag), at(lag - 1), at(lag + 1)) }
        // every tempo from 60 to 200: does it repeat after 1, 2, 4 … beats?
        var best = (score: -1.0, bpm: 0.0), bpm = 60.0
        while bpm <= 200 {
            let beat = 6000 / bpm; var s = 0.0, w = 0.0
            for (k, g) in [(1.0, 1.0), (2, 1), (3, 0.5), (4, 1.2), (8, 1)] where beat * k + 2 < Double(ac.count) { s += g * around(beat * k); w += g }
            // the beat people tap is mostly near 120
            let o = log2(bpm / 120), v = s / max(w, 1) * exp(-o * o / (2 * 0.55 * 0.55))
            if v > best.score { best = (v, bpm) }
            bpm *= 1.004
        }
        guard best.score > 0.04 else { return nil }
        // closer and closer over 4, 8, 16, 32 beats
        var beat = 6000 / best.bpm
        for n in [4.0, 8, 16, 32] where beat * n + 6 < Double(ac.count) {
            let c = Int((beat * n).rounded()), r = max(2, min(5, Int(beat * 0.12))), l = (c - r)...(c + r), top = l.max { ac[$0] < ac[$1] }!
            guard ac[top] > 0.05, top > l.lowerBound, top < l.upperBound else { continue }
            let a = ac[top - 1], m = ac[top], b = ac[top + 1], d = a - 2 * m + b
            beat = (Double(top) + (d < 0 ? 0.5 * (a - b) / d : 0)) / n
        }
        return Tempo(bpm: 6000 / beat, sure: max(0, min(1, best.score / 0.35)))
    }
}
