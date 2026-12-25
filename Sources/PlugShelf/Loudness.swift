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
    private var tail = [Float](repeating: 0, count: TruePeak.taps - 1)

    mutating func feed(_ x: [Float]) -> Float {
        let line = tail + x
        tail = Array(line.suffix(TruePeak.taps - 1))
        var top = vDSP.maximumMagnitude(x), out = [Float](repeating: 0, count: x.count)
        for p in TruePeak.phases {
            vDSP_conv(line, 1, p, 1, &out, 1, vDSP_Length(x.count), vDSP_Length(TruePeak.taps))
            top = max(top, vDSP.maximumMagnitude(out))
        }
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
    private var part = 0.0, frames = 0, last: [Double] = [], blocks = 0, moment = Count(), shorts = Count()
    private(set) var truePeak: Float = 0, peak: [Float] = [0, 0], held: [Float] = [0, 0], rms: [Double] = [0, 0], correlation = 0.0
    private var sums = SIMD3<Double>.zero, age = [0.0, 0.0]

    init(rate: Double) {
        self.rate = rate
        let k = Measure.weighting(rate)
        weight = (0..<2).map { _ in vDSP.Biquad(coefficients: k, channelCount: 1, sectionCount: 2, ofType: Double.self)! }
    }
    func clear() { moment = Count(); shorts = Count(); truePeak = 0; held = [0, 0]; blocks = 0; last = [] }

    func feed(_ l: [Float], _ r: [Float]) {
        let x = [l, r], n = l.count, dt = Double(n) / rate
        guard n > 0, r.count == n else { return }
        for c in 0..<2 {
            let t = tp[c].feed(x[c]); truePeak = max(truePeak, t)
            peak[c] = max(vDSP.maximumMagnitude(x[c]), peak[c] * Float(pow(10, -20 * dt / 20)))      // 20 dB a second
            age[c] += dt
            if peak[c] >= held[c] { held[c] = peak[c]; age[c] = 0 } else if age[c] > 2 { held[c] = peak[c] }
        }
        let now = SIMD3(Double(vDSP.meanSquare(l)), Double(vDSP.meanSquare(r)), Double(vDSP.dot(l, r)) / Double(n)), k = 1 - exp(-dt / 0.3)
        sums += (now - sums) * k
        rms = [sums.x.squareRoot(), sums.y.squareRoot()]
        correlation = sums.x > 1e-10 && sums.y > 1e-10 ? max(-1, min(1, sums.z / (sums.x * sums.y).squareRoot())) : 0
        let y = (0..<2).map { weight[$0].apply(input: vDSP.floatToDouble(x[$0])) }, length = Int(rate / 10)
        var i = 0
        while i < n {
            let m = min(n - i, length - frames)
            for ch in y { part += vDSP.sumOfSquares(ch[i..<i + m]) }
            frames += m; i += m
            guard frames == length else { continue }
            last.append(part / Double(length)); part = 0; frames = 0; blocks += 1
            if last.count > 30 { last.removeFirst() }
            if blocks >= 4 { moment.add(mean(4)) }
            if blocks >= 30 { shorts.add(mean(30)) }
        }
    }
    private func mean(_ n: Int) -> Double { let l = last.suffix(n); return l.isEmpty ? 0 : l.reduce(0, +) / Double(l.count) }
    var momentary: Double { Loudness.lufs(mean(4)) }
    var short: Double { Loudness.lufs(mean(30)) }
    var integrated: Double? { moment.gate(10).flatMap { moment.mean(from: $0) }.map(Loudness.lufs) }
    var range: Double? {
        guard let g = shorts.gate(20) else { return nil }
        let n = shorts.hits[g...].reduce(0, +)
        guard n > 1 else { return nil }
        func at(_ p: Double) -> Double { var left = Int((Double(n - 1) * p).rounded()); for i in g..<900 { left -= shorts.hits[i]; if left < 0 { return Double(i) } }; return 899 }
        return (at(0.95) - at(0.10)) / 10
    }
}
