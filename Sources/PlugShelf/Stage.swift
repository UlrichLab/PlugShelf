import Accelerate
import Foundation

/// The moving picture beside the measurement: about 24 times a second, how loud every sixth of an octave is at every place
/// between left and right. Kept for the last three seconds, and as one average per second for looking at the song afterwards.
final class Stage {
    static let bands = 60, places = 13                                  // from 20 Hz; place 6 is the middle
    static let floor = -72.0
    struct Frame { var n: Int, time: Double, momentary: Double, peak: Double, correlation: Double, field: String }

    private let rate: Double, size: Int, hop: Int
    /// Two looks at every moment: a long one that can tell low notes apart, a short one that follows fast sounds above.
    private struct Look { let size: Int, setup: vDSP.FFT<DSPSplitComplex>, window: [Float], scale: Double, parts: [(bin: Int, band: Int, share: Double)] }
    private let looks: [Look], place: [Int]
    private var sums = (ll: 0.0, rr: 0.0, lr: 0.0)
    private var left: [Float] = [], right: [Float] = [], fed = 0, count = 0
    private var top: Float = 0
    private var second = [Double](repeating: 0, count: Stage.bands * Stage.places), parts = 0, at = 0
    private(set) var frames: [Frame] = [], seconds: [String] = []

    init(rate: Double) {
        self.rate = rate
        var n = 4096
        while Double(n) < rate * 0.15 { n *= 2 }
        size = 2 * n; hop = max(1, Int(rate / 24))
        let per = Double(Stage.bands) / 10, border = Int(3 * per)            // 160 Hz
        looks = [(2 * n, 0..<border), (n, border..<Stage.bands)].map { n, own in
            // a bin has a width; it is shared out among the bands it covers
            var parts: [(bin: Int, band: Int, share: Double)] = []
            let df = rate / Double(n)
            for b in own {
                let f0 = 20 * pow(2, Double(b) / per), f1 = 20 * pow(2, Double(b + 1) / per)
                let first = max(1, Int((f0 / df).rounded())), last = min(n / 2 - 1, Int((f1 / df).rounded()))
                guard first <= last else { continue }
                for k in first...last { let share = min(f1, (Double(k) + 0.5) * df) - max(f0, (Double(k) - 0.5) * df); if share > 0 { parts.append((k, b, share / df)) } }
            }
            return Look(size: n, setup: vDSP.FFT(log2n: vDSP_Length(log2(Double(n)).rounded()), radix: .radix2, ofType: DSPSplitComplex.self)!,
                        window: vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false), scale: 2 / (Double(n) * Double(n) * 0.375 * 4), parts: parts)
        }
        // from the share of the right channel in the power to a place; equal steps of the pan angle
        place = (0...512).map { i in let share = Double(i) / 512, angle = atan2(share.squareRoot(), (1 - share).squareRoot()) / (.pi / 2); return min(Stage.places - 1, Int(angle * Double(Stage.places))) }
    }

    /// One character per cell, from '0' (−72 dB or less) upwards in steps of 1 dB; row by row from the lowest band, left to right.
    static func text(_ p: [Double], _ parts: Double = 1) -> String {
        String(decoding: p.map { v in v > 0 ? UInt8(48 + max(0, min(74, (10 * log10(v / parts) - Stage.floor).rounded()))) : 48 }, as: UTF8.self)
    }

    func feed(_ l: [Float], _ r: [Float], peak: Float, momentary: () -> Double) {
        left += l; right += r; top = max(top, peak)
        var i = 0
        while left.count - i >= size {
            let f = field(i), new = (i + size - hop)..<(i + size)
            // left against right over about a third of a second, as a correlation meter shows it
            let keep = 0.88; sums.ll = sums.ll * keep + Double(vDSP.sumOfSquares(left[new])); sums.rr = sums.rr * keep + Double(vDSP.sumOfSquares(right[new])); sums.lr = sums.lr * keep + Double(vDSP.dot(left[new], right[new]))
            let both = (sums.ll * sums.rr).squareRoot(), c = both > Double(hop) * 1e-6 ? sums.lr / both : .nan
            fed += hop; i += hop; count += 1; parts += 1
            for k in 0..<f.count { second[k] += f[k] }
            frames.append(Frame(n: count, time: Double(fed) / rate, momentary: momentary(), peak: 20 * log10(max(Double(top), 1e-6)), correlation: c, field: Stage.text(f)))
            if fed / Int(rate) > at { at += 1; seconds.append(Stage.text(second, Double(max(1, parts)))); second = [Double](repeating: 0, count: second.count); parts = 0 }
        }
        if i > 0 { left.removeFirst(i); right.removeFirst(i); top = 0 }
        if frames.count > 72 { frames.removeFirst(frames.count - 72) }
    }

    private func power(_ x: ArraySlice<Float>, _ look: Look) -> [Float] {
        let w = vDSP.multiply(x, look.window), half = look.size / 2
        var re = [Float](repeating: 0, count: half), im = re, out = re
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
            var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
            w.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half)) }
            look.setup.forward(input: split, output: &split)
            vDSP.squareMagnitudes(split, result: &out)
        } }
        return out
    }
    private func field(_ i: Int) -> [Double] {
        var out = [Double](repeating: 0, count: Stage.bands * Stage.places)
        for look in looks {                                              // both end at the same moment
            let now = (i + size - look.size)..<(i + size), l = power(left[now], look), r = power(right[now], look)
            for (k, b, share) in look.parts {
                let s = l[k] + r[k]
                guard s > 0, s.isFinite else { continue }
                out[b * Stage.places + place[max(0, min(512, Int(r[k] / s * 512)))]] += Double(s) * look.scale * share
            }
        }
        return out
    }

    func since(_ n: Int) -> [[String: Any]] {
        frames.filter { $0.n > n }.map { ["n": $0.n, "t": ($0.time * 100).rounded() / 100, "m": ($0.momentary * 10).rounded() / 10, "p": ($0.peak * 10).rounded() / 10, "c": $0.correlation.isFinite ? ($0.correlation * 100).rounded() / 100 : NSNull(), "f": $0.field] }
    }
}
