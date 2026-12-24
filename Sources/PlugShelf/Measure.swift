import Accelerate
import Foundation

/// Measures a piece of music while it plays: loudness (ITU-R BS.1770 / EBU R128), true peak, the average spectrum,
/// narrow peaks that stay in place (possible resonances), presence over time and the stereo image. No audio is kept.
final class Measure {
    static let octaves = 10, fine = 24, low = 20.0                      // 20 Hz … 20.48 kHz
    static let bands = octaves * 12                                     // what the curves show: 12 per octave
    static let gridBands = octaves * 4                                  // the picture over time: 4 per octave, one column a second
    static func hz(_ band: Double, per: Int) -> Double { low * pow(2, (band + 0.5) / Double(per)) }
    static let floorDB = -120.0

    let rate: Double, stage: Stage, tonal: Tonal
    private(set) var frames = 0
    var seconds: Double { Double(frames) / rate }

    // loudness
    private var weight: [vDSP.Biquad<Double>] = []
    private var part = 0.0, partFrames = 0
    private var blocks: [Double] = []                                   // mean square, both channels added, per 100 ms
    private(set) var momentaryMax = -70.0, shortMax = -70.0
    // true peak
    private var tail = [[Float]](repeating: [Float](repeating: 0, count: Measure.taps - 1), count: 2)
    private var secondPeak: Float = 0
    private(set) var peak: Float = 0
    private(set) var clips = 0
    private var flat = [0, 0]
    // spectrum
    private let size: Int, setup: vDSP.FFT<DSPSplitComplex>, window: [Float]
    private var waiting: [[Float]] = [[], []]
    private var sum = [Double](repeating: 0, count: Measure.octaves * Measure.fine)
    private var hits = [Int](repeating: 0, count: Measure.octaves * Measure.fine)
    private var heights = [Int](repeating: 0, count: Measure.octaves * Measure.fine * Measure.steps)      // how often each band was how far over its octave, in dB
    private static let steps = 64
    private var levels = [Int](repeating: 0, count: Measure.bands * Measure.levelSteps)      // how often each band was how loud, in dB per hertz from −130
    private static let levelSteps = 130
    private(set) var active = 0
    private var now = [Double](repeating: 0, count: Measure.octaves * Measure.fine)
    // stereo
    private var ll = 0.0, rr = 0.0, lr = 0.0, second = (ll: 0.0, rr: 0.0, lr: 0.0), lowLL = 0.0, lowRR = 0.0, lowLR = 0.0
    // one entry a second
    private(set) var shorts: [Double] = [], peaks: [Double] = [], presence: [Double] = [], grid: [[Int]] = [], correlations: [Double] = []
    private var secondFrames = 0, secondSum = [Double](repeating: 0, count: Measure.octaves * Measure.fine), secondCount = 0

    init(rate: Double) {
        self.rate = rate; stage = Stage(rate: rate); tonal = Tonal(rate: rate)
        var n = 16384
        while Double(n) < rate * 0.25 { n *= 2 }                         // about 3 Hz apart at any sample rate
        size = n
        setup = vDSP.FFT(log2n: vDSP_Length(log2(Double(n)).rounded()), radix: .radix2, ofType: DSPSplitComplex.self)!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
        let k = Measure.weighting(rate)
        weight = (0..<2).map { _ in vDSP.Biquad(coefficients: k, channelCount: 1, sectionCount: 2, ofType: Double.self)! }
    }

    /// K-weighting for any sample rate: the high shelf, then the high-pass.
    static func weighting(_ fs: Double) -> [Double] {
        var k = tan(.pi * 1681.974450955533 / fs)
        let vh = pow(10, 3.999843853973347 / 20), vb = pow(vh, 0.4996667741545416), q1 = 0.7071752369554196
        var a0 = 1 + k / q1 + k * k
        let shelf = [(vh + vb * k / q1 + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q1 + k * k) / a0, 2 * (k * k - 1) / a0, (1 - k / q1 + k * k) / a0]
        k = tan(.pi * 38.13547087602444 / fs)
        let q2 = 0.5003270373238773
        a0 = 1 + k / q2 + k * k
        return shelf + [1, -2, 1, 2 * (k * k - 1) / a0, (1 - k / q2 + k * k) / a0]
    }

    // MARK: true peak – 8-fold interpolation, 32 taps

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
    private func truePeak(_ x: [Float], _ ch: Int) -> Float {
        let line = tail[ch] + x
        tail[ch] = Array(line.suffix(Measure.taps - 1))
        var top = vDSP.maximumMagnitude(x), out = [Float](repeating: 0, count: x.count)
        for p in Measure.phases {
            vDSP_conv(line, 1, p, 1, &out, 1, vDSP_Length(x.count), vDSP_Length(Measure.taps))
            top = max(top, vDSP.maximumMagnitude(out))
        }
        return top
    }

    // MARK: feeding

    /// Both channels, the same number of samples, full scale = 1. Any block size.
    func feed(_ left: [Float], _ right: [Float]) {
        let n = min(left.count, right.count), step = max(1, Int(rate))
        var i = 0
        while i < n {
            // never across the end of a second, so the picture over time stays in step
            let m = min(n - i, step - secondFrames, 65536)
            take([Array(left[i..<i + m]), Array(right[i..<i + m])], m)
            i += m
        }
    }

    private func take(_ x: [[Float]], _ n: Int) {
        // a broken driver or plugin can send NaN; one of them would spoil every sum
        let c = x.map { ch in ch.contains { !$0.isFinite } ? ch.map { $0.isFinite ? $0 : 0 } : ch }
        frames += n
        var top: Float = 0
        for ch in 0..<2 {
            let p = truePeak(c[ch], ch)
            secondPeak = max(secondPeak, p); peak = max(peak, p); top = max(top, p)
            if vDSP.maximumMagnitude(c[ch]) >= 0.9999 { for v in c[ch] { if abs(v) >= 0.9999 { flat[ch] += 1; if flat[ch] == 3 { clips += 1 } } else { flat[ch] = 0 } } } else { flat[ch] = 0 }
        }
        let a = Double(vDSP.sumOfSquares(c[0])), b = Double(vDSP.sumOfSquares(c[1])), ab = Double(vDSP.dot(c[0], c[1]))
        ll += a; rr += b; lr += ab; second.ll += a; second.rr += b; second.lr += ab
        loudness(c, n)
        stage.feed(c[0], c[1], peak: top) { momentary }
        tonal.feed(c[0], c[1])
        waiting[0] += c[0]; waiting[1] += c[1]
        var at = 0
        while waiting[0].count - at >= size {
            spectrum(at); at += size / 2
        }
        if at > 0 { waiting[0].removeFirst(at); waiting[1].removeFirst(at) }
        secondFrames += n
        if secondFrames >= Int(rate) { closeSecond() }
    }

    private func loudness(_ c: [[Float]], _ n: Int) {
        let y = (0..<2).map { weight[$0].apply(input: vDSP.floatToDouble(c[$0])) }, length = Int(rate / 10)
        var i = 0
        while i < n {
            let m = min(n - i, length - partFrames)
            for ch in y { part += vDSP.sumOfSquares(ch[i..<i + m]) }
            partFrames += m; i += m
            if partFrames == length {
                blocks.append(part / Double(length)); part = 0; partFrames = 0
                if blocks.count >= 4 { momentaryMax = max(momentaryMax, momentary) }
                if blocks.count >= 30 { shortMax = max(shortMax, short) }
            }
        }
    }
    private static func lufs(_ power: Double) -> Double { power > 0 ? max(-70, -0.691 + 10 * log10(power)) : -70 }
    private static func mean(_ l: ArraySlice<Double>) -> Double { l.isEmpty ? 0 : l.reduce(0, +) / Double(l.count) }
    var momentary: Double { Measure.lufs(Measure.mean(blocks.suffix(4))) }
    var short: Double { Measure.lufs(Measure.mean(blocks.suffix(30))) }

    /// Mean power of windows of `n` blocks, one every 100 ms.
    private func windows(_ n: Int) -> [Double] {
        guard blocks.count >= n else { return [] }
        var run = blocks[0..<n].reduce(0, +), out = [run / Double(n)]
        for i in n..<max(n, blocks.count) { run += blocks[i] - blocks[i - n]; out.append(max(0, run) / Double(n)) }
        return out
    }
    /// Integrated loudness: windows of 400 ms, first above −70 LUFS, then above the average less 10 LU.
    var integrated: Double {
        let loud = windows(4).filter { Measure.lufs($0) > -70 }
        guard !loud.isEmpty else { return -70 }
        let gate = Measure.lufs(Measure.mean(loud[...])) - 10, kept = loud.filter { Measure.lufs($0) > gate }
        return Measure.lufs(Measure.mean(kept[...]))
    }
    /// Loudness range (EBU Tech 3342): between the quiet 10 % and the loud 5 % of the short-term values.
    var range: (low: Double, high: Double)? {
        let loud = windows(30).filter { Measure.lufs($0) > -70 }
        guard loud.count > 1 else { return nil }
        let gate = Measure.lufs(Measure.mean(loud[...])) - 20, l = loud.map(Measure.lufs).filter { $0 > gate }.sorted()
        guard l.count > 1 else { return nil }
        let at = { (p: Double) in l[Int((Double(l.count - 1) * p).rounded())] }
        return (at(0.10), at(0.95))
    }

    // MARK: spectrum

    private func transform(_ x: ArraySlice<Float>) -> (re: [Float], im: [Float]) {
        let w = vDSP.multiply(x, window), half = size / 2
        var re = [Float](repeating: 0, count: half), im = re
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
            var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
            w.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half)) }
            setup.forward(input: split, output: &split)
        } }
        re[0] = 0; im[0] = 0                                             // DC and the topmost bin say nothing about the sound
        return (re, im)
    }
    private func spectrum(_ at: Int) {
        let l = transform(waiting[0][at..<at + size]), r = transform(waiting[1][at..<at + size]), half = size / 2, bin = rate / Double(size)
        // a sine at full scale on both channels has a power of 0.5 per channel; the window takes 3/8 of it
        let scale = 2 / (Double(size) * Double(size) * 0.375 * 4)
        var total = [Double](repeating: 0, count: half + 1), power = [Float](repeating: 0, count: half)
        for k in 1..<half {
            let p = Double(l.re[k] * l.re[k] + l.im[k] * l.im[k]), q = Double(r.re[k] * r.re[k] + r.im[k] * r.im[k])
            total[k + 1] = total[k] + (p + q) / 2 * scale; power[k] = Float(p + q)
            let f = Double(k) * bin
            if f >= 25 && f <= 120 { lowLL += p; lowRR += q; lowLR += Double(l.re[k] * r.re[k] + l.im[k] * r.im[k]) }
        }
        guard total[half] > 1e-7 else { now = [Double](repeating: 0, count: sum.count); return }          // below −70 dBFS: a pause
        tonal.spectrum(power, bin: bin)
        // power per hertz in every band; between two bins the running total is a straight line
        let run = { (f: Double) -> Double in let x = min(Double(half) - 0.001, f / bin + 0.5), i = Int(x); return total[i] + (total[i + 1] - total[i]) * (x - Double(i)) }
        for b in 0..<sum.count {
            let f0 = Measure.low * pow(2, Double(b) / Double(Measure.fine)), f1 = Measure.low * pow(2, Double(b + 1) / Double(Measure.fine))
            now[b] = f0 / bin >= Double(half) - 1 ? 0 : max(0, run(f1) - run(f0)) / (f1 - f0)
            sum[b] += now[b]; secondSum[b] += now[b]
        }
        active += 1; secondCount += 1
        for b in 0..<Measure.bands { levels[b * Measure.levelSteps + max(0, min(Measure.levelSteps - 1, Int((10 * log10(max((now[2 * b] + now[2 * b + 1]) / 2, 1e-14)) + 130).rounded())))] += 1 }
        // how far every band stands out from its neighbours half an octave to both sides
        let db = now.map { 10 * log10(max($0, 1e-14)) }
        for b in 26..<min(db.count - 12, 232) {
            let around = (Array(db[(b - 12)...(b - 3)]) + Array(db[(b + 3)...(b + 12)])).sorted(), over = db[b] - around[around.count / 2]
            if over > 6 && db[b] >= db[b - 1] && db[b] >= db[b + 1] || over > 9 { hits[b] += 1 }
        }
        for b in 14..<now.count {
            let octave = now[(b - 12)...min(now.count - 1, b + 12)].reduce(0, +) / 25, h = db[b] - 10 * log10(max(octave, 1e-14))
            heights[b * Measure.steps + max(0, min(Measure.steps - 1, Int((h + 40).rounded())))] += 1
        }
    }

    private func zone(_ s: [Double], _ lo: Double, _ hi: Double) -> Double {
        var p = 0.0
        for b in 0..<s.count { let f0 = Measure.low * pow(2, Double(b) / 24), f1 = Measure.low * pow(2, Double(b + 1) / 24); if f0 >= lo * 0.99 && f1 <= hi * 1.01 { p += s[b] * (f1 - f0) } }
        return p
    }
    private func closeSecond() {
        shorts.append(short); peaks.append(20 * log10(max(Double(secondPeak), 1e-6)))
        let c = Double(max(1, secondCount)), quiet = rate * 1e-6                  // −60 dBFS
        correlations.append(second.ll > quiet && second.rr > quiet ? second.lr / (second.ll * second.rr).squareRoot() : .nan); second = (0, 0, 0)
        // presence against the middle of the sound, in dB
        let hi = zone(secondSum, 2000, 6000), mid = zone(secondSum, 200, 2000)
        presence.append(hi > 0 && mid > 0 ? 10 * log10(hi / mid) : .nan)
        grid.append((0..<Measure.gridBands).map { g in
            let p = secondSum[(g * 6)..<(g * 6 + 6)].reduce(0, +) / 6 / c
            return Int((10 * log10(max(p, 1e-14))).rounded())
        })
        secondFrames = 0; secondPeak = 0; secondCount = 0
        secondSum = [Double](repeating: 0, count: secondSum.count)
    }

    // MARK: reading

    /// dB per hertz, 12 per octave.
    private static func curve(_ s: [Double], _ n: Double) -> [Double] {
        (0..<bands).map { b in let p = (s[2 * b] + s[2 * b + 1]) / 2 / n; return p > 0 ? max(floorDB - 40, 10 * log10(p)) : floorDB - 40 }
    }
    var average: [Double] { Measure.curve(sum, Double(max(1, active))) }
    var current: [Double] { Measure.curve(now, 1) }

    /// How loud every band is in its quiet and in its loud moments: 10 % of the time below the one, 5 % above the other.
    var spread: (low: [Double], high: [Double]) {
        func at(_ share: Double) -> [Double] { (0..<Measure.bands).map { b in
            var left = Double(active) * share
            for s in 0..<Measure.levelSteps { left -= Double(levels[b * Measure.levelSteps + s]); if left < 0 { return Double(s - 130) } }
            return -130
        } }
        return (at(0.10), at(0.95))
    }

    struct Resonance { var hz: Double, db: Double, share: Double }
    /// How far over its octave a band gets when something sounds there: exceeded in 15 % of the time.
    private func height(_ b: Int) -> Double {
        var left = Int(Double(active) * 0.15)
        for s in stride(from: Measure.steps - 1, through: 0, by: -1) { left -= heights[b * Measure.steps + s]; if left < 0 { return Double(s - 40) } }
        return -40
    }
    /// Narrow peaks that stand out at the same place for most of the time, strongest first. Played notes stand out as well, but the notes
    /// next to them do so just as much; a resonance is louder than what is played around it. A tone that is held all the way through looks the same.
    var resonances: [Resonance] {
        guard active >= 12 else { return [] }
        // a peak between two bands counts for both
        let share = (0..<hits.count).map { b in Double(hits[b]) / Double(active) }
        let high = (0..<hits.count).map { $0 < 14 ? -40 : height($0) }
        var out: [Resonance] = []
        for b in 26..<232 {
            let near = share[b - 1] + share[b] + share[b + 1]
            guard share[b] >= share[b - 1], share[b] > share[b + 1], near >= 0.5, share[b] > 0.2 else { continue }
            // against the second loudest place within half an octave to both sides
            let near2 = (Array((b - 13)...(b - 3)) + Array((b + 3)...(b + 13))).filter { $0 > 14 && $0 < 239 && high[$0] >= high[$0 - 1] && high[$0] >= high[$0 + 1] }.map { high[$0] }.sorted(by: >)
            let db = max(high[b - 1], high[b], high[b + 1]) - (near2.count > 1 ? near2[1] : near2.first ?? 0)
            guard db >= 5 else { continue }
            // the middle of the peak in the average, between the bands
            let l = log(max(sum[b - 1], 1e-30)), m = log(max(sum[b], 1e-30)), r = log(max(sum[b + 1], 1e-30)), d = l - 2 * m + r
            let shift = d < 0 ? max(-0.5, min(0.5, 0.5 * (l - r) / d)) : 0
            out.append(Resonance(hz: Measure.hz(Double(b) + shift, per: Measure.fine), db: db, share: min(1, near)))
        }
        return Array(out.sorted { $0.db * $0.share > $1.db * $1.share }.prefix(8))
    }

    private static func r(_ v: Double, _ digits: Double = 10) -> Any { v.isFinite ? (v * digits).rounded() / digits : NSNull() }

    /// Key and tempo, as far as they can be told.
    private func music(_ last: Bool) -> [String: Any] {
        var o: [String: Any] = [:]
        if let k = tonal.key { o["key"] = ["name": Tonal.names[k.note], "minor": k.minor, "sure": Measure.r(k.sure, 100), "other": Tonal.names[k.second.note], "otherMinor": k.second.minor] as [String: Any] }
        if let t = tonal.tempo(last) { o["tempo"] = ["bpm": Measure.r(t.bpm), "sure": Measure.r(t.sure, 100)] }
        return o
    }

    /// What the page draws while it runs; of the values per second only those from `from` on.
    func live(from: Int, last: Bool = false) -> [String: Any] {
        let i = max(0, min(from, shorts.count)), range = spread
        return ["seconds": Measure.r(seconds), "momentary": Measure.r(momentary), "short": Measure.r(short), "integrated": Measure.r(integrated),
                "truePeak": Measure.r(20 * log10(max(Double(peak), 1e-6))), "now": current.map { Measure.r($0) }, "average": average.map { Measure.r($0) },
                "from": i, "shorts": shorts[i...].map { Measure.r($0) }, "peaks": peaks[i...].map { Measure.r($0) }, "presence": presence[i...].map { Measure.r($0) }, "grid": Array(grid[i...]),
                "low": range.low.map { Measure.r($0) }, "high": range.high.map { Measure.r($0) },
                "correlations": correlations[i...].map { Measure.r($0, 100) }].merging(music(last)) { a, _ in a }
    }
    /// Everything, at the end.
    func result() -> [String: Any] {
        var o = live(from: 0, last: true)
        let lra = range
        o["momentaryMax"] = Measure.r(momentaryMax); o["shortMax"] = Measure.r(shortMax)
        if let lra { o["lra"] = Measure.r(lra.high - lra.low); o["lraLow"] = Measure.r(lra.low); o["lraHigh"] = Measure.r(lra.high) }
        o["clips"] = clips
        if ll > 0 && rr > 0 { o["correlation"] = Measure.r(lr / (ll * rr).squareRoot(), 100); o["balance"] = Measure.r(10 * log10(ll / rr)) }
        if lowLL > 0 && lowRR > 0 { o["lowCorrelation"] = Measure.r(lowLR / (lowLL * lowRR).squareRoot(), 100) }
        o["resonances"] = resonances.map { ["hz": Measure.r($0.hz), "db": Measure.r($0.db), "share": Measure.r($0.share, 100)] }
        o["active"] = active; o["fields"] = stage.seconds
        return o
    }
}
