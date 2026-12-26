import Accelerate
import Foundation

/// The highest point between the samples: 8-fold interpolation with 32 taps.
struct TruePeak {
    private static let taps = 32
    private static let phases: [[Float]] = (1..<8).map { p in
        let f = Double(p) / 8, centre = taps / 2 - 1
        let c = (0..<taps).map { j -> Double in
            let t = Double(j - centre) - f, sinc = t == 0 ? 1 : sin(.pi * t) / (.pi * t), x = (t + Double(taps / 2) + 0.5) / Double(taps + 1)
            return sinc * (0.35875 - 0.48829 * cos(2 * .pi * x) + 0.14128 * cos(4 * .pi * x) - 0.01168 * cos(6 * .pi * x))
        }
        let sum = c.reduce(0, +)
        return c.map { Float($0 / sum) }
    }
    /// So many times higher than the samples around it a point between them can be at the very most.
    static let most = phases.map { vDSP.sumOfMagnitudes($0) }.max()! * 1.0001
    private static let part = 64
    private var line = [Float](repeating: 0, count: TruePeak.taps - 1), out = [Float](repeating: 0, count: TruePeak.part)

    /// The highest point of `x`. Only what is higher than `above` matters: where the samples are too low for that, nothing has to be worked out.
    mutating func feed(_ x: [Float], above: Float = 0) -> Float {
        let old = TruePeak.taps - 1, n = x.count
        line.append(contentsOf: x)
        var top = vDSP.maximumMagnitude(x)
        line.withUnsafeBufferPointer { l in out.withUnsafeMutableBufferPointer { o in
            for i in stride(from: 0, to: n, by: TruePeak.part) {
                let m = min(TruePeak.part, n - i), from = l.baseAddress! + i; var near: Float = 0, high: Float = 0
                vDSP_maxmgv(from, 1, &near, vDSP_Length(m + old))
                guard near * TruePeak.most > max(top, above) else { continue }
                for p in TruePeak.phases { vDSP_conv(from, 1, p, 1, o.baseAddress!, 1, vDSP_Length(m), vDSP_Length(TruePeak.taps)); vDSP_maxmgv(o.baseAddress!, 1, &high, vDSP_Length(m)); top = max(top, high) }
            }
        } }
        line.removeFirst(n)
        return top
    }
}

/// Loudness after ITU-R BS.1770 / EBU R128 that can run for days: the measured blocks are counted in steps of 0.1 LU instead of being kept.
final class Loudness {
    private struct Count {
        var hits = [Int](repeating: 0, count: 900), power = [Double](repeating: 0, count: 900)      // −70 … +20 LUFS
        mutating func add(_ p: Double) { let l = Loudness.lufs(p); guard l > -70 else { return }; let i = min(899, Int((l + 70) * 10)); hits[i] += 1; power[i] += p }
        func mean(from i: Int) -> Double? { let n = hits[i...].reduce(0, +); return n > 0 ? power[i...].reduce(0, +) / Double(n) : nil }
        /// The first step that counts, so many LU below the average.
        func gate(_ below: Double) -> Int? { mean(from: 0).map { max(0, min(899, Int(((Loudness.lufs($0) - below + 70) * 10).rounded(.up)))) } }
    }
    static func lufs(_ power: Double) -> Double { power > 0 ? max(-70, -0.691 + 10 * log10(power)) : -70 }

    let rate: Double
    private var weight: [vDSP.Biquad<Double>], tp = [TruePeak(), TruePeak()]
    private var part = 0.0, frames = 0, last: [Double] = [], moment = Count(), shorts = Count()
    // a hundred times a second, only for the picture: the values that count stay on the blocks of the standard
    private var tenths: [Double] = [], many = [[Float]](repeating: [Float](repeating: 0, count: 600), count: 2)
    private(set) var blocks = 0
    private var hops = 0, way: [SIMD2<Double>] = []
    /// −1 all left … 1 all right; and where correlation and balance have been in the last three seconds.
    private(set) var balance = 0.0, ways = (corr: SIMD2<Double>.zero, side: SIMD2<Double>.zero)
    private(set) var truePeak: Float = 0, peak: [Float] = [0, 0], held: [Float] = [0, 0], tops: [Float] = [0, 0], rms: [Double] = [0, 0], correlation = 0.0
    private var sums = SIMD3<Double>.zero, age = [0.0, 0.0]
    // for the crest factor, ten times a second: the highest sample and the energy of each side
    private var high: [Float] = [0, 0], energy = [0.0, 0.0], beats: [(high: [Float], energy: [Double])] = [], still = 0
    /// How far the peaks of the last three seconds stand above their RMS, in dB, on the louder side: 3 for a steady tone, less the harder a limiter works.
    var crest: Double? {
        let all = (0..<2).map { c in beats.reduce((high: Float(0), energy: 0.0)) { (max($0.high, $1.high[c]), $0.energy + $1.energy[c]) } }, s = all[0].energy >= all[1].energy ? all[0] : all[1]
        guard s.energy > 0, s.high > 0 else { return nil }
        return 20 * log10(Double(s.high)) - 10 * log10(s.energy / Double(beats.count * 10 * Int(rate / 100)))
    }

    init(rate: Double) {
        self.rate = rate
        let k = Measure.weighting(rate)
        weight = (0..<2).map { _ in vDSP.Biquad(coefficients: k, channelCount: 1, sectionCount: 2, ofType: Double.self)! }
    }
    func clear() { moment = Count(); shorts = Count(); truePeak = 0; held = [0, 0]; tops = [0, 0]; blocks = 0; last = []; way = []; ways = (.zero, .zero); tenths = []; many = many.map { _ in [Float](repeating: 0, count: 600) }; beats = []; still = 0 }

    /// A pause: only what belongs to this moment goes.
    func rest() { peak = [0, 0]; held = [0, 0]; rms = [0, 0]; sums = .zero; correlation = 0; balance = 0; way = []; ways = (.zero, .zero); tenths = tenths.map { _ in 0 }; beats = []; still = 0 }

    func feed(_ l: [Float], _ r: [Float]) {
        let x = [l, r], n = l.count, dt = Double(n) / rate
        guard n > 0, r.count == n else { return }
        for c in 0..<2 {
            let t = tp[c].feed(x[c], above: tops[c]); truePeak = max(truePeak, t); tops[c] = max(tops[c], t)
            peak[c] = max(vDSP.maximumMagnitude(x[c]), peak[c] * Float(pow(10, -20 * dt / 20)))      // 20 dB a second
            age[c] += dt
            if peak[c] >= held[c] { held[c] = peak[c]; age[c] = 0 } else if age[c] > 2 { held[c] = peak[c] }
        }
        let now = SIMD3(Double(vDSP.meanSquare(l)), Double(vDSP.meanSquare(r)), Double(vDSP.dot(l, r)) / Double(n)), k = 1 - exp(-dt / 0.3)
        sums += (now - sums) * k
        rms = [sums.x.squareRoot(), sums.y.squareRoot()]
        correlation = sums.x > 1e-10 && sums.y > 1e-10 ? max(-1, min(1, sums.z / (sums.x * sums.y).squareRoot())) : 0
        balance = sums.x + sums.y > 1e-10 ? (sums.y - sums.x) / (sums.x + sums.y) : 0
        let y = (0..<2).map { weight[$0].apply(input: vDSP.floatToDouble(x[$0])) }, length = Int(rate / 100)
        var i = 0
        while i < n {
            let m = min(n - i, length - frames)
            for ch in y { part += vDSP.sumOfSquares(ch[i..<i + m]) }
            for c in 0..<2 { let s = x[c][i..<i + m]; high[c] = max(high[c], vDSP.maximumMagnitude(s)); energy[c] += Double(vDSP.sumOfSquares(s)) }
            frames += m; i += m
            guard frames == length else { continue }
            tenths.append(part / Double(length)); part = 0; frames = 0; hops += 1
            if tenths.count > 300 { tenths.removeFirst() }
            // on the way down into a pause both pass through every loudness; that is not how loud the music was
            if Loudness.lufs(lately(10)) > -70 { if tenths.count >= 40 { mark(0, momentary) }; if tenths.count >= 300 { mark(1, short) } }
            guard hops % 10 == 0 else { continue }
            // a gap counts as soon as the music goes on; at its end it does not, or the number would run away before a pause
            if max(high[0], high[1]) > 1e-4 {
                for _ in 0..<min(29, still) { beats.append(([0, 0], [0, 0])) }
                beats.append((high, energy)); still = 0; if beats.count > 30 { beats.removeFirst(beats.count - 30) }
            } else { still += 1 }
            high = [0, 0]; energy = [0, 0]
            if sums.x + sums.y > 1e-9 { way.append(SIMD2(correlation, balance)); if way.count > 30 { way.removeFirst() } }
            if let a = way.first { let lo = way.reduce(a) { pointwiseMin($0, $1) }, hi = way.reduce(a) { pointwiseMax($0, $1) }; ways = (SIMD2(lo.x, hi.x), SIMD2(lo.y, hi.y)) }
            last.append(tenths.suffix(10).reduce(0, +) / 10); blocks += 1
            if last.count > 30 { last.removeFirst() }
            if blocks >= 4 { moment.add(mean(4)) }
            if blocks >= 30 { shorts.add(mean(30)) }
        }
    }
    private func mean(_ n: Int) -> Double { let l = last.suffix(n); return l.isEmpty ? 0 : l.reduce(0, +) / Double(l.count) }
    private func mark(_ k: Int, _ v: Double) { let i = Int((v + 60) * 10); if v >= -60, i < 600 { many[k][i] += 1 } }
    private func lately(_ n: Int) -> Double { let l = tenths.suffix(n); return l.isEmpty ? 0 : l.reduce(0, +) / Double(l.count) }
    var momentary: Double { Loudness.lufs(lately(40)) }
    var short: Double { Loudness.lufs(lately(300)) }
    var integrated: Double? { moment.gate(10).flatMap { moment.mean(from: $0) }.map(Loudness.lufs) }
    var range: Double? { span.map { $0.upperBound - $0.lowerBound } }
    /// The loudness range as it lies on the scale: from the quietest tenth to the loudest twentieth.
    var span: ClosedRange<Double>? {
        guard let g = shorts.gate(20) else { return nil }
        let n = shorts.hits[g...].reduce(0, +)
        guard n > 1 else { return nil }
        func at(_ p: Double) -> Double { var left = Int((Double(n - 1) * p).rounded()); for i in g..<900 { left -= shorts.hits[i]; if left < 0 { return Double(i) } }; return 899 }
        let a = at(0.10), b = at(0.95)
        return a / 10 - 70...max(a, b) / 10 - 70
    }
    /// How often every loudness came up, in steps of a tenth of an LU from −60 to 0, the edges softened by as much; the most frequent is 1.
    func spread(short: Bool) -> [Float] {
        let h = many[short ? 1 : 0], k: [Float] = [0.02, 0.07, 0.16, 0.25, 0.25, 0.16, 0.07, 0.02]
        guard h.contains(where: { $0 > 0 }) else { return [] }
        let pad = [Float](repeating: 0, count: 4), s = vDSP.convolve(pad + h + pad, withKernel: k).prefix(600), top = s.max() ?? 1
        return s.map { $0 / max(top, 1e-9) }
    }
}
