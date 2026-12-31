import Accelerate
import AppKit
import Metal
import MetalKit

/// How the analyzer looks; remembered between starts.
struct AnalyzerLook: Codable, Equatable {
    /// What a curve shows of a signal; the last two are two curves at once.
    enum Sides: String, Codable, CaseIterable {
        case both, mid, side, left, right, ms, lr
        var name: String { [.both: "Stereo", .mid: "Mid", .side: "Side", .left: "Left", .right: "Right", .ms: "M/S", .lr: "L/R"][self]! }
        var parts: [Curves.Part] { [.both: [.all], .mid: [.middle], .side: [.side], .left: [.left], .right: [.right], .ms: [.middle, .side], .lr: [.left, .right]][self]! }
    }
    var sides = Sides.both, energy = true, hold = true, peaks = true, rainbow = true
    var stereo = true, meters = true, scope = true, onTop = true, autoClear = true
    var detail = "high", slope = 0.0, fall = 0.15, smooth = 0.0, range = 80.0, reference = "", source = "live"
    var loudness = true, list = true, target = -14.0                     // a target of 0 is none
    /// What is shown beside each other, and how wide; `low`: how much of the height the lower row has where there is no room beside.
    var plot = true, corr = true, stereoWide = 118.0, levelsWide = 148.0, loudWide = 270.0, low = 0.45, loudScale = "fit", polar = false
    /// The marked frequencies: those that stand out now, or on average.
    var peaksNow = true
    /// A click takes hold of a curve instead of marking a peak.
    var pick = false
    /// Every line on a plane of its own, one behind the other, and from where that is looked at.
    var solid = false, camera = Spectrum3D.Camera.standard
    /// What an older version has saved lacks the newer fields: those keep what they are here.
    static func read(_ d: Data?) -> AnalyzerLook {
        guard let d, let saved = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let own = try? JSONEncoder().encode(AnalyzerLook()),
              var all = try? JSONSerialization.jsonObject(with: own) as? [String: Any] else { return AnalyzerLook() }
        all.merge(saved) { $1 }
        return (try? JSONSerialization.data(withJSONObject: all)).flatMap { try? JSONDecoder().decode(AnalyzerLook.self, from: $0) } ?? AnalyzerLook()
    }
}
/// How the picture is divided: the curves take what the others leave.
struct AnalyzerPanes {
    enum Pane: CaseIterable { case stereo, levels, loud }
    static let gap: CGFloat = 6, plotLeast: CGFloat = 300
    static func least(_ p: Pane) -> CGFloat { p == .stereo ? 80 : p == .levels ? 116 : 190 }
    static func key(_ p: Pane) -> WritableKeyPath<AnalyzerLook, Double> { p == .stereo ? \.stereoWide : p == .levels ? \.levelsWide : \.loudWide }
    var plot: CGFloat = 0, list: [(pane: Pane, wide: CGFloat)] = [], below = false

    init(_ w: CGFloat, _ h: CGFloat, _ look: AnalyzerLook) {
        let g = AnalyzerPanes.gap, chosen = Pane.allCases.filter { $0 == .stereo ? look.stereo : $0 == .loud ? look.loudness : look.meters || look.corr || look.scope || look.polar }
        var l = chosen.map { ($0, max(AnalyzerPanes.least($0), min(900, CGFloat(look[keyPath: AnalyzerPanes.key($0)])))) }
        let all = max(0, w - 2 * g)
        /// Every pane as wide as it should be, else narrower, else one less.
        func fit(_ room: CGFloat, _ drop: [Pane]) {
            var drop = drop
            while !l.isEmpty {
                let free = room - g * CGFloat(l.count - 1), want = l.reduce(0) { $0 + $1.1 }, low = l.reduce(0) { $0 + AnalyzerPanes.least($1.0) }
                if want <= free { return }
                if low <= free { l = l.map { let m = AnalyzerPanes.least($0.0); return ($0.0, m + ($0.1 - m) * (free - low) / max(1, want - low)) }; return }
                guard !drop.isEmpty else { l = []; return }
                let p = drop.removeFirst(); l.removeAll { $0.0 == p }
            }
        }
        /// Nothing else beside them: they share all of it.
        func fill() { let free = all - g * CGFloat(l.count - 1), want = l.reduce(0) { $0 + $1.1 }; l = l.map { ($0.0, $0.1 / max(1, want) * free) } }
        if !look.plot && !l.isEmpty { fit(all, [.stereo, .levels, .loud]); fill() }
        else if w < 480 {
            // narrow and high, as over Live's browser: the others go below the curves
            if h >= 400 { l.removeAll { $0.0 == .stereo }; fit(all, [.levels, .loud]); fill(); below = !l.isEmpty } else { l = [] }
            plot = all
        } else {
            fit(all - AnalyzerPanes.plotLeast - g, [.stereo, .loud, .levels])
            plot = all - l.reduce(0) { $0 + $1.1 + g }
        }
        list = l.map { (pane: $0.0, wide: $0.1) }
    }
}
/// A snapshot as it lies in the picture: powers, one curve for each side it shows.
struct AnalyzerStill { let number: Int, name: String, tint: SIMD4<Float>, energy: [[Float]], hold: [[Float]], offset: Double, smooth: Double }
/// One of the two curves that are taken from each other.
struct AnalyzerSide { let number: Int, name: String, tint: SIMD4<Float>, sides: AnalyzerLook.Sides, offset: Double, smooth: Double, energy: (Curves.Part) -> [Float] }
enum Difference {
    /// `a` minus `b` in dB for every filter; not a number where there is next to nothing in both, 60 dB below their loudest.
    static func of(_ a: [Float], _ b: [Float]) -> [Float] {
        guard a.count == b.count, let ta = a.max(), let tb = b.max(), ta > -100, tb > -100 else { return [] }
        return a.indices.map { a[$0] > ta - 60 || b[$0] > tb - 60 ? a[$0] - b[$0] : .nan }
    }
    /// So many dB up and down that nearly all of it can be seen, and never less than before.
    static func span(_ d: [Float], from: Double) -> Double {
        let v = d.filter { !$0.isNaN }.map(abs).sorted(); guard !v.isEmpty else { return from }
        var s = from; while s < 48, Double(v[min(v.count - 1, v.count * 97 / 100)]) > s { s *= 2 }
        return s
    }
}
/// The part of the scale the loudness is drawn on. It starts around the target and grows with the music, in steps, so that it stands still.
struct LoudScale: Equatable {
    var hi = -5.0, lo = -29.0
    static func start(_ target: Double, _ kind: String) -> LoudScale {
        let t = target < 0 ? target : -14
        return kind == "whole" ? LoudScale(hi: 0, lo: -60) : kind == "near" ? LoudScale(hi: min(0, t + 6), lo: t - 12) : LoudScale(hi: min(0, t + 9), lo: t - 15)
    }
    mutating func grow(_ rows: [[Float]]) {
        for h in rows where h.count == 600 {
            if let top = h.lastIndex(where: { $0 > 0.01 }) { while hi < 0, Double(top) / 10 - 60 > hi - 0.5 { hi = min(0, hi + 3) } }
            // the quietest fiftieth may stay below
            var left = h.reduce(0, +) / 50; let foot = h.firstIndex { left -= $0; return left < 0 } ?? 0
            while lo > -60, Double(foot) / 10 - 60 < lo { lo = max(-60, lo - 3) }
        }
    }
}
/// How the sound is spread over the directions of the stereo picture: 0 the middle, a quarter to the left the left side alone, half around left against right.
struct Polar {
    static let count = 96, floor: Float = 48                    // from the middle of the circle, −48 dB, to its edge, 0 dB
    /// The average power that comes from each direction, over the last 0.3 seconds, and the highest sample there has been.
    private(set) var now = [Float](repeating: 0, count: count), top = [Float](repeating: 0, count: count)
    private var fresh = true, sums = [Float](repeating: 0, count: count)
    mutating func clear() { self = Polar() }
    mutating func rest() { for i in now.indices { now[i] = 0 } }
    /// The last moments of the sound, `seconds` after the ones before.
    mutating func take(_ l: [SIMD2<Float>], seconds: Double) {
        guard !l.isEmpty else { return }
        let n = Float(Polar.count), k = fresh ? 1 : Float(1 - exp(-seconds / 0.3)), one = 1 / Float(l.count); fresh = false
        sums.withUnsafeMutableBufferPointer { sums in top.withUnsafeMutableBufferPointer { top in
            for i in sums.indices { sums[i] = 0 }
            for v in l {
                let a = max(abs(v.x), abs(v.y)); guard a > 1e-4 else { continue }
                // a sound and its opposite are the same direction, so the angle counts twice
                let w = atan2(v.x * v.x - v.y * v.y, 2 * v.x * v.y) / (2 * .pi), i = Int((w < 0 ? w + 1 : w) * n + 0.5) % Polar.count
                sums[i] += a * a; if a > top[i] { top[i] = a }
            }
        } }
        for i in now.indices { now[i] += (sums[i] * one - now[i]) * k }
    }
    /// From the middle, 0, to the edge, 1; neighbours softened a little.
    static func shape(_ power: [Float]) -> [Float] {
        let n = power.count
        return power.indices.map { let p = power[($0 + n - 1) % n] * 0.25 + power[$0] * 0.5 + power[($0 + 1) % n] * 0.25; return p > 0 ? min(1, max(0, 1 + 10 * log10(p) / floor)) : 0 }
    }
}
/// A track as it lies over the others, in its own colour.
struct AnalyzerLayer { let number: Int, name: String, tint: SIMD4<Float>, strand: Strand, offset: Double; var smooth = 0.0, sides = AnalyzerLook.Sides.both, id = "", above: [String] = [] }
/// How much of a track's loudness the others take away. Nothing of it is our own: the model of partial loudness by Moore, Glasberg and Baer
/// (J. Audio Eng. Soc. 45, 1997, equations 17 to 20) with ear, filters and frequency scale of ANSI S3.4-2007, as the open github.com/deeuu/loudness describes them.
/// What is shown, the loudness alone less the loudness beside the others, is what masking meters call loudness loss.
enum Masking {
    struct Place: Equatable { var from: Double, to: Double, who: Int, by: Int }
    /// The model needs to know how loud it is listened to: −20 dBFS as 83 dB SPL, the level mixing rooms are set to.
    static let playback = 103.0
    static let count = 75, pool = 8
    static func hz(_ cam: Double) -> Double { (pow(10, cam / 21.366) - 1) / 0.004368 }
    static func cam(_ hz: Double) -> Double { 21.366 * log10(0.004368 * hz + 1) }
    static let middles = (0..<count).map { hz(1.8 + Double($0) / 2) }, edges = (0...count).map { max(20, hz(1.55 + Double($0) / 2)) }
    /// The spectrum in parts of 1/24 octave.
    static let parts = (0..<FilterBank.count / pool).map { FilterBank.hz((Double($0) + 0.5) * Double(pool) - 0.5) }
    private static func table(_ x: [Double], _ y: [Double], _ f: Double) -> Double {
        guard f > x[0] else { return y[0] }; guard let i = x.firstIndex(where: { $0 >= f }) else { return y.last! }
        return y[i - 1] + (y[i] - y[i - 1]) * log(f / x[i - 1]) / log(x[i] / x[i - 1])
    }
    /// From the free field in front of the head to the inner ear, in dB.
    private static let ear: [Double] = {
        let f: [Double] = [20, 25, 31.5, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500, 630, 750, 800, 1000, 1250, 1500, 1600, 2000, 2500, 3000, 3150, 4000, 5000, 6000, 6300, 8000, 9000, 10000, 11200, 12500, 14000, 15000, 16000, 18000, 20000]
        let outer: [Double] = [0, 0, 0, 0, 0, 0, 0, 0, 0.1, 0.3, 0.5, 0.9, 1.4, 1.6, 1.7, 2.5, 2.7, 2.6, 2.6, 3.2, 5.2, 6.6, 12, 16.8, 15.3, 15.2, 14.2, 10.7, 7.1, 6.4, 1.8, -0.9, -1.6, 1.9, 4.9, 2, -2, 2.5, 2.5, 2.5]
        let middle: [Double] = [-39.6, -32, -25.85, -21.4, -18.5, -15.9, -14.1, -12.4, -11, -9.6, -8.3, -7.4, -6.2, -4.8, -3.8, -3.3, -2.9, -2.6, -2.6, -4.5, -5.4, -6.1, -8.5, -10.4, -7.3, -7, -6.6, -7, -9.2, -10.2, -12.2, -10.8, -10.1, -12.7, -15, -18.2, -23.8, -32.3, -45.5, -50]
        return parts.map { table(f, zip(outer, middle).map(+), $0) }
    }()
    /// Of every band: the threshold in quiet, the ratio to a masker at which a sound is just heard, and the shape of the compression.
    private static let shape: [(quiet: Float, k: Float, g: Float, a: Float, alpha: Float)] = middles.map { f in
        let x: [Double] = [50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500, 630, 750, 1000]
        let quiet = table(x, [28.2539, 23.709, 19.3287, 15.7288, 12.6818, 9.9515, 8.0098, 6.496, 5.3017, 4.3888, 3.73, 3.73, 3.73, 3.73], f)
        let k = table(x, [13.5041, 10.0394, 7.1253, 4.9186, 3.127, 1.5425, 0.4028, -0.5127, -1.2692, -1.8837, -2.328, -2.67, -2.8507, -3], f)
        let a = table(x, [8.8473, 7.7117, 6.8734, 6.2441, 5.7643, 5.3963, 5.1717, 5.0115, 4.8876, 4.7893, 4.721, 4.721, 4.721, 4.721], f)
        let alpha = table(x, [0.2652, 0.2507, 0.2377, 0.2278, 0.22, 0.2134, 0.209, 0.2057, 0.2031, 0.2013, 0.2, 0.2, 0.2, 0.2], f)
        return (Float(pow(10, quiet / 10)), Float(pow(10, k / 10)), Float(pow(10, (3.73 - quiet) / 10)), Float(a), Float(alpha))
    }
    /// The filters lie closer than they are wide: the power in each part, every sound counted once, as it reaches the inner ear.
    static func power(_ p: [Float], _ d: FilterBank.Detail) -> [Float] {
        parts.indices.map { i in
            let hz = parts[i], sum = p[i * pool..<(i + 1) * pool].reduce(0, +)
            return sum * Float(hz * log(2) / Double(FilterBank.perOctave) / d.width(hz) * pow(10, (playback + ear[i]) / 10))
        }
    }
    /// What the filters of the ear pass on of each track. They get wider with the level of everything that sounds, `all`.
    static func excite(_ e: [[Float]], all: [Float]) -> [[Float]] {
        let cams = parts.map(cam), level = parts.indices.map { i -> Double in
            var sum: Float = 0; for j in max(0, i - 40)...min(parts.count - 1, i + 40) where abs(cams[j] - cams[i]) <= 0.5 { sum += all[j] }
            return max(-100, 10 * log10(Double(max(sum, 1e-10)))) - 51
        }
        let one = 4000 / (24.673 * (4.368 + 1))
        var out = e.map { _ in [Float](repeating: 0, count: count) }
        for b in 0..<count {
            let f = middles[b], p = 4 * f / (24.673 * (0.004368 * f + 1))
            for i in parts.indices {
                let g = (parts[i] - f) / f; if g > 2 { break }
                let x = g < 0 ? -max(0.1, p - 0.35 * p / one * level[i]) * g : p * g
                guard x < 20 else { continue }
                let w = Float((1 + x) * exp(-x)); for t in e.indices { out[t][b] += w * e[t][i] }
            }
        }
        return out
    }
    /// The loudness of a sound in one band beside a noise.
    static func loudness(_ sound: Float, beside noise: Float, _ b: Int) -> Float {
        guard sound > 1e-10 else { return 0 }
        let s = shape[b], heard = s.k * noise + s.quiet, c: Float = 0.046871, low = pow(s.a, s.alpha)
        func f(_ e: Float) -> Float { sound + noise > 1e10 ? pow(e / 1.04e6, 0.5) : pow(e * s.g + s.a, s.alpha) - low }
        let quiet = pow(s.quiet * s.g + s.a, s.alpha) - low
        if sound >= heard { return max(0, c * (f(sound + noise) - (f(noise + heard) - quiet) * pow(heard / sound, 0.3))) }
        return c * pow(2 * sound / (sound + heard), 1.5) * quiet / (f(noise + heard) - f(noise)) * (f(sound + noise) - f(noise))
    }
    /// For every track the loudness of its bands alone, and how much of it is lost beside the others. `others`: which tracks count against it.
    static func of(_ e: [[Float]], others: [[Int]]) -> (loud: [[Float]], lost: [[Float]], heard: [[Float]]) {
        guard !e.isEmpty else { return ([], [], []) }
        let x = excite(e, all: e.dropFirst().reduce(e[0]) { vDSP.add($0, $1) })
        let loud = x.map { t in t.indices.map { loudness(t[$0], beside: 0, $0) } }
        return (loud, x.indices.map { k in (0..<count).map { b in
            let n = others[k].reduce(Float(0)) { $0 + x[$1][b] }
            return n > 0 ? max(0, loud[k][b] - loudness(x[k][b], beside: n, b)) : 0
        } }, x)
    }
    /// What counts against each track: not the group it is in or the tracks in it, for that is the same sound; and of a group and a track in it only the group.
    static func others(_ l: [AnalyzerLayer]) -> [[Int]] {
        l.indices.map { k in
            let free = l.indices.filter { $0 != k && !l[$0].above.contains(l[k].id) && !l[k].above.contains(l[$0].id) }
            return free.filter { j in !free.contains { l[j].above.contains(l[$0].id) } }
        }
    }
}
/// The loss over the last seconds: a kick that hides the bass for a moment is not the same as one that always does.
struct Masked {
    static let seconds = 3.0
    private var loud: [[Float]] = [], lost: [[Float]] = [], heard: [[Float]] = [], others: [[Int]] = []
    var isEmpty: Bool { loud.isEmpty }
    /// `e`: the power of every track; `k`: how much this moment counts.
    mutating func take(_ e: [[Float]], _ o: [[Int]], _ k: Float) {
        let n = Masking.of(e, others: o); others = o
        guard loud.count == e.count else { loud = n.loud; lost = n.lost; heard = n.heard; return }
        func mix(_ a: inout [[Float]], _ b: [[Float]]) { for i in a.indices { for j in a[i].indices { a[i][j] += (b[i][j] - a[i][j]) * k } } }
        mix(&loud, n.loud); mix(&lost, n.lost); mix(&heard, n.heard)
    }
    /// 0 … 1 for every band: the loudness lost, beside the loudest band of the same track; and whose it is.
    var rows: [(value: Float, who: Int)] {
        // 0.003 sone is the threshold of hearing: half a step of the scale, two ears
        let most = loud.map { $0.reduce(0, +) > 0.003 ? $0.max() ?? 0 : 0 }
        return isEmpty ? [] : (0..<Masking.count).map { b in loud.indices.map { (most[$0] > 0 ? lost[$0][b] / most[$0] : 0, $0) }.max { $0.0 < $1.0 }! }
    }
    /// The three places with the most, low to high.
    var places: [Masking.Place] {
        let r = rows; var found: [(Masking.Place, Float)] = [], b = 0
        while b < r.count {
            guard r[b].value > 0.4 else { b += 1; continue }
            var e = b, sum: Float = 0; let who = r[b].who
            while e < r.count, r[e].value > 0.4, r[e].who == who { sum += r[e].value; e += 1 }
            let by = others[who].max { x, y in heard[x][b..<e].reduce(0, +) < heard[y][b..<e].reduce(0, +) } ?? who
            found.append((.init(from: Masking.edges[b], to: Masking.edges[e], who: who, by: by), sum)); b = e
        }
        return found.sorted { $0.1 > $1.1 }.prefix(3).map(\.0).sorted { $0.from < $1.from }
    }
}
/// A curve to compare with: how loud every sixth of an octave from 20 Hz is, where a flat line is pink noise.
struct AnalyzerReference {
    let name: String, db: [Float], own: Bool
    /// What a filter shows of it.
    func level(_ band: Double, _ d: FilterBank.Detail) -> Double {
        let hz = FilterBank.hz(band), p = min(Double(db.count - 1), max(0, band / 32 - 0.5)), k = min(db.count - 2, Int(p))
        // a filter in the bass is wider than its part of the octave and takes in more of a mix
        return Double(db[k]) + Double(db[k + 1] - db[k]) * (p - Double(k)) + 10 * log10(d.width(hz) / hz)
    }
    /// How far it has to be moved to be as loud as the music, from 60 Hz to 10 kHz: only the balance counts.
    static func lift(_ v: [Double], to e: [Float], step: Int) -> Double {
        let use = (Int(FilterBank.band(60)) / step..<Int(FilterBank.band(10000)) / step)
        return use.reduce(0) { $0 + Double(e[$1 * step]) - v[$1] } / Double(use.count)
    }
}

/// Where a frequency and a level are on the picture, in points from the top left.
struct AnalyzerScale {
    var box = CGRect.zero, lo = 0.0, hi = Double(FilterBank.count - 1), range = 80.0
    static let whole = Double(FilterBank.count - 1)
    func x(_ hz: Double) -> CGFloat { box.minX + box.width * (FilterBank.band(hz) - lo) / (hi - lo) }
    func hz(_ x: CGFloat) -> Double { FilterBank.hz(lo + Double((x - box.minX) / box.width) * (hi - lo)) }
    func y(_ db: Double) -> CGFloat { box.minY + box.height * min(1, max(0, -db / range)) }
    /// Closer or further, around one place that stays where it is; never less than half an octave, never more than all of it.
    mutating func zoom(_ by: Double, at x: CGFloat) {
        let u = Double((x - box.minX) / box.width), b = lo + u * (hi - lo), w = min(AnalyzerScale.whole, max(96, (hi - lo) / by))
        lo = b - u * w; hi = lo + w; settle()
    }
    /// 0 shows all of it, 1 the least; set, the middle stays where it is.
    var closeness: Double {
        get { log(AnalyzerScale.whole / (hi - lo)) / log(AnalyzerScale.whole / 96) }
        set { zoom((hi - lo) / (AnalyzerScale.whole * pow(96 / AnalyzerScale.whole, newValue)), at: box.midX) }
    }
    mutating func move(_ points: CGFloat) { let d = Double(points / box.width) * (hi - lo); lo += d; hi += d; settle() }
    private mutating func settle() { let w = hi - lo; lo = min(max(0, lo), AnalyzerScale.whole - w); hi = lo + w }
    static let lines: [(Double, String?)] = [20, 30, 40, 50, 60, 70, 80, 90, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 2000, 3000, 4000, 5000, 6000, 7000, 8000, 9000, 10000, 20000].map { f in
        ([20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000].contains(f)) ? (f, f < 1000 ? "\(Int(f))" : "\(Int(f / 1000))k") : (f, nil)
    }
    static func note(_ hz: Double) -> String {
        let n = 69 + 12 * log2(hz / 440), k = Int(n.rounded()), c = Int(((n - Double(k)) * 100).rounded())
        return "\(["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"][((k % 12) + 12) % 12])\(k / 12 - 1)\(c == 0 ? "" : c > 0 ? " +\(c)" : " −\(-c)")"
    }
}

/// Draws everything that moves on the graphics chip: the curves, the stereo picture, the levels and the scope.
final class AnalyzerRenderer {
    struct Curve { enum Kind { case fill, line, dash }; let kind: Kind, db: [Float], width: Float, alpha: Float, tint: SIMD4<Float>? }
    struct Vertex { var at: SIMD2<Float>, color: SIMD4<Float> }
    /// The scope: left and right as they came, oldest first. Where they belong is worked out on the graphics chip.
    struct Trace { var points: [SIMD2<Float>], at: SIMD2<Float>, gain: Float }
    /// How often every loudness came up, 600 steps from −60 to 0, beside its bar; from `target` on it has the other colour.
    struct Spread { var values: [Float], x: Float, wide: Float, top: Float, foot: Float, hi: Float, lo: Float, target: Float, low: SIMD4<Float>, high: SIMD4<Float> }
    private struct Beam { var size: SIMD2<Float>, at: SIMD2<Float>, gain: Float, count: UInt32 }
    private struct Hill { var size: SIMD2<Float>, x: Float, wide: Float, top: Float, foot: Float, hi: Float, lo: Float, target: Float, from: UInt32, low: SIMD4<Float>, high: SIMD4<Float> }
    private struct Uniform { var size = SIMD2<Float>.zero, view = SIMD2<Float>.zero, box = SIMD4<Float>.zero, tint = SIMD4<Float>.zero, range: Float = 0, slope: Float = 0, width: Float = 0, alpha: Float = 0, dash: Float = 0, rainbow: Float = 0, count: UInt32 = 0, foot: Float = 0 }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float2 size, view; float4 box, tint; float range, slope, width, alpha, dash, rainbow; uint count; float foot; };
    struct V { float2 at; float4 color; };
    struct P { float4 pos [[position]]; float4 color; float along; float across; };
    static float3 hue(float band) {
        const float3 c[8] = { float3(1, .30, .30), float3(1, .42, .30), float3(1, .64, .26), float3(1, .85, .32), float3(.33, .90, .54), float3(.30, .82, 1), float3(.50, .60, 1), float3(.76, .52, 1) };
        const float s[8] = { 0, 260, 560, 860, 1200, 1500, 1690, 1900 };
        for (int i = 1; i < 8; i++) if (band < s[i]) return mix(c[i - 1], c[i], saturate((band - s[i - 1]) / (s[i] - s[i - 1])));
        return c[7];
    }
    static float2 place(device const float *db, int i, constant U &u) {
        i = clamp(i, 0, int(u.count) - 1);
        const float v = db[i] + u.slope * (float(i) - 1083.6) / 192;
        return float2(u.box.x + u.box.z * (float(i) - u.view.x) / (u.view.y - u.view.x), u.box.y + u.box.w * clamp(-v / u.range, 0.0, 1.0));
    }
    static float4 clip(float2 p, constant U &u) { return float4(p.x / u.size.x * 2 - 1, 1 - p.y / u.size.y * 2, 0, 1); }
    vertex P fill(uint id [[vertex_id]], device const float *db [[buffer(0)]], constant U &u [[buffer(1)]]) {
        const int i = id / 2; float2 p = place(db, i, u); const float h = 1 - (p.y - u.box.y) / u.box.w;
        const bool foot = id & 1; if (foot) p.y = u.box.y + u.box.w;
        return P { clip(p, u), float4(mix(u.tint.rgb, hue(i), u.rainbow), foot ? u.foot : mix(u.foot, u.alpha, saturate(h * 1.6))), 0 };
    }
    vertex P line(uint id [[vertex_id]], device const float *db [[buffer(0)]], constant U &u [[buffer(1)]], device const float *way [[buffer(2)]]) {
        const int i = id / 2; const float2 a = place(db, i - 1, u), b = place(db, i, u), c = place(db, i + 1, u);
        float2 d = c - a; d /= max(length(d), 1e-4);
        // half a point more to both sides, where the line fades out: as thick on a flank as on a plain, and without steps
        const float side = (u.width * .5 + .5) * ((id & 1) ? 1 : -1);
        return P { clip(b + float2(-d.y, d.x) * side, u), float4(mix(u.tint.rgb, hue(i), u.rainbow), b.y > u.box.y + u.box.w - .5 ? 0 : u.alpha), u.dash > 0 ? way[i] : 0, side };
    }
    fragment float4 paint(P p [[stage_in]], constant U &u [[buffer(1)]]) {
        float a = p.color.a;
        if (u.width > 0) a *= saturate(u.width * .5 + .5 - abs(p.across));
        if (u.dash > 0) { const float t = abs(fract(p.along / u.dash) - .5) * u.dash; a *= saturate(u.dash * .31 - t + .5); }
        return float4(p.color.rgb * a, a);
    }
    vertex P flat_v(uint id [[vertex_id]], device const V *v [[buffer(0)]], constant U &u [[buffer(1)]]) { return P { clip(v[id].at, u), v[id].color, 0 }; }
    fragment float4 flat_f(P p [[stage_in]]) { return float4(p.color.rgb * p.color.a, p.color.a); }

    static float4 spot(float2 p, float2 size) { return float4(p.x / size.x * 2 - 1, 1 - p.y / size.y * 2, 0, 1); }
    struct T { float2 size, at; float gain; uint count; };
    vertex P trace_v(uint id [[vertex_id]], device const float2 *x [[buffer(0)]], constant T &t [[buffer(1)]]) {
        // up is the middle; the newest is the brightest, old traces stay as a haze
        const float2 v = x[id]; const float n = float(id) / float(t.count);
        return P { spot(t.at + float2(v.y - v.x, -v.x - v.y) * t.gain, t.size), float4(1, .72, .40, .08 + .72 * n * n * n), 0 };
    }
    struct S { float2 size; float x, wide, top, foot, hi, lo, target; uint from; float4 low, high; };
    struct H { float4 pos [[position]]; float level; };
    vertex H hill_v(uint id [[vertex_id]], device const float *h [[buffer(0)]], constant S &s [[buffer(1)]]) {
        const uint i = s.from + id / 2; const float v = -60 + (float(i) + .5) / 10, w = h[i] > .002 ? max(1.0, s.wide * h[i]) : 0;
        return H { spot(float2(s.x + ((id & 1) ? w : 0), s.top + (s.foot - s.top) * saturate((s.hi - v) / (s.hi - s.lo))), s.size), v };
    }
    fragment float4 hill_f(H p [[stage_in]], constant S &s [[buffer(1)]]) { const float4 c = p.level >= s.target ? s.high : s.low; return float4(c.rgb * c.a, c.a); }
    struct L { float2 at, uv; float4 color; };
    struct G { float4 pos [[position]]; float2 uv; float4 color; };
    vertex G letter_v(uint id [[vertex_id]], device const L *v [[buffer(0)]], constant float2 &size [[buffer(1)]]) { return G { spot(v[id].at, size), v[id].uv, v[id].color }; }
    fragment float4 letter_f(G p [[stage_in]], texture2d<float> store [[texture(0)]]) {
        constexpr sampler s(coord::pixel, filter::linear);
        const float a = store.sample(s, p.uv).r * p.color.a; return float4(p.color.rgb * a, a);
    }
    """

    /// Coloured shapes, in points.
    struct Shapes {
        var solid: [Vertex] = [], lines: [Vertex] = []
        /// Empty again, but keeps its room: sixty times a second nothing new has to be asked for.
        mutating func reset() { solid.removeAll(keepingCapacity: true); lines.removeAll(keepingCapacity: true) }
        private mutating func four(_ a: Vertex, _ b: Vertex, _ c: Vertex, _ d: Vertex) { solid.append(a); solid.append(b); solid.append(c); solid.append(b); solid.append(d); solid.append(c) }
        mutating func rect(_ r: CGRect, _ c: SIMD4<Float>, _ low: SIMD4<Float>? = nil) {
            let a = SIMD2(Float(r.minX), Float(r.minY)), b = SIMD2(Float(r.maxX), Float(r.maxY)), d = low ?? c
            four(Vertex(at: a, color: c), Vertex(at: SIMD2(b.x, a.y), color: c), Vertex(at: SIMD2(a.x, b.y), color: d), Vertex(at: b, color: d))
        }
        mutating func strip(_ l: [(SIMD2<Float>, SIMD2<Float>, SIMD4<Float>, SIMD4<Float>)]) {
            guard l.count > 1 else { return }
            for i in 1..<l.count { let p = l[i - 1], q = l[i]; four(Vertex(at: p.0, color: p.2), Vertex(at: p.1, color: p.3), Vertex(at: q.0, color: q.2), Vertex(at: q.1, color: q.3)) }
        }
        mutating func line(_ a: CGPoint, _ b: CGPoint, _ c: SIMD4<Float>) { line(SIMD2(Float(a.x), Float(a.y)), SIMD2(Float(b.x), Float(b.y)), c) }
        mutating func line(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD4<Float>) { lines.append(Vertex(at: a, color: c)); lines.append(Vertex(at: b, color: c)) }
    }
    static func hue(_ band: Double) -> SIMD3<Float> {
        let c: [SIMD3<Float>] = [[1, 0.30, 0.30], [1, 0.42, 0.30], [1, 0.64, 0.26], [1, 0.85, 0.32], [0.33, 0.90, 0.54], [0.30, 0.82, 1], [0.50, 0.60, 1], [0.76, 0.52, 1]], s = [0.0, 260, 560, 860, 1200, 1500, 1690, 1900]
        guard let i = s.indices.dropFirst().first(where: { band < s[$0] }) else { return c[7] }
        let t = Float(max(0, (band - s[i - 1]) / (s[i] - s[i - 1])))
        return c[i - 1] + (c[i] - c[i - 1]) * t
    }

    let device: MTLDevice
    private let queue: MTLCommandQueue, fill: MTLRenderPipelineState, line: MTLRenderPipelineState, flat: MTLRenderPipelineState, thread: MTLRenderPipelineState, hill: MTLRenderPipelineState, letter: MTLRenderPipelineState
    let letters: Letters
    private let free = DispatchSemaphore(value: 3)
    private var pool: [[String: MTLBuffer]] = [[:], [:], [:]], turn = 0
    static let format = MTLPixelFormat.bgra8Unorm, samples = 4
    private lazy var planes = Spectrum3D(device: device, pixelFormat: AnalyzerRenderer.format, sampleCount: AnalyzerRenderer.samples)

    init?(_ device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let q = device.makeCommandQueue(), let lib = try? device.makeLibrary(source: AnalyzerRenderer.shader, options: nil) else { return nil }
        func pipe(_ v: String, _ f: String) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor(), a = d.colorAttachments[0]!
            d.vertexFunction = lib.makeFunction(name: v); d.fragmentFunction = lib.makeFunction(name: f); d.rasterSampleCount = AnalyzerRenderer.samples
            a.pixelFormat = AnalyzerRenderer.format; a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .one; a.sourceAlphaBlendFactor = .one; a.destinationRGBBlendFactor = .oneMinusSourceAlpha; a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let a = pipe("fill", "paint"), let b = pipe("line", "paint"), let c = pipe("flat_v", "flat_f"), let d = pipe("trace_v", "flat_f"), let h = pipe("hill_v", "hill_f"), let l = pipe("letter_v", "letter_f") else { return nil }
        self.device = device; queue = q; fill = a; line = b; flat = c; thread = d; hill = h; letter = l; letters = Letters(device)
    }
    /// How long the curve is up to every filter, in points: dashes measured along it are as long on a steep flank as on a plain.
    static func way(_ db: [Float], _ s: AnalyzerScale, _ slope: Double) -> [Float] {
        let dx = Float(s.box.width / (s.hi - s.lo)), high = Float(s.box.height), k = high / Float(s.range), tilt = Float(slope / 192)
        return [Float](unsafeUninitializedCapacity: db.count) { o, used in
            var sum: Float = 0, last: Float = 0
            for i in db.indices {
                let y = min(high, max(0, -(db[i] + tilt * (Float(i) - 1083.6)) * k)), dy = y - last
                if i > 0 { sum += (dx * dx + dy * dy).squareRoot() }; last = y; o[i] = sum
            }
            used = db.count
        }
    }
    private func buffer<T>(_ name: String, _ data: [T]) -> MTLBuffer? {
        guard !data.isEmpty else { return nil }
        let need = MemoryLayout<T>.stride * data.count
        if (pool[turn][name]?.length ?? 0) < need { pool[turn][name] = device.makeBuffer(length: need * 3 / 2, options: .storageModeShared) }
        guard let b = pool[turn][name] else { return nil }
        data.withUnsafeBytes { memcpy(b.contents(), $0.baseAddress!, need) }
        return b
    }
    /// `behind` is drawn before the curves, `front` after them. `size` in points; `pixels` of the target.
    func draw(_ pass: MTLRenderPassDescriptor, size: CGSize, pixels: CGSize, scale s: AnalyzerScale, slope: Double, behind: Shapes, curves: [Curve], space: Spectrum3D.Scene? = nil, front: Shapes, spreads: [Spread] = [], trace: Trace? = nil, show: MTLDrawable?, wait: Bool = false) {
        guard size.width > 0, let cb = queue.makeCommandBuffer(), let e = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
        free.wait(); turn = (turn + 1) % 3
        var u = Uniform()
        u.size = SIMD2(Float(size.width), Float(size.height)); u.view = SIMD2(Float(s.lo), Float(s.hi)); u.range = Float(s.range); u.slope = Float(slope); u.count = UInt32(FilterBank.count)
        u.box = SIMD4(Float(s.box.minX), Float(s.box.minY), Float(s.box.width), Float(s.box.height))
        func flats(_ x: Shapes, _ name: String) {
            e.setRenderPipelineState(flat); e.setVertexBytes(&u, length: MemoryLayout<Uniform>.stride, index: 1)
            for (kind, v, p) in [("s", x.solid, MTLPrimitiveType.triangle), ("l", x.lines, .line)] { if let b = buffer(name + kind, v) { e.setVertexBuffer(b, offset: 0, index: 0); e.drawPrimitives(type: p, vertexStart: 0, vertexCount: v.count) } }
        }
        let k = pixels.width / size.width, all = MTLScissorRect(x: 0, y: 0, width: Int(pixels.width), height: Int(pixels.height))
        flats(behind, "b")
        if let space { planes?.draw(e, space, turn: turn) }
        if s.box.width > 1, s.box.height > 1 {
            let x = max(0, Int(s.box.minX * k)), y = max(0, Int(s.box.minY * k))
            e.setScissorRect(MTLScissorRect(x: x, y: y, width: min(all.width - x, Int(s.box.width * k)), height: min(all.height - y, Int(s.box.height * k) + 1)))
            let from = max(0, Int(s.lo) - 2), n = min(FilterBank.count, Int(s.hi) + 4) - from
            for (i, c) in curves.enumerated() where c.db.count == FilterBank.count {
                guard let b = buffer("c\(i)", c.db) else { continue }
                u.alpha = c.alpha; u.foot = c.alpha * 0.18; u.width = c.width; u.dash = c.kind == .dash ? 7 : 0; u.rainbow = c.tint == nil ? 1 : 0; u.tint = c.tint ?? .zero
                e.setRenderPipelineState(c.kind == .fill ? fill : line); e.setVertexBuffer(b, offset: 0, index: 0)
                if c.kind != .fill { e.setVertexBuffer(c.kind == .dash ? buffer("w\(i)", AnalyzerRenderer.way(c.db, s, slope)) : b, offset: 0, index: 2) }
                e.setVertexBytes(&u, length: MemoryLayout<Uniform>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<Uniform>.stride, index: 1)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 2 * from, vertexCount: 2 * n)
            }
            e.setScissorRect(all)
        }
        for (i, h) in spreads.enumerated() where h.values.count == 600 {
            guard let b = buffer("h\(i)", h.values) else { continue }
            let from = max(0, Int((h.lo + 60) * 10)), to = min(599, Int((h.hi + 60) * 10)); guard to > from else { continue }
            var v = Hill(size: u.size, x: h.x, wide: h.wide, top: h.top, foot: h.foot, hi: h.hi, lo: h.lo, target: h.target, from: UInt32(from), low: h.low, high: h.high)
            e.setRenderPipelineState(hill); e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&v, length: MemoryLayout<Hill>.stride, index: 1); e.setFragmentBytes(&v, length: MemoryLayout<Hill>.stride, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 2 * (to - from + 1))
        }
        if let t = trace, t.points.count > 1, let b = buffer("t", t.points) {
            var v = Beam(size: u.size, at: t.at, gain: t.gain, count: UInt32(t.points.count))
            e.setRenderPipelineState(thread); e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&v, length: MemoryLayout<Beam>.stride, index: 1)
            e.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: t.points.count)
        }
        flats(front, "f")
        if let s = letters.store, let b = buffer("a", letters.vertices) {
            e.setRenderPipelineState(letter); e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&u.size, length: 8, index: 1); e.setFragmentTexture(s, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: letters.vertices.count)
        }
        e.endEncoding()
        if let show { cb.present(show) }
        cb.addCompletedHandler { [free] _ in free.signal() }
        cb.commit()
        if wait { cb.waitUntilCompleted() }
    }
    deinit { for _ in 0..<3 { free.wait() }; for _ in 0..<3 { free.signal() } }
}

/// The picture of the analyzer: curves on the left, stereo and levels on the right.
final class AnalyzerView: MTKView, MTKViewDelegate {
    private struct Frame {
        var live: [[Float]] = [], energy: [[Float]] = [], hold: [[Float]] = []
        var stage: [(at: Float, wide: Float, power: Float, against: Float)] = [], calm: [(at: Float, wide: Float, power: Float, against: Float)] = []
        var levels = Analyzer.Levels(), trace: [SIMD2<Float>] = [], seconds = 0.0
        var layers: [(live: [[Float]], energy: [[Float]], hold: [[Float]])] = [], masked = Masked()
        var stills: [(energy: [[Float]], hold: [[Float]])] = [], diff: [Float] = [], ends: [(name: String, tint: SIMD4<Float>)] = []
    }
    private struct Boxes { var plot = CGRect.zero, stereo: CGRect?, bars: CGRect?, table: CGRect?, corr: CGRect?, scope: CGRect?, polar: CGRect?, loud: CGRect?, gaps: [(at: CGRect, left: AnalyzerPanes.Pane?, right: AnalyzerPanes.Pane?)] = [] }
    let source: Analyzer, painter: AnalyzerRenderer
    var look = AnalyzerLook() { didSet { source.curves.fall = look.fall; scale.range = look.range; renew = true; if look.peaksNow != oldValue.peaksNow { marks = []; calm = [] }; if !look.pick { picked = nil }
        if look.solid != oldValue.solid { let now = (scale.lo, scale.hi); (scale.lo, scale.hi) = other; other = now }
        arrange() } }
    /// The range of the other view: 2D and 3D come back as they were left.
    private var other = (0.0, AnalyzerScale.whole)
    var reference: AnalyzerReference? { didSet { rediff = true; stale = true; stir() } }
    /// A few times a second while it draws.
    var beat: (() -> Void)?
    var note = "" { didSet { if note != oldValue { text.needsDisplay = true } } }
    var frozen = false { didSet { stir() } }
    /// The tracks on top of each other, and whether the master is there as well.
    var layers: [AnalyzerLayer] = [] { didSet {
        // the same tracks once more: nothing is taken away, or the picture would flicker
        if !oldValue.elementsEqual(layers, by: { $0.strand === $1.strand }) { frame_.layers = []; frame_.masked = Masked(); marks = []; calm = []; picked = nil }
        // other levels or sides are another comparison, also in a pause
        else if !oldValue.elementsEqual(layers, by: { $0.sides == $1.sides && $0.offset == $1.offset && $0.above == $1.above }) { frame_.masked = Masked() }
        renew = true; stale = true; stir()
    } }
    var master = true { didSet { stale = true; stir() } }
    /// The snapshots shown. They do not move, so they are worked out once.
    var stills: [AnalyzerStill] = [] { didSet {
        frame_.stills = stills.map { s in
            func db(_ l: [[Float]]) -> [[Float]] { l.map { Curves.db($0, smooth: s.smooth).map { $0 + Float(s.offset) } } }
            return (db(s.energy), db(s.hold))
        }
        stale = true; stir()
    } }
    /// One or two curves to take from each other. One alone: its two sides, or it and the reference.
    var diff: [AnalyzerSide] = [] { didSet { if diff.map(\.number) != oldValue.map(\.number) { diffSpan = 12 }; rediff = true; stale = true; stir() } }
    private var rediff = false, diffSpan = 12.0
    /// The picture shows a difference; and what it is of.
    var differs: Bool { !frame_.diff.isEmpty }
    var compared: [String] { differs ? frame_.ends.map(\.name) : [] }
    /// The difference in dB at a frequency.
    func difference(at hz: Double) -> Double? { let i = Int(FilterBank.band(hz).rounded()); return frame_.diff.indices.contains(i) && !frame_.diff[i].isNaN ? Double(frame_.diff[i]) : nil }
    /// Where a track shown is hidden by the others.
    var hides: [Masking.Place] { averages && !differs ? frame_.masked.places : [] }
    private var maskedAt = 0.0
    /// The masking and the marked frequencies come from the average. In a pause they only make sense while that average, Energy, is to be seen as well.
    var averages: Bool { look.energy || source.moving }
    private(set) var scale = AnalyzerScale()
    private var boxes = Boxes(), frame_ = Frame(), count = 0, until = Date(), cursor: CGPoint?, lift: Double?
    /// A marked frequency: its filter, the track it belongs to (−1 the master), its colour. How high it lies is read from the curve, so it stays on it.
    private var marks: [(band: Int, layer: Int, tint: SIMD4<Float>)] = [], marksNow = false, calm: [[Float]] = [], renew = true
    /// The marked frequencies as they are on the picture.
    var marked: [(hz: Double, db: Double)] { look.peaks && averages && !differs ? marks.compactMap { m in height(m).map { (FilterBank.hz(Double(m.band)), $0) } } : [] }
    private func height(_ m: (band: Int, layer: Int, tint: SIMD4<Float>)) -> Double? {
        let l = m.layer < 0 ? (marksNow ? frame_.live : frame_.energy) : frame_.layers.indices.contains(m.layer) ? (marksNow ? frame_.layers[m.layer].live : frame_.layers[m.layer].energy) : []
        return l.first.flatMap { $0.indices.contains(m.band) ? Double($0[m.band]) : nil }
    }
    private var hover: Int?, grab: (gap: Int, from: CGFloat, look: AnalyzerLook)?, span = LoudScale(), kind = "", reach: Float = 0
    /// The user has moved a border.
    var resized: ((AnalyzerLook) -> Void)?
    /// What stands still is written by macOS; everything that changes while it plays comes from `painter.letters`.
    private let text = Overlay()
    private var stale = true, back = AnalyzerRenderer.Shapes(), front = AnalyzerRenderer.Shapes(), plate: CGRect?
    /// A place the user has marked: its filter, whose curve it lies on (0 the master, below zero a snapshot) and which of its two sides.
    struct Pin: Equatable { let band: Int, number: Int, part: Int, dip: Bool }
    private(set) var pins: [Pin] = [] { didSet { stale = true; stir() } }
    /// What lies dark behind the labels of the marks.
    private var plates: [CGRect] = []
    private var press: CGPoint?, unpinned: [Pin]?, unpicked: Int??
    /// The curve the user has taken hold of, 0 the master, and how it was at that moment. It lies in front of the others until it is let go; they, and its own curve, go on.
    private(set) var picked: Int? { didSet { if picked != oldValue { grip = held?.live ?? []; stale = true; stir() } } }
    private(set) var grip: [[Float]] = []
    /// Ranges of the stereo picture: 24 in every octave.
    static let rows = 240
    private static let near = (0...7).map { exp(-Float($0 * $0) / 12) }
    /// 1 where bass should stand in the middle, up to 100 Hz; 0 from 200 Hz on, where width is welcome.
    static let bass = (0..<rows).map { Float(min(1, max(0, 1 - log2(FilterBank.hz((Double($0) + 0.5) * 1920 / Double(rows)) / 100)))) }
    /// How much of a warning a row is: a wide bass is one, and at every frequency what cancels itself out in mono.
    static func warns(_ row: Int, _ wide: Float, _ against: Float = 0) -> Float { max(bass[row] * min(1, max(0, (wide - 0.2) / 0.25)), min(1, max(0, (against - 0.15) / 0.25))) }
    static let ground = SIMD4<Float>(0.066, 0.066, 0.066, 1), orange = SIMD4<Float>(1, 0.682, 0.329, 1), blue = SIMD4<Float>(0.42, 0.72, 1, 1), white = SIMD4<Float>(1, 1, 1, 1)
    static let light = SIMD4<Float>(0.85, 0.85, 0.85, 1)

    /// Letters on top of the picture; they change far less often than it does.
    final class Overlay: NSView {
        var paint: ((CGRect) -> Void)?
        override var isFlipped: Bool { true }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func draw(_ r: NSRect) { paint?(bounds) }
    }

    init(_ source: Analyzer, _ painter: AnalyzerRenderer) {
        self.source = source; self.painter = painter
        super.init(frame: NSRect(x: 0, y: 0, width: 1000, height: 460), device: painter.device)
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)               // as the list below, or the same colour is a stronger one here
        colorPixelFormat = AnalyzerRenderer.format; sampleCount = AnalyzerRenderer.samples; preferredFramesPerSecond = 60
        clearColor = MTLClearColor(red: 0.106, green: 0.106, blue: 0.106, alpha: 1); delegate = self
        text.wantsLayer = true; addSubview(text); text.paint = { [unowned self] _ in letters() }
        for p in [strip, knobs] { p.isHidden = true; addSubview(p) }
        zoomKnob.act = { [unowned self] v, end in scale.closeness = v; adjusted(end) }
        sizeKnob.act = { [unowned self] v, end in look.camera = look.camera.sized(pow(2, v)); moved = true; adjusted(end) }
        depthKnob.act = { [unowned self] v, end in look.camera.depth = v; moved = true; adjusted(end) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        arrange()
    }
    required init(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { keep(); isPaused = true } else { stir() } }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); arrange() }

    private func arrange() {
        let w = bounds.width, h = bounds.height, pad = AnalyzerPanes.gap, p = AnalyzerPanes(w, h, look)
        var b = Boxes(), x = pad, y = pad, high = max(10, h - 2 * pad)
        if p.plot > 0 {
            let row = p.below ? (high * CGFloat(1 - min(0.7, max(0.25, look.low)))).rounded() : high
            b.plot = CGRect(x: pad, y: pad, width: max(10, p.plot), height: row)
            if p.below { y += row + pad; high -= row + pad; b.gaps.append((CGRect(x: 0, y: y - pad, width: w, height: pad), nil, nil)) } else { x += p.plot + pad }
        }
        var before: AnalyzerPanes.Pane?
        for (i, one) in p.list.enumerated() {
            if i > 0 || (p.plot > 0 && !p.below) { b.gaps.append((CGRect(x: x - pad, y: y, width: pad, height: high), before, one.pane)) }
            let r = CGRect(x: x, y: y, width: one.wide, height: high)
            switch one.pane {
            case .stereo: b.stereo = r
            case .loud: b.loud = r
            case .levels: column(r, &b, table: look.meters && !p.list.contains { $0.pane == .loud })
            }
            before = one.pane; x += one.wide + pad
        }
        boxes = b
        scale.box = b.plot.isEmpty ? .zero : deep ? CGRect(x: b.plot.minX + 8, y: b.plot.minY + 6, width: max(1, b.plot.width - 16), height: max(1, b.plot.height - 32)) : CGRect(x: b.plot.minX + 30, y: b.plot.minY + 8, width: max(1, b.plot.width - 40), height: max(1, b.plot.height - 28))
        text.frame = bounds; text.needsDisplay = true; stale = true
        stir()
    }
    /// Levels, correlation and scope share one column.
    private func column(_ r: CGRect, _ b: inout Boxes, table: Bool) {
        let pad = AnalyzerPanes.gap; var y = r.minY, foot = r.maxY, both = look.scope && look.polar
        if look.scope || look.polar {
            // the levels need their height; where that leaves too little for two, the polar meter stays: it has been chosen
            let free = r.height - (look.corr ? 64 + pad : 0) - (look.meters ? 170 : 0) - (table ? 122 + pad : 0), beside = r.width >= 240
            func side(_ n: Int) -> CGFloat { let k = CGFloat(beside ? 1 : n), h = free / k - pad; return look.meters ? min(beside && n == 2 ? (r.width - pad) / 2 : r.width, r.height * 0.4, h) : h }
            var s = side(both ? 2 : 1); if both, s < 90 { both = false; s = side(1) }
            if s >= (look.meters ? 90 : 40) {
                if both, beside { let w = (r.width - pad) / 2; b.scope = CGRect(x: r.minX, y: foot - s, width: w, height: s); b.polar = CGRect(x: r.minX + w + pad, y: foot - s, width: w, height: s); foot -= s + pad }
                else {
                    if look.polar { b.polar = CGRect(x: r.minX, y: foot - s, width: r.width, height: s); foot -= s + pad }
                    if look.scope && (both || !look.polar) { b.scope = CGRect(x: r.minX, y: foot - s, width: r.width, height: s); foot -= s + pad }
                }
            }
        }
        if look.corr && foot - y >= 64 { b.corr = CGRect(x: r.minX, y: foot - 64, width: r.width, height: 64); foot -= 64 + pad }
        if look.meters {
            if table { b.table = CGRect(x: r.minX, y: y, width: r.width, height: 122); y += 122 + pad }
            b.bars = foot - y > 60 ? CGRect(x: r.minX, y: y, width: r.width, height: foot - y) : nil
        }
    }
    // MARK: the sliders in the corner

    /// One slider lying below the picture, or some standing beside each other in its corner. Only there while the mouse is in the picture.
    final class Knobs: NSView {
        final class Knob: NSSlider {
            var act: ((Double, Bool) -> Void)?
            convenience init(_ name: String, _ tip: String, _ most: Double, lying: Bool = false) {
                self.init(value: 0, minValue: 0, maxValue: most, target: nil, action: nil)
                isVertical = !lying; controlSize = .small; refusesFirstResponder = true; toolTip = tip; setAccessibilityLabel(name); trackFillColor = NSColor(red: 1, green: 0.682, blue: 0.329, alpha: 1)
                target = self; action = #selector(go)
            }
            @objc private func go() { act?(doubleValue, NSApp?.currentEvent?.type != .leftMouseDragged && NSApp?.currentEvent?.type != .leftMouseDown) }
            override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
            override var mouseDownCanMoveWindow: Bool { false }
        }
        static let column: CGFloat = 40, high: CGFloat = 116
        private let list: [(knob: Knob, name: NSTextField)], lying: Bool
        init(_ knobs: [Knob], lying: Bool = false) {
            list = knobs.map { k in let t = NSTextField(labelWithString: k.accessibilityLabel() ?? ""); t.font = .systemFont(ofSize: 10, weight: .medium); t.textColor = NSColor(white: 0.8, alpha: 1); t.alignment = .center; return (k, t) }
            self.lying = lying
            super.init(frame: .zero); appearance = NSAppearance(named: .darkAqua); wantsLayer = true; layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.94).cgColor
            for l in list { addSubview(l.name); addSubview(l.knob) }
        }
        override func setFrameSize(_ s: NSSize) {
            super.setFrameSize(s)
            let short = s.width < 200, word: CGFloat = short ? 58 : 90
            if lying { list[0].name.stringValue = short ? "Frequency" : "Frequency zoom" }
            for (i, l) in list.enumerated() {
                let x = CGFloat(i) * Self.column
                l.name.frame = lying ? NSRect(x: 4, y: 4, width: word, height: 14) : NSRect(x: x, y: 3, width: Self.column, height: 14)
                l.knob.frame = lying ? NSRect(x: word + 10, y: 0, width: max(10, s.width - word - 16), height: s.height) : NSRect(x: x + 9, y: 20, width: 22, height: max(10, s.height - 26))
                l.knob.isHidden = !lying && x >= s.width; l.name.isHidden = l.knob.isHidden
            }
        }
        required init?(coder: NSCoder) { fatalError() }
        // beside the sliders the panel is no part of the picture
        override func mouseDown(with event: NSEvent) {}
    }
    let zoomKnob = Knobs.Knob("Frequency zoom", "A narrower range of frequencies. Drag the picture to move along.", 1, lying: true)
    let sizeKnob = Knobs.Knob("Picture", "Picture zoom: everything larger, as with two fingers. Drag a curve to move it.", 2), depthKnob = Knobs.Knob("Depth", "How far the planes lie apart", 1.5)
    private(set) lazy var strip = Knobs([self.zoomKnob], lying: true)
    private(set) lazy var knobs = Knobs([self.sizeKnob, self.depthKnob])
    /// The lowest line of the picture, where the slider for the range and the way back to all of it stand; in 3D it is kept free.
    private var lowest: CGFloat { deep ? scale.box.maxY + 1 : scale.box.maxY - 28 }
    private func arrangeKnobs() {
        let b = scale.box, wide = min(260, b.width - 196), planes = CGFloat((scene?.layers.count ?? 0) > 1 ? 2 : 1), high = Knobs.high
        strip.isHidden = !shown || wide < 80 || b.height < 90; knobs.isHidden = !shown || !deep || b.height < 170 || b.width < 200
        let low = CGRect(x: (b.midX - wide / 2).rounded(), y: lowest, width: max(0, wide), height: 22), side = CGRect(x: b.maxX - Knobs.column * planes, y: b.maxY - high - 4, width: Knobs.column * planes, height: high)
        if strip.frame != low { strip.frame = low }; if knobs.frame != side { knobs.frame = side }
        zoomKnob.doubleValue = scale.closeness; sizeKnob.doubleValue = log2(look.camera.size); depthKnob.doubleValue = look.camera.depth
    }
    private var shown = false
    private func showKnobs(_ on: Bool) { if on || shown { shown = on; arrangeKnobs() } }
    private func adjusted(_ end: Bool) {
        text.needsDisplay = true; stale = true; stir()
        if end { keep(); if let w = window, !boxes.plot.contains(convert(w.mouseLocationOutsideOfEventStream, from: nil)) { showKnobs(false) } }
    }

    /// Something changed: draw for a moment, even when nothing plays.
    func stir() { until = Date().addingTimeInterval(0.4); if window?.occlusionState.contains(.visible) ?? false { isPaused = false } }
    /// Only a part of the frequencies is shown; and the button that leads back to all of them.
    var closer: Bool { scale.hi - scale.lo < AnalyzerScale.whole - 1 }
    private(set) var home: CGRect?
    func whole() { scale.lo = 0; scale.hi = AnalyzerScale.whole; if deep, look.camera.size > 1 { look.camera = look.camera.sized(1); moved = true }; if shown { arrangeKnobs() }; text.needsDisplay = true; stir() }

    // MARK: each picture

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { stir() }
    func draw(in view: MTKView) {
        // the last picture before it stands still carries the last numbers
        let last = !source.moving && Date() > until && !rediff; if last { isPaused = true; stale = true; count += (4 - count % 4) % 4 }
        guard let d = currentDrawable, let p = currentRenderPassDescriptor else { return }
        step { render(p, pixels: drawableSize, show: d) }
        if last { beat?() }
    }
    private func step(_ draw: () -> Void) {
        gather(); draw()
        if count % 6 == 5 { stale = true }
        // what stands out now changes quickly: chosen ten times a second, and its numbers go along with the curve
        if count % (follows ? 6 : 20) == 0 || follows != marksNow { mark(); stale = true }
        if marksNow, !marks.isEmpty, count % 3 == 2 { stale = true }
        // soon, and not only when the mouse leaves: the tab may be changed or the app quit before that
        if count % 12 == 0 { beat?(); if !turning { keep() } }
        count += 1
    }
    private var parts: [Curves.Part] { look.sides.parts }
    /// The marks go with the music; in a pause they show the average.
    private var follows: Bool { look.peaksNow && source.moving }
    private func gather() {
        if rediff || (count % 4 == 0 && !frozen && !diff.isEmpty) { subtract() }
        guard !frozen else { return }
        let c = source.curves, p = parts, new = renew; renew = false
        frame_.live = p.map { Curves.db(c.live($0), smooth: look.smooth) }
        if count % 4 == 0 || new || frame_.energy.count != p.count {
            frame_.seconds = c.seconds
            frame_.energy = p.map { Curves.db(c.energy($0), smooth: look.smooth) }; frame_.hold = p.map { Curves.db(c.hold($0), smooth: look.smooth) }
            if boxes.stereo != nil { frame_.calm = c.stage(AnalyzerView.rows, average: true) }
        }
        if boxes.stereo != nil { frame_.stage = c.stage(AnalyzerView.rows, average: false) }
        frame_.levels = source.levels
        if boxes.scope != nil || boxes.polar != nil { frame_.trace = source.trace }
        if boxes.polar != nil { let s = c.seconds, t = Date(); if s < polarSeconds { polar.clear() }; if frame_.levels.rms[0] + frame_.levels.rms[1] == 0 { polar.rest() }; polarSeconds = s; polar.take(frame_.trace, seconds: min(0.1, t.timeIntervalSince(polarAt))); polarAt = t }
        if boxes.loud != nil, count % 6 == 0 {
            // a new measurement starts with a new scale
            var s = frame_.levels.moments.isEmpty || kind != look.loudScale + "\(look.target)" ? LoudScale.start(look.target, look.loudScale) : span
            kind = look.loudScale + "\(look.target)"; if look.loudScale == "fit" { s.grow([frame_.levels.moments, frame_.levels.shorts]) }
            if s != span { span = s; text.needsDisplay = true }
        }
        guard !layers.isEmpty else { return }
        let slow = count % 4 == 0 || new || frame_.layers.count != layers.count, up = layers.map { Float($0.offset) }
        func row(_ x: [Float], _ k: Int, _ smooth: Double? = nil) -> [Float] { let d = Curves.db(x, smooth: smooth ?? layers[k].smooth); return up[k] == 0 ? d : d.map { $0 + up[k] } }
        frame_.layers = layers.indices.map { k in
            let c = layers[k].strand.curves, p = layers[k].sides.parts, live = p.map { row(c.live($0), k) }
            return slow ? (live, p.map { row(c.energy($0), k) }, p.map { row(c.hold($0), k) }) : (live, frame_.layers[k].energy, frame_.layers[k].hold)
        }
        guard layers.count > 1, frame_.masked.isEmpty || count % 12 == 0 else { return }
        // what was measured, however smooth the curves are drawn; of a track that shows one side only, that side counts. The first look is at the average, then moment by moment;
        // in a pause no time goes by
        let t = layers.map(\.strand.curves.seconds).max() ?? 0, first = frame_.masked.isEmpty; if t < maskedAt { maskedAt = 0 }
        guard first || t > maskedAt else { return }
        let e = layers.map { l in
            let p = l.sides.parts.count == 1 ? l.sides.parts[0] : .all, c = l.strand.curves; var x = first ? c.energy(p) : c.recent(p)
            // the sides of a mono sound are only what the calculation rounds off
            if p != .all { let all = first ? c.energy(.all) : c.recent(.all); for i in x.indices where x[i] < all[i] * 1e-6 { x[i] = 0 } }
            return vDSP.multiply(Float(pow(10, l.offset / 10)), Masking.power(x, source.detailNow))
        }
        frame_.masked.take(e, Masking.others(layers), Float(1 - exp((maskedAt - t) / Masked.seconds))); maskedAt = t
    }
    private func subtract() {
        rediff = false
        var d: [Float] = [], ends: [(name: String, tint: SIMD4<Float>)] = []; let was = differs, grey = SIMD4<Float>(0.80, 0.84, 0.90, 1)
        if let a = diff.first {
            let b = diff.dropFirst().first, smooth = max(1.0 / 6, a.smooth, b?.smooth ?? 0)
            func db(_ s: AnalyzerSide, _ p: Curves.Part) -> [Float] { let e = s.energy(p); return e.count == FilterBank.count ? Curves.db(e, smooth: smooth).map { $0 + Float(s.offset) } : [] }
            /// Of a line with two curves, both together.
            func whole(_ s: AnalyzerSide) -> [Float] { db(s, s.sides.parts.count == 1 ? s.sides.parts[0] : .all) }
            func name(_ s: AnalyzerSide) -> String { s.sides == .both || s.sides.parts.count == 2 ? s.name : s.name + " " + s.sides.name.lowercased() }
            if let b { d = Difference.of(whole(a), whole(b)); ends = [(name(a), a.tint), (name(b), b.tint)] }
            else if a.sides.parts.count == 2 { d = Difference.of(db(a, a.sides.parts[0]), db(a, a.sides.parts[1])); ends = [(a.name + (a.sides == .ms ? " mid" : " left"), a.tint), (a.name + (a.sides == .ms ? " side" : " right"), a.number == 0 ? AnalyzerView.blue : AnalyzerView.pale(a.tint))] }
            // styles and songs are stereo: beside the sides alone they would say nothing
            else if let r = reference, a.sides != .side {
                let x = whole(a), detail = source.detailNow
                if x.max() ?? -150 > -100 { let v = (0..<FilterBank.count).map { r.level(Double($0), detail) }, up = AnalyzerReference.lift(v, to: x, step: 1); d = Difference.of(x, v.map { Float($0 + up) }); ends = [(name(a), a.tint), (r.name, grey)] }
            }
        }
        frame_.diff = d; frame_.ends = ends
        let s = Difference.span(d, from: diffSpan); if s != diffSpan || differs != was { diffSpan = s; text.needsDisplay = true; stale = true; if look.solid { arrange() } }
    }
    func render(_ pass: MTLRenderPassDescriptor, pixels: CGSize, show: MTLDrawable?, wait: Bool = false) {
        self.pixels = pixels.width / max(1, bounds.width)
        back.reset(); front.reset(); var curves: [AnalyzerRenderer.Curve] = []
        let faint = SIMD4<Float>(1, 1, 1, 0.055), strong = SIMD4<Float>(1, 1, 1, 0.13), s = scale
        for r in [boxes.plot, boxes.stereo, boxes.bars, boxes.table, boxes.corr, boxes.scope, boxes.polar, boxes.loud].compactMap({ $0 }) { back.rect(r, AnalyzerView.ground) }
        scene = deep ? space() : nil
        for (f, name) in AnalyzerScale.lines where !s.box.isEmpty && !deep { let x = s.x(f).rounded(); if x >= s.box.minX - 1 && x <= s.box.maxX + 1 { back.rect(CGRect(x: x, y: s.box.minY, width: 1, height: s.box.height), name == nil ? faint : strong) } }
        if !s.box.isEmpty, !differs, !deep { for v in stride(from: 0.0, through: -s.range, by: -10) { back.rect(CGRect(x: s.box.minX, y: s.y(v).rounded(), width: s.box.width, height: 1), v.truncatingRemainder(dividingBy: 20) == 0 ? strong : faint) } }
        if differs { contrast(&back, &front) } else if deep { clash(&front) } else {
        if master { compare(&back) }
        // Every curve keeps its place, the one held as well. All lines lie over all areas, and of two curves the main one on top, or what is in front would change the colours.
        var lines: [AnalyzerRenderer.Curve] = [], edge: [AnalyzerRenderer.Curve] = []
        /// As it was when it was taken: nearly solid with a white edge, and pale over it how it goes on.
        func hold(_ live: [[Float]], _ tint: SIMD4<Float>?, solid: Float = 0.88) {
            let c = { (i: Int) in i == 0 ? tint : tint.map(AnalyzerView.pale) }
            for (i, l) in grip.enumerated().reversed() { curves.append(.init(kind: .fill, db: l, width: 0, alpha: i == 0 ? solid : 0.5, tint: c(i))); edge.append(.init(kind: .line, db: l, width: i == 0 ? 1.5 : 1, alpha: 1, tint: AnalyzerView.white)) }
            let own = AnalyzerView.pale(tint ?? AnalyzerView.white)
            for l in live.reversed() { curves.append(.init(kind: .fill, db: l, width: 0, alpha: 0.35 * solid / 0.88, tint: own)); lines.append(.init(kind: .line, db: l, width: 1, alpha: 0.7, tint: own)) }
        }
        var over = false                          // the held curve is already drawn: what comes after it lies on it
        if picked == 0, let h = held { hold(h.live, h.tint, solid: layers.isEmpty ? 0.88 : 0.45); over = true }
        // under tracks the master is only a line: it holds all of them and would cover them
        else if master && !layers.isEmpty { for (i, l) in frame_.live.enumerated().reversed() { lines.append(.init(kind: .line, db: l, width: 1.5, alpha: i == 0 ? 0.6 : 0.3, tint: AnalyzerView.light)) } }
        else if master { for i in frame_.live.indices.reversed() {
            let own: SIMD4<Float>? = i > 0 ? AnalyzerView.blue : parts.count == 1 && look.rainbow ? nil : AnalyzerView.orange
            curves.append(.init(kind: .fill, db: frame_.live[i], width: 0, alpha: parts.count == 1 ? 0.62 : 0.4, tint: own))
            lines.append(.init(kind: .line, db: frame_.live[i], width: 1, alpha: 0.75, tint: own))
            if look.hold, frame_.seconds > 0 { lines.append(.init(kind: .line, db: frame_.hold[i], width: parts.count == 1 ? 1.6 : 1.2, alpha: 1, tint: own)) }
            if look.energy, frame_.seconds > 0 { lines.append(.init(kind: .dash, db: frame_.energy[i], width: 2, alpha: 1, tint: own)) }
        } }
        // from three tracks on the averages of all are too much: only that of the one under the mouse
        let near = layers.count > 2 ? cursor.flatMap(under) : nil
        for (k, f) in frame_.layers.enumerated() where k < layers.count {
            if layers[k].number == picked { hold(f.live, layers[k].tint); over = true; continue }
            // the second of two curves, the sides or the right, is a paler one
            for i in f.live.indices.reversed() {
                let c = i == 0 ? layers[k].tint : AnalyzerView.pale(layers[k].tint)
                curves.append(.init(kind: .fill, db: f.live[i], width: 0, alpha: over ? 0.08 : i == 0 ? 0.42 : 0.15, tint: c)); lines.append(.init(kind: .line, db: f.live[i], width: 1.2, alpha: 0.95, tint: c))
                if look.energy, picked == nil, layers.count < 3 || near == layers[k].number, i < f.energy.count { lines.append(.init(kind: .dash, db: f.energy[i], width: 1.8, alpha: 1, tint: c)) }
                if look.hold && layers.count == 1, i < f.hold.count { lines.append(.init(kind: .line, db: f.hold[i], width: 1.4, alpha: 0.8, tint: c)) }
            }
        }
        curves += lines + edge
        for (k, f) in frame_.stills.enumerated() where k < stills.count {
            for i in f.energy.indices {
                let c = i == 0 ? stills[k].tint : AnalyzerView.pale(stills[k].tint)
                curves.append(.init(kind: .dash, db: f.energy[i], width: 1.8, alpha: 1, tint: c))
                if look.hold && stills.count == 1 && layers.isEmpty { curves.append(.init(kind: .line, db: f.hold[i], width: 1.2, alpha: 0.7, tint: c)) }
            }
        }
        clash(&front)
        }
        for p in tops { front.rect(CGRect(x: p.at.x - 0.5, y: p.at.y - 8, width: 1, height: 8), AnalyzerView.orange); dot(&front, p.at.x, p.at.y, AnalyzerView.orange, 3.6) }
        if look.peaks, averages, !differs, picked == nil { for m in marks { guard let db = height(m) else { continue }; let p = put(m.band, db, number(m)); if db > -s.range, inside(m.band), s.box.contains(p) { dot(&front, p.x, p.y, m.tint) } } }
        for p in pins { if let (at, _, c) = spot(p) {
            if deep { front.line(at, put(p.band, -1000, p.number), c * SIMD4(1, 1, 1, 0.35)) } else { front.rect(CGRect(x: at.x.rounded(), y: at.y, width: 1, height: max(0, s.box.maxY - at.y)), c * SIMD4(1, 1, 1, 0.35)) }; dot(&front, at.x, at.y, AnalyzerView.white, 5); dot(&front, at.x, at.y, c, 3.4)
        } }
        if let f = pointed, !deep, !s.box.isEmpty, s.x(f) >= s.box.minX, s.x(f) <= s.box.maxX { front.rect(CGRect(x: s.x(f).rounded(), y: s.box.minY, width: 1, height: s.box.height), SIMD4(1, 1, 1, 0.45)) }
        if let i = grab?.gap ?? hover, boxes.gaps.indices.contains(i) { let g = boxes.gaps[i].at, up = g.height > g.width; front.rect(up ? g.insetBy(dx: 2, dy: 0) : g.insetBy(dx: 0, dy: 2), AnalyzerView.orange * SIMD4(1, 1, 1, grab == nil ? 0.55 : 1)) }
        stage(&front); bars(&front); let trace = round(&back); circle(&front, &back); let spreads = loudness(&front, &back)
        if stale { stale = false; plate = nil; plates = []; tags = []; painter.letters.write(pixels.width / max(1, bounds.width)) { numbers(); readout() } }
        for p in plates + (plate.map { [$0] } ?? []) { front.rect(p, SIMD4(0.1, 0.1, 0.1, 0.88)) }
        for t in tags { front.rect(t, AnalyzerView.orange) }
        painter.draw(pass, size: bounds.size, pixels: pixels, scale: s, slope: look.slope, behind: back, curves: curves, space: scene, front: front, spreads: spreads, trace: trace, show: show, wait: wait)
    }
    /// A red line along the bottom, brighter the closer two tracks are to each other there.
    private func clash(_ out: inout AnalyzerRenderer.Shapes) {
        let r = averages ? frame_.masked.rows : [], b = scale.box; guard r.contains(where: { $0.value > 0 }) else { return }
        // between the middles of two bands it goes over from one to the other
        let mid = r.indices.map { FilterBank.band(Masking.middles[$0]) }
        var k = 0
        let rows = stride(from: 0.0, through: FilterBank.band(Masking.edges[r.count]), by: 6).compactMap { i -> (CGFloat, Float)? in
            while k < r.count - 2, mid[k + 1] < i { k += 1 }
            let x = scale.x(FilterBank.hz(i)), t = Float(min(1, max(0, (i - mid[k]) / max(1, mid[k + 1] - mid[k])))), v = r[k].value * (1 - t) + r[k + 1].value * t
            return x >= b.minX && x <= b.maxX ? (x, min(1, v)) : nil
        }
        if let first = scene?.layers.first?.number { out.strip(rows.compactMap { x, v in let p = put(Int(FilterBank.band(scale.hz(x)).rounded()), -1000, first), c = SIMD4<Float>(1, 0.30, 0.30, v); return large && !b.contains(p) ? nil : (SIMD2(Float(p.x), Float(p.y - 5)), SIMD2(Float(p.x), Float(p.y)), c, c) }); return }
        out.strip(rows.map { x, v in let c = SIMD4<Float>(1, 0.30, 0.30, v); return (SIMD2(Float(x), Float(b.maxY - 6)), SIMD2(Float(x), Float(b.maxY)), c, c) })
        out.strip(rows.map { x, v in (SIMD2(Float(x), Float(b.minY)), SIMD2(Float(x), Float(b.maxY - 6)), SIMD4(1, 0.30, 0.30, 0), SIMD4(1, 0.30, 0.30, v * 0.20)) })
    }
    static func pale(_ c: SIMD4<Float>) -> SIMD4<Float> { SIMD4(c.x + (1 - c.x) * 0.55, c.y + (1 - c.y) * 0.55, c.z + (1 - c.z) * 0.55, c.w) }
    private func tilt(_ hz: Double) -> Double { look.slope * log2(hz / 1000) }
    private func dot(_ s: inout AnalyzerRenderer.Shapes, _ x: CGFloat, _ y: CGFloat, _ tint: SIMD4<Float>, _ size: Float = 3) {
        let c = SIMD2(Float(x), Float(y))
        s.strip((0...12).map { i in let a = Float(i) / 12 * 2 * .pi; return (c, c + SIMD2(cos(a), sin(a)) * size, tint, tint) })
    }
    /// The reference at every fourth filter, as loud as this music.
    private func balance() -> [Double]? {
        guard let r = reference, look.sides != .side, frame_.seconds > 1, let e = frame_.energy.first else { lift = nil; return nil }
        let d = source.detailNow, step = 4, v = (0..<FilterBank.count / step).map { r.level(Double($0 * step), d) }, up = AnalyzerReference.lift(v, to: e, step: step)
        lift = (lift ?? up) + (up - (lift ?? up)) * 0.1
        return v.map { $0 + lift! }
    }
    /// The reference as a soft band, moved to the level of this music: only the balance counts.
    private func compare(_ out: inout AnalyzerRenderer.Shapes) {
        guard let v = balance() else { return }; let n = v.count, step = FilterBank.count / n
        let c = SIMD4<Float>(0.86, 0.88, 0.92, 0.30), o = SIMD4<Float>(0.86, 0.88, 0.92, 0), b = scale.box
        let rows = (0..<n).compactMap { i -> (CGFloat, Double)? in let hz = FilterBank.hz(Double(i * step)), x = scale.x(hz); return x >= b.minX - 4 && x <= b.maxX + 4 ? (min(max(x, b.minX), b.maxX), v[i] + tilt(hz)) : nil }
        let line = { (d: Double) in rows.map { SIMD2(Float($0.0), Float(self.scale.y($0.1 + d))) } }, hi = line(4), m1 = line(1.5), m2 = line(-1.5), lo = line(-4)
        out.strip(rows.indices.map { (hi[$0], m1[$0], o, c) }); out.strip(rows.indices.map { (m1[$0], m2[$0], c, c) }); out.strip(rows.indices.map { (m2[$0], lo[$0], c, o) })
    }
    /// Where so many dB of difference lie: none in the middle.
    private func height(diff v: Double) -> CGFloat { let b = scale.box; return b.midY - b.height / 2 * CGFloat(min(1, max(-1, v / diffSpan))) }
    private var diffStep: Double { diffSpan > 24 ? 12 : diffSpan > 12 ? 6 : 3 }
    /// The difference: above the line in the colour of the first, below it in the colour of the second, whichever is louder there.
    private func contrast(_ back: inout AnalyzerRenderer.Shapes, _ out: inout AnalyzerRenderer.Shapes) {
        let s = scale, b = s.box, d = frame_.diff; guard !b.isEmpty, frame_.ends.count == 2 else { return }
        for v in stride(from: -diffSpan, through: diffSpan, by: diffStep) { back.rect(CGRect(x: b.minX, y: height(diff: v).rounded(), width: b.width, height: 1), SIMD4(1, 1, 1, v == 0 ? 0.5 : 0.10)) }
        let zero = Float(height(diff: 0)), up = frame_.ends[0].tint, low = frame_.ends[1].tint
        var run: [(x: Float, v: Double)] = []
        func close() {
            defer { run = [] }
            guard run.count > 1 else { return }
            let y = run.map { Float(height(diff: $0.v)) }
            for (c, side) in [(up, 1.0), (low, -1.0)] {
                let pale = c * SIMD4(1, 1, 1, 0.38)
                out.strip(run.indices.map { i in let e = run[i].v * side > 0 ? y[i] : zero; return (SIMD2(run[i].x, min(e, zero)), SIMD2(run[i].x, max(e, zero)), pale, pale) })
            }
            for i in 1..<run.count { let c = run[i].v >= 0 ? up : low; for k in [Float(0), 0.7] { out.line(SIMD2(run[i - 1].x, y[i - 1] + k), SIMD2(run[i].x, y[i] + k), c) } }
        }
        for x in stride(from: b.minX, through: b.maxX, by: 1.5) {
            let p = s.lo + Double((x - b.minX) / b.width) * (s.hi - s.lo), i = min(d.count - 2, max(0, Int(p))), v = Double(d[i]) + Double(d[i + 1] - d[i]) * (p - Double(i))
            if v.isNaN { close() } else { run.append((Float(x), v)) }
        }
        close()
    }

    // MARK: in three dimensions

    /// A difference has no planes: it is always shown flat.
    private var deep: Bool { look.solid && !differs && !boxes.plot.isEmpty }
    /// What was drawn last; nil in two dimensions.
    private(set) var scene: Spectrum3D.Scene?
    /// What the mouse points at: worked out when it moves, so that it does not jump while the music plays.
    private var aimed: (band: Double, number: Int?)?
    /// Being turned; clicked, so that the wheel counts; changed, and still to be remembered.
    private var turning = false, gripped = false, moved = false
    /// The way two fingers have set out on a trackpad: it holds until they are lifted, so that turning and spreading do not mix.
    private var across: Bool?
    private func number(_ m: (band: Int, layer: Int, tint: SIMD4<Float>)) -> Int { layers.indices.contains(m.layer) ? layers[m.layer].number : 0 }
    private func inside(_ band: Int) -> Bool { Double(band) >= scale.lo && Double(band) <= scale.hi }
    /// Where a level of a curve lies in the picture, flat or on its plane.
    private func put(_ band: Int, _ db: Double, _ number: Int) -> CGPoint {
        guard deep, let s = scene else { let hz = FilterBank.hz(Double(band)); return CGPoint(x: scale.x(hz), y: scale.y(db + tilt(hz))) }
        return Spectrum3D.place(index: Double(band), db: db, layer: s.layers.firstIndex { $0.number == number } ?? 0, in: s)
    }
    /// Tracks in front, snapshots behind them, the master at the back: it is the largest.
    private func space() -> Spectrum3D.Scene {
        var l: [Spectrum3D.Layer] = []; let few = layers.count + stills.count + (master ? 1 : 0) < 3
        func add(_ number: Int, _ name: String, _ f: (live: [[Float]], energy: [[Float]], hold: [[Float]]), _ tints: (Int) -> SIMD4<Float>?) {
            // where there are many, average and highest level only of the one under the mouse
            let all = picked == nil && (few || aimed?.number == number), held = picked == number
            var c = (held ? grip : f.live).enumerated().map { i, live in
                Spectrum3D.Curve(live: live, average: all && look.energy && f.energy.indices.contains(i) ? f.energy[i] : [], hold: all && look.hold && f.hold.indices.contains(i) ? f.hold[i] : [], color: tints(i))
            }
            if held { c += f.live.map { Spectrum3D.Curve(live: $0, color: AnalyzerView.pale(tints(0) ?? AnalyzerView.white)) } }
            l.append(.init(number: number, name: name, curves: c, emphasis: picked == nil || held ? 1 : 0.4))
        }
        for (t, f) in zip(layers, frame_.layers) { add(t.number, t.name, f) { $0 == 0 ? t.tint : AnalyzerView.pale(t.tint) } }
        for (t, f) in zip(stills, frame_.stills) {
            l.append(.init(number: t.number, name: t.name, curves: f.energy.indices.map { i in .init(live: [], average: f.energy[i], hold: look.hold && f.hold.indices.contains(i) ? f.hold[i] : [], color: i == 0 ? t.tint : AnalyzerView.pale(t.tint)) }, emphasis: picked == nil ? 1 : 0.4))
        }
        if master {
            let heard = frame_.seconds > 0
            add(0, look.source == "mac" ? "This Mac" : "Master", (frame_.live, heard ? frame_.energy : [], heard ? frame_.hold : [])) { i in
                layers.isEmpty ? i > 0 ? AnalyzerView.blue : look.rainbow && parts.count == 1 ? nil : AnalyzerView.orange : i > 0 ? AnalyzerView.blue : AnalyzerView.light
            }
            if let v = balance() {
                let line = (0..<FilterBank.count).map { i -> Float in let k = i / 4, a = v[k], b = v[min(v.count - 1, k + 1)]; return Float(a + (b - a) * Double(i % 4) / 4) }
                l[l.count - 1].curves.append(.init(live: [], average: line, color: SIMD4(0.86, 0.88, 0.92, 0.8)))
            }
        }
        if l.isEmpty { l = [.init(number: .min, name: "", curves: [])] }              // the empty axes
        return .init(size: bounds.size, box: scale.box, pixelsPerPoint: pixels, lo: scale.lo, hi: scale.hi, range: scale.range, slope: look.slope, layers: l, camera: look.camera, pointed: pointed.map(FilterBank.band))
    }
    private var pixels: CGFloat = 2
    /// The frequency below a place on the floor of a plane, if the plane is there.
    private func band(_ x: CGFloat, _ layer: Int, _ s: Spectrum3D.Scene) -> Double? {
        let at = { (i: Double) in Spectrum3D.place(index: i, db: -1000, layer: layer, in: s).x }; var a = s.lo, b = s.hi
        guard x >= at(a), x <= at(b) else { return nil }
        for _ in 0..<14 { let m = (a + b) / 2; if at(m) < x { a = m } else { b = m } }
        return (a + b) / 2
    }
    /// The curve at a place: a line close by, else the foremost area.
    private func find(_ p: CGPoint) -> (band: Int, number: Int)? {
        guard deep, let s = scene, s.box.contains(p) else { return nil }
        if let h = Spectrum3D.hit(p, in: s) { return (h.index, h.number) }
        for (k, l) in s.layers.enumerated() {
            guard let live = l.curves.first?.live, live.count == FilterBank.count, let b = band(p.x, k, s) else { continue }
            let i = Int(b), top = Spectrum3D.place(index: b, db: Double(live[i]), layer: k, in: s).y, foot = Spectrum3D.place(index: b, db: -1000, layer: k, in: s).y
            if p.y >= top, p.y < foot { return (i, l.number) }
        }
        return nil
    }
    private func aim(_ p: CGPoint) -> (band: Double, number: Int?)? { find(p).map { (Double($0.band), $0.number) } ?? scene.flatMap { band(p.x, 0, $0) }.map { ($0, nil) } }
    private var large: Bool { deep && look.camera.size > 1 }
    /// Beside the curves dragging turns the picture; on them it moves the enlarged picture, or the range, as long as there is more than is shown.
    private func turns(_ p: CGPoint) -> Bool { deep && scale.box.contains(p) && !((closer || large) && find(p) != nil) }
    /// The front goes with the mouse; down shows more from above.
    private func turn(_ x: CGFloat, _ y: CGFloat) { look.camera = look.camera.turned(by: CGSize(width: -x, height: y)); moved = true; cursor = nil; aimed = nil; NSCursor.closedHand.set() }
    private func keep() { if moved { moved = false; resized?(look) } }
    /// Closer around the frequency under the mouse.
    private func anchor(_ p: CGPoint) -> CGFloat { deep ? aim(p).map { scale.x(FilterBank.hz($0.band)) } ?? scale.box.midX : p.x }

    // MARK: one curve in the hand

    /// The colour of the master: beside tracks, which have colours of their own, it is a light line.
    private var own: SIMD4<Float> { layers.isEmpty ? AnalyzerView.orange : AnalyzerView.light }
    /// What is held as it lies in the picture. Its colour is nil where the master has all colours.
    private var held: (name: String, live: [[Float]], tint: SIMD4<Float>?)? {
        guard let n = picked, !differs else { return nil }
        if n == 0 { return master ? ("Master", frame_.live, layers.isEmpty && look.rainbow && parts.count == 1 ? nil : own) : nil }
        return layers.firstIndex { $0.number == n }.flatMap { frame_.layers.indices.contains($0) ? (layers[$0].name, frame_.layers[$0].live, layers[$0].tint) : nil }
    }
    /// Its strongest frequencies.
    private var tops: [(at: CGPoint, hz: Double)] {
        guard held != nil, let l = grip.first, l.count == FilterBank.count else { return [] }
        return AnalyzerView.peaks(l, 5, Float(look.range)).compactMap { b in
            let at = put(b, Double(l[b]), picked ?? 0)
            return inside(b) && (!large || scale.box.contains(at)) ? (at, FilterBank.hz(Double(b))) : nil
        }
    }
    private var tags: [CGRect] = []
    /// The curve a place belongs to: the one whose edge is the closest above it.
    func under(_ p: CGPoint) -> Int? {
        guard scale.box.contains(p), !differs else { return nil }
        if deep { return find(p).flatMap { $0.number < 0 ? nil : $0.number } }                      // a snapshot cannot be held
        let hz = scale.hz(p.x), i = min(FilterBank.count - 1, max(0, Int(FilterBank.band(hz).rounded())))
        let all = (master ? [(0, picked == 0 ? grip : frame_.live)] : []) + zip(layers, frame_.layers).map { ($0.number, $0.number == picked ? grip : $1.live) }
        return all.compactMap { n, l -> (Int, CGFloat)? in
            guard let l = l.first, l.indices.contains(i), Double(l[i]) > -look.range else { return nil }
            let below = p.y - scale.y(Double(l[i]) + tilt(hz)); return below > -5 ? (n, abs(below) + (n == 0 ? 6 : 0)) : nil       // where the master runs along a track, the track is meant
        }.min { $0.1 < $1.1 }?.0
    }
    /// A click on a curve holds it; on the same one, or beside all of them, it is let go.
    func pick(_ p: CGPoint) { let n = under(p); picked = n == picked ? nil : n }

    // MARK: the user's own marks

    /// The curves that can be marked: the average of what is shown, or what it is now where the average is switched off.
    private func curve(_ number: Int, _ part: Int) -> (db: [Float], tint: SIMD4<Float>)? {
        func one(_ l: [[Float]], _ c: SIMD4<Float>) -> ([Float], SIMD4<Float>)? { l.indices.contains(part) ? (l[part], part == 0 ? c : number == 0 && layers.isEmpty ? AnalyzerView.blue : AnalyzerView.pale(c)) : nil }
        if differs { return (frame_.diff, AnalyzerView.orange) }
        if number == 0 { return master ? one(look.energy && layers.isEmpty ? frame_.energy : frame_.live, own) : nil }
        if number < 0 { return stills.firstIndex { $0.number == number }.flatMap { frame_.stills.indices.contains($0) ? one(frame_.stills[$0].energy, stills[$0].tint) : nil } }
        return layers.firstIndex { $0.number == number }.flatMap { frame_.layers.indices.contains($0) ? one(look.energy ? frame_.layers[$0].energy : frame_.layers[$0].live, layers[$0].tint) : nil }
    }
    private func place(_ v: Float, _ band: Int, _ number: Int) -> CGPoint { differs ? CGPoint(x: scale.x(FilterBank.hz(Double(band))), y: height(diff: Double(v))) : put(band, Double(v), number) }
    /// Where a mark is on the picture, how much it says there, and its colour; nil while its curve is not to be seen.
    func spot(_ p: Pin) -> (at: CGPoint, db: Double, tint: SIMD4<Float>)? {
        guard !scale.box.isEmpty, let c = curve(p.number, p.part), c.db.indices.contains(p.band), !c.db[p.band].isNaN, differs || Double(c.db[p.band]) > -scale.range else { return nil }
        let at = place(c.db[p.band], p.band, p.number)
        guard inside(p.band), !large || scale.box.contains(at) else { return nil }
        return (at, Double(c.db[p.band]), differs ? frame_.ends[c.db[p.band] >= 0 ? 0 : 1].tint : c.tint)
    }
    /// A click: marks the closest peak or dip of the closest curve; on a mark it takes that one away.
    func pin(_ p: CGPoint) {
        guard scale.box.contains(p) else { return }
        if let i = pins.firstIndex(where: { spot($0).map { hypot($0.at.x - p.x, $0.at.y - p.y) < 11 } ?? false }) { pins.remove(at: i); return }
        let on = find(p); if deep, on == nil { return }                    // beside the curves one turns the picture
        let mid = on?.band ?? Int((scale.lo + Double((p.x - scale.box.minX) / scale.box.width) * (scale.hi - scale.lo)).rounded()), reach = max(8, Int(14 / Double(scale.box.width) * (scale.hi - scale.lo)))
        let all = differs ? [(diff.first?.number ?? 0, 0)] : ([0] + layers.map(\.number) + stills.map(\.number)).flatMap { [($0, 0), ($0, 1)] }
        var best: (pin: Pin, far: CGFloat)?, plain: (pin: Pin, far: CGFloat)?
        for (n, k) in all where on == nil || on!.number == n {
            guard let c = curve(n, k)?.db, c.count == FilterBank.count else { continue }
            func far(_ i: Int) -> CGFloat { let q = place(c[i], i, n); return hypot(q.x - p.x, q.y - p.y) }
            for i in max(6, mid - reach)...max(6, min(c.count - 7, mid + reach)) where !c[i - 6].isNaN && !c[i].isNaN && !c[i + 6].isNaN && (differs || Double(c[i]) > -scale.range) {
                let near = c[i - 6...i + 6], top = near.max()! == c[i] && c[i] > c[i - 6] && c[i] > c[i + 6], low = near.min()! == c[i] && c[i] < c[i - 6] && c[i] < c[i + 6]
                let f = far(i)
                if top || low, f < best?.far ?? .infinity { best = (Pin(band: i, number: n, part: k, dip: low), f) }
                if i == mid, f < plain?.far ?? .infinity { plain = (Pin(band: i, number: n, part: k, dip: false), f) }
            }
        }
        // no peak or dip there: the place itself
        guard let new = (best ?? plain)?.pin, !pins.contains(where: { $0.band == new.band && $0.number == new.number && $0.part == new.part }) else { return }
        pins = Array((pins + [new]).suffix(12))
    }
    func unpin() { pins = [] }

    /// Low sounds below, high above; the shape leans to where the sound stands and is as wide as it is spread.
    private var floor: (CGRect, (Double) -> CGFloat, (CGFloat) -> Double)? {
        guard let r = boxes.stereo else { return nil }
        let b = CGRect(x: r.minX + 26, y: r.minY + 22, width: r.width - 34, height: r.height - 32)
        return (b, { b.minY + b.height * (1 - FilterBank.band($0) / 1920) }, { FilterBank.hz(Double((b.maxY - $0) / b.height) * 1920) })
    }
    private func stage(_ out: inout AnalyzerRenderer.Shapes) {
        guard let (in_, place, _) = floor else { return }
        let top = in_.minY, h = in_.height, mid = in_.midX, half = in_.width / 2
        for (f, name) in AnalyzerScale.lines { out.rect(CGRect(x: in_.minX, y: place(f).rounded(), width: in_.width, height: 1), SIMD4(1, 1, 1, name == nil ? 0.035 : 0.09)) }
        for x in [-1.0, -0.5, 0.5, 1] { out.rect(CGRect(x: (mid + half * x).rounded(), y: top, width: 1, height: h), SIMD4(1, 1, 1, 0.06)) }
        out.rect(CGRect(x: mid.rounded(), y: top, width: 1, height: h), SIMD4(1, 1, 1, 0.24))
        if let f = pointed { out.rect(CGRect(x: in_.minX, y: place(f).rounded(), width: in_.width, height: 1), SIMD4(1, 1, 1, 0.55)) }
        func shape(_ raw: [(at: Float, wide: Float, power: Float, against: Float)], _ alpha: Float, _ least: Float, edge: Bool) {
            // the nearest neighbours share their shape and brightness, weighted by how loud they are
            let n = raw.count
            let s = raw.withUnsafeBufferPointer { raw in raw.indices.map { i -> (at: Float, wide: Float, power: Float, against: Float) in
                var a: Float = 0, w: Float = 0, c: Float = 0, p: Float = 1e-20
                for k in max(0, i - 7)...min(n - 1, i + 7) { let v = raw[k], g = v.power * AnalyzerView.near[abs(k - i)]; a += v.at * g; w += v.wide * g; c += v.against * g; p += g }
                return (a / p, w / p, p, c / p)
            } }
            guard let top_ = s.map(\.power).max(), top_ > 1e-9 else { return }
            let rows = s.indices.map { i -> (SIMD2<Float>, SIMD2<Float>, SIMD4<Float>, SIMD4<Float>) in
                let v = s[i], band = (Double(i) + 0.5) * 1920 / Double(s.count), y = Float(top + h * (1 - band / 1920)), seen = min(1, max(0, 1 + log10(v.power / top_ + 1e-9) / 5))
                let x = Float(mid) + v.at * Float(half) * 0.95, w = max(least, v.wide * Float(half) * 0.9)
                // red means one thing here, so the colours of the curves are not used
                let bad = AnalyzerView.warns(i, v.wide, v.against), c = SIMD3<Float>(0.72, 0.80, 0.90) * (1 - bad) + SIMD3(1, 0.24, 0.22) * bad, a = SIMD4(c, alpha * seen)
                return (SIMD2(max(Float(in_.minX), x - w), y), SIMD2(min(Float(in_.maxX), x + w), y), a, a)
            }
            out.strip(rows)
            // this moment has a solid edge, the average a dashed one, as in the curves
            for i in 1..<rows.count where edge || i % 5 < 3 { let p = rows[i - 1], q = rows[i], c = SIMD4(p.2.x, p.2.y, p.2.z, min(1, p.2.w * (edge ? 1.7 : 4))); out.line(p.0, q.0, c); out.line(p.1, q.1, c) }
        }
        shape(frame_.stage, 0.5, 0.8, edge: true)
        if frame_.seconds > 0 { shape(frame_.calm, 0.2, 1.5, edge: false) }
    }
    private static func level(_ v: Double) -> Double { v > 0 ? max(-60, 20 * log10(v)) : -60 }
    /// Room for the crest factor below the RMS.
    private var crests: Bool { boxes.loud != nil && (boxes.bars?.height ?? 0) > 210 }
    private var column: (CGRect, (Double) -> CGFloat)? {
        guard let r = boxes.bars else { return nil }
        let full = boxes.loud != nil && r.height > 150, b = CGRect(x: r.minX + 26, y: r.minY + (full ? 36 : 8), width: r.width - 34, height: r.height - (full ? crests ? 87 : 70 : 26))
        return (b, { v in b.minY + b.height * min(1, max(0, -v / 60)) })
    }
    private func bars(_ out: inout AnalyzerRenderer.Shapes) {
        let l = frame_.levels, green = SIMD4<Float>(0.27, 0.88, 0.54, 1), dark = SIMD4<Float>(0.09, 0.50, 0.29, 1), red = SIMD4<Float>(1, 0.42, 0.42, 1)
        if let (b, y) = column {
            for v in stride(from: 0.0, through: -60, by: b.height > 260 ? -3 : -6) { out.rect(CGRect(x: b.minX, y: y(v).rounded(), width: b.width, height: 1), SIMD4(1, 1, 1, v.truncatingRemainder(dividingBy: 6) == 0 ? 0.12 : 0.05)) }
            let w = boxes.loud == nil ? (b.width - 14) / 4 : (b.width - 4) / 2
            for c in 0..<2 {
                let x = b.minX + CGFloat(c) * (w + 2), p = y(AnalyzerView.level(Double(l.peak[c]))), q = y(AnalyzerView.level(l.rms[c])), t = y(AnalyzerView.level(Double(l.held[c])))
                out.rect(CGRect(x: x, y: p, width: w, height: max(0, b.maxY - p)), dark); out.rect(CGRect(x: x, y: q, width: w, height: max(0, b.maxY - q)), green)
                if l.held[c] > 0.001 { out.rect(CGRect(x: x, y: t, width: w, height: 1.5), l.held[c] >= 0.999 ? red : green) }
            }
            if boxes.loud == nil { for (c, v) in [l.momentary, l.short].enumerated() { let x = b.minX + 2 * w + 12 + CGFloat(c) * (w + 2); if v > -60 { out.rect(CGRect(x: x, y: y(v), width: w, height: b.maxY - y(v)), AnalyzerView.orange * SIMD4(1, 1, 1, c == 0 ? 0.6 : 1)) } } }
        }
        if let r = boxes.corr {
            let on = l.rms[0] + l.rms[1] > 1e-4
            for (k, v) in [l.balance, l.correlation].enumerated() {
                let b = CGRect(x: r.minX + 10, y: r.minY + 20 + CGFloat(k) * 30, width: r.width - 20, height: 4), at = { (v: Double) in b.midX + b.width / 2 * CGFloat(v) }, x = at(v), way = k == 0 ? l.ways.side : l.ways.corr
                out.rect(b, SIMD4(1, 1, 1, 0.10))
                for i in -4...4 { out.rect(CGRect(x: (at(Double(i) / 4) - 0.5).rounded(), y: b.minY - (i == 0 ? 3 : 1), width: 1, height: i == 0 ? 10 : 6), SIMD4(1, 1, 1, i == 0 ? 0.45 : 0.18)) }
                guard on else { continue }
                let c = k == 0 ? AnalyzerView.orange : v < 0 ? red : green
                // pale: where it has been in the last three seconds
                out.rect(CGRect(x: at(way.x), y: b.minY, width: max(1, at(way.y) - at(way.x)), height: 4), c * SIMD4(1, 1, 1, 0.45))
                out.rect(CGRect(x: x - 1, y: b.minY - 3, width: 2.5, height: 10), AnalyzerView.white)
            }
        }
    }
    /// Momentary, short, integrated and range side by side; next to the first two, how often every loudness came up. Above the target it is red.
    private struct Loud {
        let s: LoudScale, r: CGRect, top: CGFloat, foot: CGFloat, u: CGFloat, x: CGFloat, both: Bool
        init(_ r: CGRect, _ s: LoudScale) {
            self.r = r; self.s = s; both = r.width >= 240
            // all of it is as wide as the pane allows: bar, spread and their gaps in one unit
            u = (r.width - 30 - (both ? 26 : 8)) / 8.4; x = r.minX + 28
            size = min(26, max(11, u * 0.62)); units = r.height > 220
            top = r.minY + 10; foot = r.maxY - size * 1.25 - 20 - (units ? 11 : 0)
        }
        let size: CGFloat, units: Bool
        func y(_ v: Double) -> CGFloat { top + (foot - top) * min(1, max(0, (s.hi - v) / (s.hi - s.lo))) }
        func bar(_ k: Int) -> CGRect { CGRect(x: x + CGFloat(k) * 2.45 * u, y: top, width: k == 2 ? 1.9 * u : u, height: foot - top) }
        func spread(_ k: Int) -> CGFloat { bar(k).maxX + 2 }
        var wide: CGFloat { 1.2 * u }
        var span: CGRect { CGRect(x: bar(2).maxX + 0.5 * u, y: top, width: u, height: foot - top) }
        func middle(_ k: Int) -> CGFloat { k < 2 ? bar(k).minX + 1.08 * u : k == 2 ? bar(2).midX : span.midX }
        /// Lines, and which of them have a number.
        var lines: [(Double, Bool)] {
            let lu = (foot - top) / (s.hi - s.lo), step = lu > 26 ? 1.0 : lu > 4.5 ? 3 : 6, name = lu > 14 ? 3.0 : lu > 3 ? 6 : 12
            return stride(from: s.hi, through: s.lo, by: -step).map { ($0, ($0 - s.hi).truncatingRemainder(dividingBy: name) == 0) }
        }
    }
    private var loud: Loud? { boxes.loud.map { Loud($0, span) } }
    private func loudness(_ out: inout AnalyzerRenderer.Shapes, _ back: inout AnalyzerRenderer.Shapes) -> [AnalyzerRenderer.Spread] {
        guard let g = loud else { return [] }
        let l = frame_.levels, own = AnalyzerView.orange, red = SIMD4<Float>(0.93, 0.27, 0.24, 1), target = look.target < 0 ? look.target : 1, wide = CGRect(x: g.r.minX + 26, y: 0, width: g.r.width - 26 - (g.both ? 24 : 6), height: 1)
        for (v, named) in g.lines { back.rect(wide.offsetBy(dx: 0, dy: g.y(v).rounded()), SIMD4(1, 1, 1, named ? 0.15 : 0.065)) }
        for (k, v) in [l.momentary, l.short, l.integrated ?? -70].enumerated() {
            let b = g.bar(k); out.rect(CGRect(x: b.minX, y: g.foot, width: b.width, height: g.r.maxY - g.foot), own * SIMD4(1, 1, 1, 0.13))
            guard v > g.s.lo else { continue }
            let y = g.y(v), t = max(y, g.y(target))
            out.rect(CGRect(x: b.minX, y: t, width: b.width, height: max(0, g.foot - t)), own); if y < t { out.rect(CGRect(x: b.minX, y: y, width: b.width, height: t - y), red) }
        }
        if let s = l.span {
            let a = g.y(s.upperBound), b = g.y(s.lowerBound), r = g.span, c = SIMD4<Float>(0.86, 0.86, 0.86, 1)
            out.rect(CGRect(x: r.minX, y: a, width: r.width, height: 1.5), c); out.rect(CGRect(x: r.minX, y: b - 1.5, width: r.width, height: 1.5), c); out.rect(CGRect(x: r.midX, y: a, width: r.width / 2, height: max(1, b - a)), c)
        }
        if look.target < 0, look.target <= g.s.hi { out.rect(wide.offsetBy(dx: 0, dy: g.y(target).rounded()), SIMD4(1, 0.45, 0.40, 0.8)) }
        return [l.moments, l.shorts].enumerated().map { k, h in
            AnalyzerRenderer.Spread(values: h, x: Float(g.spread(k)), wide: Float(g.wide), top: Float(g.top), foot: Float(g.foot), hi: Float(g.s.hi), lo: Float(g.s.lo), target: Float(target), low: own, high: red)
        }
    }
    private var polar = Polar(), polarSeconds = 0.0, polarAt = Date.distantPast
    /// The polar meter: how much sound comes from every direction, and the highest peaks since Clear as a pale line around it.
    private func circle(_ out: inout AnalyzerRenderer.Shapes, _ back: inout AnalyzerRenderer.Shapes) {
        guard let (c, k) = ring else { return }
        let n = 72, unit = (0...n).map { let a = Float($0) / Float(n) * 2 * .pi; return SIMD2(sin(a), -cos(a)) }, m = SIMD2(Float(c.x), Float(c.y)), r = Float(k)
        for step in 1...4 { for i in 1...n { let q = r * Float(step) / 4; back.line(m + unit[i - 1] * q, m + unit[i] * q, SIMD4(1, 1, 1, step == 4 ? 0.22 : 0.11)) } }
        for u in [SIMD2<Float>(1, 0), SIMD2(0, 1)] { back.line(m - u * r, m + u * r, SIMD4(1, 1, 1, 0.12)) }
        func edge(_ v: [Float]) -> [SIMD2<Float>] { (0...Polar.count).map { i in let j = i % Polar.count, a = Float(j) / Float(Polar.count) * 2 * .pi; return m + SIMD2(-sin(a), -cos(a)) * (r * v[j]) } }
        let now = Polar.shape(polar.now), top = Polar.shape(polar.top.map { $0 * $0 }), o = AnalyzerView.orange
        if now.contains(where: { $0 > 0 }) { let e = edge(now); out.strip(e.map { (m, $0, o * SIMD4(1, 1, 1, 0.22), o * SIMD4(1, 1, 1, 0.5)) }); for i in 1..<e.count { out.line(e[i - 1], e[i], o) } }
        if look.hold, top.contains(where: { $0 > 0 }) { let e = edge(top); for i in 1..<e.count { out.line(e[i - 1], e[i], SIMD4(1, 0.86, 0.68, 0.55)) } }
    }
    private var ring: (CGPoint, CGFloat)? { boxes.polar.map { (CGPoint(x: $0.midX, y: $0.midY), min($0.width, $0.height) / 2 - 17) } }
    /// The scope: up is the middle, sideways is what differs between left and right.
    private func round(_ out: inout AnalyzerRenderer.Shapes) -> AnalyzerRenderer.Trace? {
        guard let r = boxes.scope else { return nil }
        let c = CGPoint(x: r.midX, y: r.midY), k = min(r.width, r.height) / 2 - 18, dim = SIMD4<Float>(1, 1, 1, 0.12)
        for (a, b) in [(CGPoint(x: -k, y: 0), CGPoint(x: k, y: 0)), (CGPoint(x: 0, y: -k), CGPoint(x: 0, y: k)), (CGPoint(x: -k * 0.7, y: -k * 0.7), CGPoint(x: k * 0.7, y: k * 0.7)), (CGPoint(x: k * 0.7, y: -k * 0.7), CGPoint(x: -k * 0.7, y: k * 0.7))] {
            out.line(CGPoint(x: c.x + a.x, y: c.y + a.y), CGPoint(x: c.x + b.x, y: c.y + b.y), dim)
        }
        let t = frame_.trace; guard t.count > 1 else { return nil }
        // quiet music fills the picture as well, up to 30 dB louder; it follows gently, so the picture does not pump
        var top: Float = 0; t.withUnsafeBufferPointer { for v in $0 { top = max(top, abs(v.x + v.y) / 2, abs(v.x - v.y) / 2) } }
        reach = top > reach ? top : max(top, reach * 0.985)
        let g = Float(k) * 0.5 * min(32, 0.95 / max(0.001, reach))
        return .init(points: t, at: SIMD2(Float(c.x), Float(c.y)), gain: g)
    }
    /// The frequencies that stand out of the average, strongest first.
    private func mark() {
        guard !frozen, picked == nil else { return }
        let old = marks, same = follows == marksNow; marks = []; marksNow = follows
        guard look.peaks else { calm = []; return }
        let all: [(layer: Int, curve: [Float], most: Int, tint: SIMD4<Float>)] = layers.isEmpty
            ? (master && (marksNow || frame_.seconds > 1) ? [(-1, (marksNow ? frame_.live : frame_.energy).first ?? [], 6, AnalyzerView.white)] : [])
            : frame_.layers.indices.filter { $0 < layers.count && (marksNow || layers[$0].strand.curves.seconds > 1) }.map { ($0, (marksNow ? frame_.layers[$0].live : frame_.layers[$0].energy).first ?? [], layers.count > 3 ? 1 : 2, layers[$0].tint) }
        // chosen from the last third of a second, so that the numbers can be read and do not jump about
        if !marksNow || calm.count != all.count || !same { calm = all.map(\.curve) } else { for (i, a) in all.enumerated() { calm[i] = zip(calm[i], a.curve).map { $0 + ($1 - $0) * 0.3 } } }
        for (i, a) in all.enumerated() where calm[i].count == FilterBank.count {
            let had = same && marksNow ? old.filter { $0.layer == a.layer }.map(\.band) : []
            marks += AnalyzerView.peaks(calm[i], a.most, Float(look.range), had).map { ($0, a.layer, a.tint) }
        }
    }
    /// `had`: what was marked a moment ago. It keeps its mark until another one stands out clearly more.
    static func peaks(_ e: [Float], _ most: Int, _ range: Float, _ had: [Int] = []) -> [Int] {
        let fine = AnalyzerView.even(e, 6), wide = AnalyzerView.even(e, 110)
        var found = (3..<e.count - 3).filter { fine[$0] > fine[$0 - 1] && fine[$0] >= fine[$0 + 1] && fine[$0] - wide[$0] > 3 && fine[$0] > -range }
            .map { i in (i, fine[i] - wide[i] + (had.contains { abs($0 - i) < 24 } ? 4 : 0)) }.sorted { $0.1 > $1.1 }.map(\.0)
        var keep: [Int] = []
        while let f = found.first, keep.count < most { keep.append(f); found.removeAll { abs($0 - f) < 64 } }
        return keep
    }
    static func even(_ x: [Float], _ half: Int) -> [Float] {
        var sum = [Double](repeating: 0, count: x.count + 1)
        for i in x.indices { sum[i + 1] = sum[i] + Double(x[i]) }
        return x.indices.map { let a = max(0, $0 - half), b = min(x.count, $0 + half + 1); return Float((sum[b] - sum[a]) / Double(b - a)) }
    }

    /// The frequency the mouse points at, in the curves or in the stereo picture.
    var pointed: Double? {
        guard let c = cursor else { return nil }
        if scale.box.contains(c) { return deep ? aimed.map { FilterBank.hz($0.band) } : scale.hz(c.x) }
        return floor.flatMap { $0.0.contains(c) ? $0.2(c.y) : nil }
    }

    // MARK: letters

    private static let small = NSFont.systemFont(ofSize: 10), mono = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold), fixed = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
    private static func write(_ s: String, _ p: CGPoint, _ f: NSFont = small, _ c: NSColor = NSColor(white: 0.62, alpha: 1), align: CGFloat = 0) {
        let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c]), z = a.size()
        a.draw(at: CGPoint(x: p.x - z.width * align, y: p.y))
    }
    static func number(_ v: Double, _ digits: Int = 1) -> String { let s = String(format: "%.\(digits)f", abs(v)); return (v < 0 && Double(s) != 0 ? "−" : "") + s }
    private func letters() {
        let s = scale, W = AnalyzerView.self
        var last = -100.0
        for (f, name) in AnalyzerScale.lines where !s.box.isEmpty && !deep {
            let x = Double(s.x(f)), wide = s.hi - s.lo < 900                     // closer up every line has its name
            guard let n = name ?? (wide ? (f < 1000 ? "\(Int(f))" : "\(Int(f / 1000))k") : nil), x >= s.box.minX - 1, x <= s.box.maxX + 1, x - last > 24 else { continue }
            W.write(n, CGPoint(x: x, y: s.box.maxY + 4), align: 0.5); last = x
        }
        if !s.box.isEmpty, differs { for v in stride(from: -diffSpan, through: diffSpan, by: diffStep) { W.write((v > 0 ? "+" : "") + W.number(v, 0), CGPoint(x: s.box.minX - 6, y: min(s.box.maxY - 11, height(diff: v) - 6)), align: 1) } }
        else if !s.box.isEmpty, !deep { for v in stride(from: 0.0, through: -s.range, by: -20) { W.write(W.number(v, 0), CGPoint(x: s.box.minX - 6, y: min(s.box.maxY - 11, s.y(v) - 6)), align: 1) } }
        if let r = boxes.stereo {
            let (b, place, _) = floor!
            W.write("L", CGPoint(x: b.minX, y: r.minY + 6)); W.write("Stereo", CGPoint(x: b.midX, y: r.minY + 6), align: 0.5); W.write("R", CGPoint(x: b.maxX, y: r.minY + 6), align: 1)
            var last = CGFloat.infinity
            for (f, name) in AnalyzerScale.lines { if let name, last - place(f) > 16 { W.write(name, CGPoint(x: b.minX - 4, y: place(f) - 6), .systemFont(ofSize: 9), align: 1); last = place(f) } }
        }
        if let (b, y) = column {
            for v in stride(from: 0.0, through: -54, by: b.height > 130 ? -6 : -12) { W.write(W.number(v, 0), CGPoint(x: b.minX - 4, y: y(v) - 6), .systemFont(ofSize: 9), align: 1) }
            let w = boxes.loud == nil ? (b.width - 14) / 4 : (b.width - 4) / 2
            if boxes.loud == nil || boxes.bars!.height <= 150 { for (i, n) in (boxes.loud == nil ? ["L", "R", "M", "S"] : ["L", "R"]).enumerated() { W.write(i < 2 ? n : i == 2 ? "LUFS" : "", CGPoint(x: i < 2 ? b.minX + CGFloat(i) * (w + 2) + w / 2 : b.minX + 3 * w + 13, y: b.maxY + 3), .systemFont(ofSize: 9), align: 0.5) } }
        }
        if let g = loud {
            for (v, named) in g.lines where named && g.y(v) < g.foot - 5 { W.write(W.number(v, 0), CGPoint(x: g.r.minX + 23, y: g.y(v) - 6), .systemFont(ofSize: 9), align: 1); if g.both { W.write(W.number(v, 0), CGPoint(x: g.r.maxX - 21, y: g.y(v) - 6), .systemFont(ofSize: 9)) } }
            let f = NSFont.systemFont(ofSize: min(12, max(8, g.u * 0.37)))
            for (k, n) in ["Momentary", g.u > 24 ? "Short term" : "Short", "Integrated", "Range"].enumerated() {
                W.write(n, CGPoint(x: g.middle(k), y: g.foot + 4), f, align: 0.5)
                if g.units { W.write(k == 3 ? "LU" : "LUFS", CGPoint(x: g.middle(k), y: g.r.maxY - 14), .systemFont(ofSize: 9), NSColor(white: 0.45, alpha: 1), align: 0.5) }
            }
        }
        if let r = boxes.corr {
            for (k, n) in [("L", "Balance", "R"), ("−1", "Correlation", "+1")].enumerated() {
                let y = r.minY + 4 + CGFloat(k) * 30
                W.write(n.0, CGPoint(x: r.minX + 9, y: y), .systemFont(ofSize: 9)); W.write(n.2, CGPoint(x: r.maxX - 9, y: y), .systemFont(ofSize: 9), align: 1); if r.width >= 140 { W.write(n.1, CGPoint(x: r.midX - 12, y: y), .systemFont(ofSize: 9), align: 0.5) }
            }
        }
        if let r = boxes.scope { let k = min(r.width, r.height) / 2 - 12; for (n, x, y) in [("M", 0.0, -1.0), ("S", 1, 0), ("L", -0.72, -0.72), ("R", 0.72, -0.72)] { W.write(n, CGPoint(x: r.midX + x * k, y: r.midY + y * k - 6), .systemFont(ofSize: 9), NSColor(white: 0.45, alpha: 1), align: 0.5) } }
        if let (c, k) = ring {
            for (n, x, y) in [("M", 0.0, -1.0), ("S", 0, 1), ("L", -1, 0), ("R", 1, 0)] { W.write(n, CGPoint(x: c.x + x * (k + 9), y: c.y + y * (k + 9) - 6), .systemFont(ofSize: 9), align: 0.5) }
            if k > 52 { for (i, v) in [-36.0, -24, -12].enumerated() { let q = k * CGFloat(i + 1) / 4 * 0.707; W.write(W.number(v, 0), CGPoint(x: c.x + q + 1, y: c.y + q - 9), .systemFont(ofSize: 8), NSColor(white: 0.6, alpha: 1)) } }
        }
        if !note.isEmpty {
            let p = NSMutableParagraphStyle(); p.alignment = .center
            let a = NSAttributedString(string: note, attributes: [.font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: NSColor(white: 0.72, alpha: 1), .paragraphStyle: p]), in_ = s.box.isEmpty ? bounds : s.box, w = min(360, in_.width - 20)
            a.draw(with: CGRect(x: in_.midX - w / 2, y: in_.minY + in_.height * 0.22, width: w, height: 90), options: .usesLineFragmentOrigin)
        }
    }
    private func ink(_ s: String, _ p: CGPoint, _ f: NSFont = small, _ c: SIMD4<Float> = SIMD4(0.62, 0.62, 0.62, 1), align: CGFloat = 0) { painter.letters.put(s, p, f, c, align: align) }
    private func numbers() {
        let l = frame_.levels, W = AnalyzerView.self, big = SIMD4<Float>(0.93, 0.93, 0.93, 1), db = { (v: Double) in v > -70 ? W.number(v) : "–" }
        let hot = SIMD4<Float>(1, 0.42, 0.42, 1), top = l.truePeak > 0.0003 ? W.number(20 * log10(Double(l.truePeak))) : "–"
        if let g = loud {
            let f = NSFont.monospacedDigitSystemFont(ofSize: g.size, weight: .semibold)
            for (k, v) in [l.momentary, l.short, l.integrated ?? -70].enumerated() { ink(db(v), CGPoint(x: g.middle(k), y: g.foot + 16), f, look.target < 0 && v > look.target ? hot : big, align: 0.5) }
            ink(l.range.map { W.number($0) } ?? "–", CGPoint(x: g.middle(3), y: g.foot + 16), f, big, align: 0.5)
            if let r = boxes.bars, let (b, _) = column, r.height > 150 {
                let w = (b.width - 4) / 2, f = NSFont.monospacedDigitSystemFont(ofSize: min(14, max(10, w * 0.26)), weight: .semibold)
                ink("True peak", CGPoint(x: b.midX, y: r.minY + 4), .systemFont(ofSize: 9), align: 0.5); ink("RMS", CGPoint(x: b.midX, y: r.maxY - (crests ? 31 : 14)), .systemFont(ofSize: 9), align: 0.5)
                if crests { ink("Crest", CGPoint(x: b.midX - 3, y: r.maxY - 15), .systemFont(ofSize: 9), align: 1); ink(l.crest.map { W.number($0) + " dB" } ?? "–", CGPoint(x: b.midX + 2, y: r.maxY - 16.5), W.mono, big) }
                for c in 0..<2 {
                    let x = b.minX + CGFloat(c) * (w + 2) + w / 2, p = Double(l.tops[c]), q = W.level(l.rms[c])
                    ink(p > 0.0003 ? W.number(20 * log10(p)) : "–", CGPoint(x: x, y: r.minY + 16), f, p > 1 ? hot : big, align: 0.5); ink(q > -60 ? W.number(q) : "–", CGPoint(x: x, y: b.maxY + 3), f, big, align: 0.5)
                }
            }
        }
        if let r = boxes.corr, l.rms[0] + l.rms[1] > 1e-4 {
            let d = 10 * log10(max(1e-9, l.rms[1] * l.rms[1]) / max(1e-9, l.rms[0] * l.rms[0])), f = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
            for (k, s) in [abs(d) < 0.05 ? "0 dB" : (d < 0 ? "L " : "R ") + W.number(abs(d)) + " dB", W.number(l.correlation, 2)].enumerated() { ink(s, CGPoint(x: r.midX + (r.width < 140 ? 0 : k == 0 ? 10 : 17), y: r.minY + 3.5 + CGFloat(k) * 30), f, k == 1 && l.correlation < 0 ? hot : big, align: r.width < 140 ? 0.5 : 0) }
        }
        guard let t = boxes.table else { return }
        let rows: [(String, String, SIMD4<Float>)] = [("Integrated", l.integrated.map(db) ?? "–", W.orange), ("Short", db(l.short), big), ("Momentary", db(l.momentary), big), ("Range", l.range.map { W.number($0) } ?? "–", big),
                                                 ("True peak", top, l.truePeak > 1 ? hot : big), ("Crest", l.crest.map { W.number($0) } ?? "–", big)]
        for (i, r) in rows.enumerated() {
            let y = t.minY + 7 + CGFloat(i) * 18.5
            let room = t.width >= 146; ink(r.0, CGPoint(x: t.minX + 9, y: y)); if room { ink(["LUFS", "LUFS", "LUFS", "LU", "dBTP", "dB"][i], CGPoint(x: t.maxX - 8, y: y + 1), .systemFont(ofSize: 9), SIMD4(0.45, 0.45, 0.45, 1), align: 1) }
            ink(r.1, CGPoint(x: t.maxX - (room ? 36 : 8), y: y - 1), W.mono, r.2, align: 1)
        }
    }
    private func readout() {
        let s = scale, W = AnalyzerView.self
        if look.meters, !s.box.isEmpty, boxes.table == nil, boxes.loud == nil, let i = frame_.levels.integrated {      // too narrow for the table: the two numbers that matter
            let p = Double(frame_.levels.truePeak)
            ink("\(W.number(i)) LUFS   \(p > 0.0003 ? W.number(20 * log10(p)) : "–") dBTP", CGPoint(x: s.box.maxX - 6, y: s.box.minY + 6), W.mono, W.orange, align: 1)
        }
        var taken: [CGRect] = []
        let bold = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
        home = nil
        if let scene { for l in Spectrum3D.labels(scene) {
            var c = SIMD4<Float>(0.72, 0.72, 0.72, l.opacity)
            if case .layer(let n) = l.kind { let t = scene.layers.first { $0.number == n }?.curves.first?.color ?? AnalyzerView.light; c = SIMD4(t.x, t.y, t.z, max(0.6, l.opacity)) }
            let w = CGFloat(l.text.count) * 6; taken.append(CGRect(x: l.at.x - w * l.align, y: l.at.y - 6, width: w, height: 12)); ink(l.text, CGPoint(x: l.at.x, y: l.at.y - 6), W.fixed, c, align: l.align)
        } }
        if closer || large, !s.box.isEmpty {
            let t = closer ? "Whole range" : "Whole picture", w = painter.letters.width(t, bold), r = CGRect(x: s.box.maxX - w - 14, y: lowest + 1, width: w + 14, height: 20)
            home = r; plates.append(r); taken.append(r); ink(t, CGPoint(x: r.minX + 7, y: r.minY + 3), bold, AnalyzerView.orange)
        }
        for p in pins { if let (at, db, c) = spot(p) {
            let hz = FilterBank.hz(Double(p.band)), t = (hz < 1000 ? "\(Int(hz.rounded())) Hz" : String(format: "%.2f kHz", hz / 1000)) + "  " + (differs && db > 0 ? "+" : "") + W.number(db), w = painter.letters.width(t, bold)
            var r = CGRect(x: min(max(s.box.minX, at.x - w / 2), s.box.maxX - w), y: p.dip ? at.y + 8 : at.y - 21, width: w, height: 13)
            if r.minY < s.box.minY { r.origin.y = at.y + 8 } else if r.maxY > s.box.maxY { r.origin.y = at.y - 21 }
            // two marks close together stand above each other
            for _ in 0..<4 where taken.contains(where: { $0.intersects(r) }) { r.origin.y -= 13 }
            taken.append(r); plates.append(r.insetBy(dx: -4, dy: -1)); ink(t, r.origin, bold, c)
        } }
        if differs, cursor.map({ !s.box.contains($0) }) ?? true, frame_.ends.count == 2 {
            ink(frame_.ends[0].name + " is louder", CGPoint(x: s.box.minX + 8, y: s.box.minY + 6), bold, frame_.ends[0].tint); ink(frame_.ends[1].name + " is louder", CGPoint(x: s.box.minX + 8, y: s.box.maxY - 20), bold, frame_.ends[1].tint)
        }
        if let h = held {
            for p in tops {
                let t = p.hz < 1000 ? "\(Int(p.hz.rounded())) Hz" : String(format: "%.1f kHz", p.hz / 1000), w = painter.letters.width(t, bold) + 12
                let r = CGRect(x: min(max(s.box.minX, p.at.x - w / 2), s.box.maxX - w), y: max(s.box.minY, p.at.y - 26), width: w, height: 18)
                if taken.contains(where: { $0.intersects(r) }) { continue }
                taken.append(r); tags.append(r); ink(t, CGPoint(x: r.minX + 6, y: r.minY + 2.5), bold, SIMD4(0.05, 0.05, 0.05, 1))
            }
            ink(h.name + " · held", CGPoint(x: s.box.minX + 8, y: s.box.maxY - 20), bold, AnalyzerView.white)
        }
        if look.peaks, averages, !differs, picked == nil {
            for m in marks { guard let db = height(m), db > -s.range else { continue }; let hz = FilterBank.hz(Double(m.band)), at = put(m.band, db, number(m)), x = at.x, y = at.y, n = hz < 1000 ? "\(Int(hz.rounded()))" : String(format: "%.1fk", hz / 1000), r = CGRect(x: x - 16, y: y - 18, width: 32, height: 13)
                if inside(m.band) && s.box.contains(at) && r.minY > s.box.minY && !taken.contains(where: { $0.intersects(r) }) { taken.append(r); ink(n, CGPoint(x: x, y: r.minY), .systemFont(ofSize: 9.5, weight: .semibold), SIMD4(0.95, 0.95, 0.95, 1), align: 0.5) } }
        }
        guard let c = cursor, let hz = pointed, let live = frame_.live.first else { return }
        guard s.box.contains(c) else {
            // the stereo picture: the frequency, and where it stands
            guard let (b, _, _) = floor, !frame_.stage.isEmpty else { return }
            let v = frame_.stage[min(frame_.stage.count - 1, max(0, Int(FilterBank.band(hz) / 1920 * Double(frame_.stage.count))))], side = Int((v.at * 100).rounded())
            let f = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium), quiet = v.power < 1e-9
            let l = [hz < 1000 ? "\(Int(hz.rounded())) Hz" : String(format: "%.1f kHz", hz / 1000), quiet ? "–" : side == 0 ? "centre" : side < 0 ? "\(-side) L" : "\(side) R"] + (quiet ? [] : ["width \(Int((min(1, v.wide) * 100).rounded()))"] + (v.against > 0.25 ? ["fades in mono"] : []))
            let w = l.map { painter.letters.width($0, f) }.max() ?? 0, h = CGFloat(l.count) * 12, x = min(max(b.minX, c.x + 8), b.maxX - w - 6), y = c.y < b.midY ? c.y + 8 : c.y - h - 10
            plate = CGRect(x: x, y: y, width: w + 8, height: h + 4)
            for (i, s) in l.enumerated() { ink(s, CGPoint(x: x + 4, y: y + 2 + CGFloat(i) * 12), f, SIMD4(0.95, 0.95, 0.95, 1)) }
            return
        }
        let i = min(FilterBank.count - 1, max(0, Int(FilterBank.band(hz).rounded()))), v = { (l: [Float]?) in l.map { $0[i] > -119 ? W.number(Double($0[i])) : "–" } ?? "–" }
        let pale = SIMD4<Float>(0.75, 0.75, 0.75, 1); var all: [(String, SIMD4<Float>)] = [(hz < 1000 ? String(format: "%.1f Hz", hz) : String(format: "%.2f kHz", hz / 1000), SIMD4(0.96, 0.96, 0.96, 1)), (AnalyzerScale.note(hz), W.orange), ("Now " + v(live), pale)]
        if differs { all.removeLast(); all.append((difference(at: hz).map { ($0 > 0 ? "+" : "") + W.number($0) + " dB" } ?? "–", AnalyzerView.white)) }
        else if !layers.isEmpty { all.removeLast(); for (k, f) in frame_.layers.enumerated() where k < layers.count { all.append((layers[k].name.prefix(14) + " " + (look.energy ? f.energy : f.live).map { v($0) }.joined(separator: " / "), layers[k].tint)) } }
        else { if look.energy { all.append(("Energy " + v(frame_.energy.first), pale)) }
        if look.hold { all.append(("Hold " + v(frame_.hold.first), pale)) } }
        if !differs { for (k, f) in frame_.stills.enumerated() where k < stills.count { all.append((stills[k].name.prefix(16) + " " + f.energy.map { v($0) }.joined(separator: " / "), stills[k].tint)) } }
        let f = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), wide = all.map { painter.letters.width($0.0, f) + 10 }, z = wide.reduce(-10, +)
        var x = min(max(s.box.minX + 6, c.x + 10), s.box.maxX - z - 14)
        plate = CGRect(x: x - 7, y: s.box.minY + 5, width: z + 14, height: 20)
        for (a, w) in zip(all, wide) { ink(a.0, CGPoint(x: x, y: s.box.minY + 8), f, a.1); x += w }
    }

    // MARK: the mouse

    private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func mouseMoved(with e: NSEvent) {
        let p = at(e); showKnobs(boxes.plot.contains(p))
        if [strip, knobs].contains(where: { !$0.isHidden && $0.frame.contains(p) }) { cursor = nil; aimed = nil; hover = nil; NSCursor.arrow.set(); stale = true; stir(); return }
        let g = boxes.gaps.firstIndex { $0.at.insetBy(dx: $0.at.height > $0.at.width ? -3 : 0, dy: $0.at.height > $0.at.width ? 0 : -3).contains(p) }
        if g != hover { hover = g; stir() }
        aimed = deep && scale.box.contains(p) ? aim(p) : nil; if !scale.box.contains(p) { gripped = false }
        if let g { (boxes.gaps[g].at.height > boxes.gaps[g].at.width ? NSCursor.resizeLeftRight : .resizeUpDown).set() } else { (look.pick && under(p) != nil ? NSCursor.pointingHand : turns(p) ? .openHand : .arrow).set() }
        cursor = g == nil && (scale.box.contains(p) || floor?.0.contains(p) == true) ? p : nil; stale = true; stir()
    }
    override func mouseExited(with e: NSEvent) { if NSEvent.pressedMouseButtons == 0 { showKnobs(false) }; keep(); gripped = false; cursor = nil; hover = nil; NSCursor.arrow.set(); stale = true; stir() }
    override func mouseDown(with e: NSEvent) {
        mouseMoved(with: e)
        if let g = hover {
            if e.clickCount == 2 { resized?(AnalyzerView.standard(boxes.gaps[g].left, boxes.gaps[g].right, look)); return }
            // what is seen now is what is moved, also where a small window has made something narrower
            var l = look; for one in AnalyzerPanes(bounds.width, bounds.height, look).list { l[keyPath: AnalyzerPanes.key(one.pane)] = Double(one.wide) }
            grab = (g, boxes.gaps[g].left == nil && boxes.gaps[g].right == nil ? at(e).y : at(e).x, l); stir()
        } else if home?.contains(at(e)) == true { press = nil; whole(); keep()
        } else if scale.box.contains(at(e)) {
            gripped = deep; turning = turns(at(e))
            // the first of two clicks has set a mark that nobody wanted
            if e.clickCount == 2 { if let u = unpinned { pins = u }; if let u = unpicked { picked = u }; unpinned = nil; unpicked = nil; press = nil; whole(); if deep { look.camera = .standard; moved = true; arrangeKnobs() } } else if e.clickCount == 1 { press = at(e) }
        }
    }
    /// A border as it is at the start.
    static func standard(_ a: AnalyzerPanes.Pane?, _ b: AnalyzerPanes.Pane?, _ look: AnalyzerLook) -> AnalyzerLook {
        var l = look; let d = AnalyzerLook()
        for p in [a, b].compactMap({ $0 }) { l[keyPath: AnalyzerPanes.key(p)] = d[keyPath: AnalyzerPanes.key(p)] }
        if a == nil && b == nil { l.low = d.low }
        return l
    }
    /// A border moved by so many points: the curves give or take, or the two beside it do.
    static func moved(_ a: AnalyzerPanes.Pane?, _ b: AnalyzerPanes.Pane?, by d: CGFloat, in size: CGSize, _ look: AnalyzerLook) -> AnalyzerLook {
        var l = look
        guard let b else { l.low = min(0.7, max(0.25, look.low - Double(d / max(1, size.height)))); return l }
        let kb = AnalyzerPanes.key(b), wide = CGFloat(look[keyPath: kb])
        if let a {
            let ka = AnalyzerPanes.key(a), left = CGFloat(look[keyPath: ka]), by = min(wide - AnalyzerPanes.least(b), max(AnalyzerPanes.least(a) - left, d))
            l[keyPath: ka] = Double(left + by); l[keyPath: kb] = Double(wide - by)
        } else { l[keyPath: kb] = Double(max(AnalyzerPanes.least(b), wide - max(d, -max(0, AnalyzerPanes(size.width, size.height, look).plot - AnalyzerPanes.plotLeast)))) }
        return l
    }
    override func mouseDragged(with e: NSEvent) {
        if let g = grab {
            guard boxes.gaps.indices.contains(g.gap) else { return }
            let b = boxes.gaps[g.gap]; look = AnalyzerView.moved(b.left, b.right, by: (b.right == nil ? at(e).y : at(e).x) - g.from, in: bounds.size, g.look)
            return
        }
        if let p = press, hypot(at(e).x - p.x, at(e).y - p.y) < 3 { return }
        press = nil
        if turning { turn(e.deltaX, e.deltaY); return }
        guard scale.box.contains(at(e)) else { return }
        if large { let c = look.camera, b = scale.box; look.camera = c.moved(to: CGPoint(x: c.x + e.deltaX / b.width, y: c.y + e.deltaY / b.height)); moved = true; aimed = nil } else { scale.move(-e.deltaX) }
        cursor = nil; text.needsDisplay = true; stale = true; stir()
    }
    override func mouseUp(with e: NSEvent) {
        if let p = press { press = nil; unpinned = nil; unpicked = nil; if look.pick { unpicked = .some(picked); pick(p) } else { unpinned = pins; pin(p) } }
        turning = false; keep()
        guard grab != nil else { return }; grab = nil; resized?(look); mouseMoved(with: e) }
    override func scrollWheel(with e: NSEvent) {
        let p = at(e); guard scale.box.contains(p) else { return }
        let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 8
        if e.phase.contains(.began) || (e.phase.isEmpty && e.momentumPhase.isEmpty) { across = nil }
        if across == nil, e.scrollingDeltaX != 0 || e.scrollingDeltaY != 0 { across = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) }
        // two fingers on the way to somewhere else must not change the range: closer only with ⌘, or with a pinch
        if e.modifierFlags.contains(.command) { scale.zoom(exp(Double(e.scrollingDeltaY * k) * 0.012), at: anchor(p)) }
        else if closer, deep ? across == true : abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) { scale.move(-e.scrollingDeltaX * k) }
        // the picture in 3D: only once it has been clicked, until the mouse leaves it, and without the run-out of a trackpad
        else if deep, gripped, e.momentumPhase.isEmpty {
            if across == true { look.camera = look.camera.turned(by: CGSize(width: -e.scrollingDeltaX * k, height: 0)) }
            else { look.camera.depth = min(1.5, max(0, look.camera.depth + Double(e.scrollingDeltaY * k) * 0.005)) }
            moved = true
        } else { return }
        if shown { arrangeKnobs() }
        text.needsDisplay = true; stale = true; stir()
    }
    override func magnify(with e: NSEvent) {
        let p = at(e), b = scale.box; guard boxes.plot.contains(p) else { return }
        // in 3D the picture itself comes closer; flat it fills its room already, and the range becomes narrower
        if deep { look.camera = look.camera.sized(look.camera.size * (1 + Double(e.magnification)), at: CGPoint(x: (p.x - b.midX) / b.width, y: (p.y - b.midY) / b.height)); moved = true; aimed = nil }
        else { scale.zoom(1 + Double(e.magnification), at: p.x) }
        if shown { arrangeKnobs() }
        text.needsDisplay = true; stale = true; stir()
    }

    /// So many pictures as on the screen, letters included, but without one: to measure what they cost.
    func rehearse(_ n: Int, each: () -> Void) {
        let k = 2, w = Int(bounds.width) * k, h = Int(bounds.height) * k
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: AnalyzerRenderer.format, width: w, height: h, mipmapped: false); d.usage = .renderTarget; d.storageMode = .private
        let m = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: AnalyzerRenderer.format, width: w, height: h, mipmapped: false); m.textureType = .type2DMultisample; m.sampleCount = AnalyzerRenderer.samples; m.usage = .renderTarget; m.storageMode = .private
        guard let t = painter.device.makeTexture(descriptor: d), let ms = painter.device.makeTexture(descriptor: m) else { return }
        let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = ms; p.colorAttachments[0].resolveTexture = t; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].storeAction = .multisampleResolve
        func letter(_ o: Overlay) {
            guard o.needsDisplay, o.bounds.width > 1, let c = CGContext(data: nil, width: Int(o.bounds.width) * k, height: Int(o.bounds.height) * k, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return }
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true); c.scaleBy(x: 2, y: 2); o.paint?(o.bounds); NSGraphicsContext.restoreGraphicsState(); o.needsDisplay = false
        }
        for _ in 0..<n { autoreleasepool { each(); step { render(p, pixels: CGSize(width: w, height: h), show: nil) }; letter(text) } }
    }

    /// The whole picture as an image, letters included, without a screen.
    func picture(_ k: CGFloat = 2) -> NSBitmapImageRep? {
        count = 0; gather(); mark(); stale = true
        let w = Int(bounds.width * k), h = Int(bounds.height * k), d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: AnalyzerRenderer.format, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        let m = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: AnalyzerRenderer.format, width: w, height: h, mipmapped: false); m.textureType = .type2DMultisample; m.sampleCount = AnalyzerRenderer.samples; m.usage = .renderTarget; m.storageMode = .private
        guard let t = painter.device.makeTexture(descriptor: d), let ms = painter.device.makeTexture(descriptor: m) else { return nil }
        let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = ms; p.colorAttachments[0].resolveTexture = t; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].storeAction = .multisampleResolve; p.colorAttachments[0].clearColor = clearColor
        render(p, pixels: CGSize(width: w, height: h), show: nil, wait: true)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 4 * w, bitsPerPixel: 32), let q = rep.bitmapData else { return nil }
        t.getBytes(q, bytesPerRow: 4 * w, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        for i in stride(from: 0, to: 4 * w * h, by: 4) { swap(&q[i], &q[i + 2]) }
        rep.size = bounds.size
        guard let g = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g.cgContext, flipped: true)
        g.cgContext.translateBy(x: 0, y: bounds.height); g.cgContext.scaleBy(x: 1, y: -1)
        letters()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
}
