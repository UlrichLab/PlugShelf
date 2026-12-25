import AppKit
import Metal
import MetalKit

/// How the analyzer looks; remembered between starts.
struct AnalyzerLook: Codable, Equatable {
    enum Sides: String, Codable { case both, ms, lr }
    var sides = Sides.both, energy = true, hold = true, peaks = true, rainbow = true
    var stereo = true, meters = true, scope = true, onTop = true, autoClear = true
    var detail = "high", slope = 0.0, fall = 0.15, smooth = 0.0, range = 80.0, reference = "", source = "live"
    var loudness = true, list = true, target = -14.0                     // a target of 0 is none
    /// What is shown beside each other, and how wide; `low`: how much of the height the lower row has where there is no room beside.
    var plot = true, corr = true, stereoWide = 118.0, levelsWide = 148.0, loudWide = 270.0, low = 0.45, loudScale = "fit", polar = false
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
struct AnalyzerLayer { let number: Int, name: String, tint: SIMD4<Float>, strand: Strand, offset: Double; var smooth = 0.0 }
/// Where two tracks are in each other's way: both strong at the same frequency.
enum Overlap {
    /// 0 … 1 for every filter. `rows`: the average level of each track in dB, already moved by its offset.
    static func of(_ rows: [[Float]]) -> [Float] {
        let n = FilterBank.count, use = rows.filter { $0.count == n && ($0.max() ?? -150) > -90 }
        guard use.count > 1 else { return [Float](repeating: 0, count: n) }
        let floor = use.map { ($0.max() ?? 0) - 30 }
        return (0..<n).map { i in
            var a: Float = -200, b: Float = -200
            for k in use.indices where use[k][i] > floor[k] { let v = use[k][i]; if v > a { b = a; a = v } else if v > b { b = v } }
            return b > -199 ? max(0, 1 - (a - b) / 12) : 0
        }
    }
    /// The widest places, low to high.
    static func ranges(_ o: [Float], most: Int = 3) -> [(Double, Double)] {
        var found: [(Int, Int, Float)] = [], from = -1, sum: Float = 0, gap = 0
        for i in 0...o.count {
            if i < o.count, o[i] > 0.35 { if from < 0 { from = i; sum = 0 }; sum += o[i]; gap = 0 }
            else if from >= 0 { gap += 1; if gap > 12 || i == o.count { let to = i - gap; if to - from >= 16 { found.append((from, to, sum)) }; from = -1 } }
        }
        return found.sorted { $0.2 > $1.2 }.prefix(most).sorted { $0.0 < $1.0 }.map { (FilterBank.hz(Double($0.0)), FilterBank.hz(Double($0.1))) }
    }
}
/// A curve to compare with: how loud every sixth of an octave from 20 Hz is, where a flat line is pink noise.
struct AnalyzerReference { let name: String, db: [Float], own: Bool }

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
    func draw(_ pass: MTLRenderPassDescriptor, size: CGSize, pixels: CGSize, scale s: AnalyzerScale, slope: Double, behind: Shapes, curves: [Curve], front: Shapes, spreads: [Spread] = [], trace: Trace? = nil, show: MTLDrawable?, wait: Bool = false) {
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
        var stage: [(at: Float, wide: Float, power: Float)] = [], calm: [(at: Float, wide: Float, power: Float)] = []
        var levels = Analyzer.Levels(), trace: [SIMD2<Float>] = [], seconds = 0.0
        var layers: [(live: [Float], energy: [Float], hold: [Float])] = [], overlap: [Float] = []
    }
    private struct Boxes { var plot = CGRect.zero, stereo: CGRect?, bars: CGRect?, table: CGRect?, corr: CGRect?, scope: CGRect?, polar: CGRect?, loud: CGRect?, gaps: [(at: CGRect, left: AnalyzerPanes.Pane?, right: AnalyzerPanes.Pane?)] = [] }
    let source: Analyzer, painter: AnalyzerRenderer
    var look = AnalyzerLook() { didSet { source.curves.fall = look.fall; scale.range = look.range; arrange() } }
    var reference: AnalyzerReference? { didSet { stir() } }
    /// A few times a second while it draws.
    var beat: (() -> Void)?
    var note = "" { didSet { if note != oldValue { text.needsDisplay = true } } }
    var frozen = false { didSet { stir() } }
    /// The tracks on top of each other, and whether the master is there as well.
    var layers: [AnalyzerLayer] = [] { didSet { frame_.layers = []; frame_.overlap = []; marks = []; stale = true; stir() } }
    var master = true { didSet { stale = true; stir() } }
    /// Where the tracks shown are in each other's way.
    var overlaps: [(Double, Double)] { Overlap.ranges(frame_.overlap) }
    private(set) var scale = AnalyzerScale()
    private var boxes = Boxes(), frame_ = Frame(), count = 0, until = Date(), cursor: CGPoint?, marks: [(hz: Double, db: Double, tint: SIMD4<Float>)] = [], lift: Double?
    private var hover: Int?, grab: (gap: Int, from: CGFloat, look: AnalyzerLook)?, span = LoudScale(), kind = "", reach: Float = 0
    /// The user has moved a border.
    var resized: ((AnalyzerLook) -> Void)?
    /// What stands still is written by macOS; everything that changes while it plays comes from `painter.letters`.
    private let text = Overlay()
    private var stale = true, back = AnalyzerRenderer.Shapes(), front = AnalyzerRenderer.Shapes(), plate: CGRect?
    /// Ranges of the stereo picture: 24 in every octave.
    static let rows = 240
    private static let near = (0...7).map { exp(-Float($0 * $0) / 12) }
    /// 1 where bass should stand in the middle, up to 100 Hz; 0 from 200 Hz on, where width is welcome.
    static let bass = (0..<rows).map { Float(min(1, max(0, 1 - log2(FilterBank.hz((Double($0) + 0.5) * 1920 / Double(rows)) / 100)))) }
    /// How much of a warning a row is: only a wide bass is one.
    static func warns(_ row: Int, _ wide: Float) -> Float { bass[row] * min(1, max(0, (wide - 0.2) / 0.25)) }
    static let ground = SIMD4<Float>(0.066, 0.066, 0.066, 1), orange = SIMD4<Float>(1, 0.682, 0.329, 1), blue = SIMD4<Float>(0.42, 0.72, 1, 1), white = SIMD4<Float>(1, 1, 1, 1)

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
        colorPixelFormat = AnalyzerRenderer.format; sampleCount = AnalyzerRenderer.samples; preferredFramesPerSecond = 60
        clearColor = MTLClearColor(red: 0.106, green: 0.106, blue: 0.106, alpha: 1); delegate = self
        text.wantsLayer = true; addSubview(text); text.paint = { [unowned self] _ in letters() }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        arrange()
    }
    required init(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { isPaused = true } else { stir() } }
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
        scale.box = b.plot.isEmpty ? .zero : CGRect(x: b.plot.minX + 30, y: b.plot.minY + 8, width: max(1, b.plot.width - 40), height: max(1, b.plot.height - 28))
        text.frame = bounds; text.needsDisplay = true; stale = true
        stir()
    }
    /// Levels, correlation and scope share one column.
    private func column(_ r: CGRect, _ b: inout Boxes, table: Bool) {
        let pad = AnalyzerPanes.gap; var y = r.minY, foot = r.maxY, both = look.scope && look.polar
        if look.scope || look.polar {
            // the levels need their height; where that leaves too little for two, the polar meter stays: it has been chosen
            let free = r.height - (look.corr ? 64 + pad : 0) - (look.meters ? 170 : 0) - (table ? 104 + pad : 0), beside = r.width >= 240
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
            if table { b.table = CGRect(x: r.minX, y: y, width: r.width, height: 104); y += 104 + pad }
            b.bars = foot - y > 60 ? CGRect(x: r.minX, y: y, width: r.width, height: foot - y) : nil
        }
    }
    /// Something changed: draw for a moment, even when nothing plays.
    func stir() { until = Date().addingTimeInterval(0.4); if window?.occlusionState.contains(.visible) ?? false { isPaused = false } }
    func whole() { scale.lo = 0; scale.hi = AnalyzerScale.whole; text.needsDisplay = true; stir() }

    // MARK: each picture

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { stir() }
    func draw(in view: MTKView) {
        if !source.moving && Date() > until { isPaused = true }
        guard let d = currentDrawable, let p = currentRenderPassDescriptor else { return }
        step { render(p, pixels: drawableSize, show: d) }
    }
    private func step(_ draw: () -> Void) {
        gather(); draw()
        if count % 6 == 5 { stale = true }
        if count % 20 == 0 { mark(); stale = true }
        if count % 12 == 0 { beat?() }
        count += 1
    }
    private var parts: [Curves.Part] { look.sides == .both ? [.all] : look.sides == .ms ? [.middle, .side] : [.left, .right] }
    private func gather() {
        guard !frozen else { return }
        let c = source.curves, p = parts
        frame_.live = p.map { Curves.db(c.live($0), smooth: look.smooth) }
        if count % 4 == 0 || frame_.energy.count != p.count {
            frame_.seconds = c.seconds
            frame_.energy = p.map { Curves.db(c.energy($0), smooth: look.smooth) }; frame_.hold = p.map { Curves.db(c.hold($0), smooth: look.smooth) }
            if boxes.stereo != nil { frame_.calm = c.stage(AnalyzerView.rows, average: true) }
        }
        if boxes.stereo != nil { frame_.stage = c.stage(AnalyzerView.rows, average: false) }
        frame_.levels = source.levels
        if boxes.scope != nil || boxes.polar != nil { frame_.trace = source.trace }
        if boxes.polar != nil { let s = c.seconds, t = Date(); if s < polarSeconds { polar.clear() }; polarSeconds = s; polar.take(frame_.trace, seconds: min(0.1, t.timeIntervalSince(polarAt))); polarAt = t }
        if boxes.loud != nil, count % 6 == 0 {
            // a new measurement starts with a new scale
            var s = frame_.levels.moments.isEmpty || kind != look.loudScale + "\(look.target)" ? LoudScale.start(look.target, look.loudScale) : span
            kind = look.loudScale + "\(look.target)"; if look.loudScale == "fit" { s.grow([frame_.levels.moments, frame_.levels.shorts]) }
            if s != span { span = s; text.needsDisplay = true }
        }
        guard !layers.isEmpty else { return }
        let slow = count % 4 == 0 || frame_.layers.count != layers.count, up = layers.map { Float($0.offset) }
        func row(_ x: [Float], _ k: Int, _ smooth: Double? = nil) -> [Float] { let d = Curves.db(x, smooth: smooth ?? layers[k].smooth); return up[k] == 0 ? d : d.map { $0 + up[k] } }
        frame_.layers = layers.indices.map { k in
            let c = layers[k].strand.curves, live = row(c.live(.all), k)
            return slow ? (live, row(c.energy(.all), k), row(c.hold(.all), k)) : (live, frame_.layers[k].energy, frame_.layers[k].hold)
        }
        // where they meet is what was measured, however smooth the curves are drawn
        if slow { frame_.overlap = Overlap.of(layers.indices.map { layers[$0].smooth > 0 ? row(layers[$0].strand.curves.energy(.all), $0, 0) : frame_.layers[$0].energy }) }
    }
    func render(_ pass: MTLRenderPassDescriptor, pixels: CGSize, show: MTLDrawable?, wait: Bool = false) {
        back.reset(); front.reset(); var curves: [AnalyzerRenderer.Curve] = []
        let faint = SIMD4<Float>(1, 1, 1, 0.055), strong = SIMD4<Float>(1, 1, 1, 0.13), s = scale
        for r in [boxes.plot, boxes.stereo, boxes.bars, boxes.table, boxes.corr, boxes.scope, boxes.polar, boxes.loud].compactMap({ $0 }) { back.rect(r, AnalyzerView.ground) }
        for (f, name) in AnalyzerScale.lines where !s.box.isEmpty { let x = s.x(f).rounded(); if x >= s.box.minX - 1 && x <= s.box.maxX + 1 { back.rect(CGRect(x: x, y: s.box.minY, width: 1, height: s.box.height), name == nil ? faint : strong) } }
        if !s.box.isEmpty { for v in stride(from: 0.0, through: -s.range, by: -10) { back.rect(CGRect(x: s.box.minX, y: s.y(v).rounded(), width: s.box.width, height: 1), v.truncatingRemainder(dividingBy: 20) == 0 ? strong : faint) } }
        if master { compare(&back) }
        // under tracks the master is only a thin line: they are what is compared
        if master && !layers.isEmpty, let l = frame_.live.first { curves.append(.init(kind: .line, db: l, width: 1.2, alpha: 0.4, tint: AnalyzerView.white)) }
        for i in frame_.live.indices where master && layers.isEmpty {
            let own: SIMD4<Float>? = parts.count == 1 ? (look.rainbow ? nil : AnalyzerView.orange) : i == 0 ? AnalyzerView.orange : AnalyzerView.blue
            curves.append(.init(kind: .fill, db: frame_.live[i], width: 0, alpha: parts.count == 1 ? 0.62 : 0.4, tint: own))
            curves.append(.init(kind: .line, db: frame_.live[i], width: 1, alpha: 0.75, tint: own))
        }
        for i in frame_.live.indices where master && layers.isEmpty && frame_.seconds > 0 {
            let own: SIMD4<Float>? = parts.count == 1 ? (look.rainbow ? nil : AnalyzerView.orange) : i == 0 ? AnalyzerView.orange : AnalyzerView.blue
            if look.hold { curves.append(.init(kind: .line, db: frame_.hold[i], width: parts.count == 1 ? 1.6 : 1.2, alpha: 1, tint: own)) }
            if look.energy { curves.append(.init(kind: .dash, db: frame_.energy[i], width: 2, alpha: 1, tint: own)) }
        }
        for (k, f) in frame_.layers.enumerated() where k < layers.count {
            let c = layers[k].tint
            curves.append(.init(kind: .fill, db: f.live, width: 0, alpha: 0.42, tint: c)); curves.append(.init(kind: .line, db: f.live, width: 1.2, alpha: 0.9, tint: c))
            if look.energy { curves.append(.init(kind: .dash, db: f.energy, width: 1.8, alpha: 1, tint: c)) }
            if look.hold && layers.count == 1 { curves.append(.init(kind: .line, db: f.hold, width: 1.4, alpha: 0.8, tint: c)) }
        }
        clash(&front)
        if look.peaks { for m in marks { let x = s.x(m.hz), y = s.y(m.db + tilt(m.hz)); if s.box.contains(CGPoint(x: x, y: y)) { dot(&front, x, y, m.tint) } } }
        if let f = pointed, !s.box.isEmpty, s.x(f) >= s.box.minX, s.x(f) <= s.box.maxX { front.rect(CGRect(x: s.x(f).rounded(), y: s.box.minY, width: 1, height: s.box.height), SIMD4(1, 1, 1, 0.45)) }
        if let i = grab?.gap ?? hover, boxes.gaps.indices.contains(i) { let g = boxes.gaps[i].at, up = g.height > g.width; front.rect(up ? g.insetBy(dx: 2, dy: 0) : g.insetBy(dx: 0, dy: 2), AnalyzerView.orange * SIMD4(1, 1, 1, grab == nil ? 0.55 : 1)) }
        stage(&front); bars(&front); let trace = round(&back); circle(&front, &back); let spreads = loudness(&front, &back)
        if stale { stale = false; plate = nil; painter.letters.write(pixels.width / max(1, bounds.width)) { numbers(); readout() } }
        if let p = plate { front.rect(p, SIMD4(0.1, 0.1, 0.1, 0.88)) }
        painter.draw(pass, size: bounds.size, pixels: pixels, scale: s, slope: look.slope, behind: back, curves: curves, front: front, spreads: spreads, trace: trace, show: show, wait: wait)
    }
    /// A red line along the bottom, brighter the closer two tracks are to each other there.
    private func clash(_ out: inout AnalyzerRenderer.Shapes) {
        let o = frame_.overlap, b = scale.box; guard layers.count > 1, o.contains(where: { $0 > 0 }) else { return }
        let rows = stride(from: 0, to: o.count, by: 6).compactMap { i -> (CGFloat, Float)? in let x = scale.x(FilterBank.hz(Double(i))); return x >= b.minX && x <= b.maxX ? (x, o[i..<min(o.count, i + 6)].max() ?? 0) : nil }
        out.strip(rows.map { x, v in let c = SIMD4<Float>(1, 0.30, 0.30, v); return (SIMD2(Float(x), Float(b.maxY - 6)), SIMD2(Float(x), Float(b.maxY)), c, c) })
        out.strip(rows.map { x, v in (SIMD2(Float(x), Float(b.minY)), SIMD2(Float(x), Float(b.maxY - 6)), SIMD4(1, 0.30, 0.30, 0), SIMD4(1, 0.30, 0.30, v * 0.20)) })
    }
    private func tilt(_ hz: Double) -> Double { look.slope * log2(hz / 1000) }
    private func dot(_ s: inout AnalyzerRenderer.Shapes, _ x: CGFloat, _ y: CGFloat, _ tint: SIMD4<Float>) {
        let c = SIMD2(Float(x), Float(y))
        s.strip((0...12).map { i in let a = Float(i) / 12 * 2 * .pi; return (c, c + SIMD2(cos(a), sin(a)) * 3, tint, tint) })
    }
    /// The reference as a soft band, moved to the level of this music: only the balance counts.
    private func compare(_ out: inout AnalyzerRenderer.Shapes) {
        guard let r = reference, frame_.seconds > 1, let e = frame_.energy.first else { lift = nil; return }
        let d = source.detailNow, n = 480, step = FilterBank.count / n
        func at(_ i: Int) -> Double {
            let b = Double(i * step), hz = FilterBank.hz(b)
            if r.own { return Double(r.db[min(r.db.count - 1, i * step)]) }
            let p = min(Double(r.db.count - 1), max(0, b / 32 - 0.5)), k = min(r.db.count - 2, Int(p))
            // a filter in the bass is wider than its part of the octave and takes in more of a mix
            return Double(r.db[k]) + Double(r.db[k + 1] - r.db[k]) * (p - Double(k)) + 10 * log10(d.width(hz) / hz)
        }
        let v = (0..<n).map(at), use = (Int(FilterBank.band(60)) / step..<Int(FilterBank.band(10000)) / step)
        let up = use.reduce(0) { $0 + Double(e[$1 * step]) - v[$1] } / Double(use.count)
        lift = (lift ?? up) + (up - (lift ?? up)) * 0.1
        let c = SIMD4<Float>(0.86, 0.88, 0.92, 0.30), o = SIMD4<Float>(0.86, 0.88, 0.92, 0), b = scale.box
        let rows = (0..<n).compactMap { i -> (CGFloat, Double)? in let hz = FilterBank.hz(Double(i * step)), x = scale.x(hz); return x >= b.minX - 4 && x <= b.maxX + 4 ? (min(max(x, b.minX), b.maxX), v[i] + lift! + tilt(hz)) : nil }
        let line = { (d: Double) in rows.map { SIMD2(Float($0.0), Float(self.scale.y($0.1 + d))) } }, hi = line(4), m1 = line(1.5), m2 = line(-1.5), lo = line(-4)
        out.strip(rows.indices.map { (hi[$0], m1[$0], o, c) }); out.strip(rows.indices.map { (m1[$0], m2[$0], c, c) }); out.strip(rows.indices.map { (m2[$0], lo[$0], c, o) })
    }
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
        func shape(_ raw: [(at: Float, wide: Float, power: Float)], _ alpha: Float, _ least: Float, edge: Bool) {
            // the nearest neighbours share their shape and brightness, weighted by how loud they are
            let n = raw.count
            let s = raw.withUnsafeBufferPointer { raw in raw.indices.map { i -> (at: Float, wide: Float, power: Float) in
                var a: Float = 0, w: Float = 0, p: Float = 1e-20
                for k in max(0, i - 7)...min(n - 1, i + 7) { let v = raw[k], g = v.power * AnalyzerView.near[abs(k - i)]; a += v.at * g; w += v.wide * g; p += g }
                return (a / p, w / p, p)
            } }
            guard let top_ = s.map(\.power).max(), top_ > 1e-9 else { return }
            let rows = s.indices.map { i -> (SIMD2<Float>, SIMD2<Float>, SIMD4<Float>, SIMD4<Float>) in
                let v = s[i], band = (Double(i) + 0.5) * 1920 / Double(s.count), y = Float(top + h * (1 - band / 1920)), seen = min(1, max(0, 1 + log10(v.power / top_ + 1e-9) / 5))
                let x = Float(mid) + v.at * Float(half) * 0.95, w = max(least, v.wide * Float(half) * 0.9)
                // red means one thing here, so the colours of the curves are not used
                let bad = AnalyzerView.warns(i, v.wide), c = SIMD3<Float>(0.72, 0.80, 0.90) * (1 - bad) + SIMD3(1, 0.24, 0.22) * bad, a = SIMD4(c, alpha * seen)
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
    private var column: (CGRect, (Double) -> CGFloat)? {
        guard let r = boxes.bars else { return nil }
        let full = boxes.loud != nil && r.height > 150, b = CGRect(x: r.minX + 26, y: r.minY + (full ? 36 : 8), width: r.width - 34, height: r.height - (full ? 70 : 26))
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
        marks = []
        guard look.peaks else { return }
        if layers.isEmpty { if master, frame_.seconds > 1, let e = frame_.energy.first { marks = peaks(e, 6, AnalyzerView.white) } }
        else { for (k, f) in frame_.layers.enumerated() where k < layers.count && layers[k].strand.curves.seconds > 1 { marks += peaks(f.energy, layers.count > 3 ? 1 : 2, layers[k].tint) } }
    }
    private func peaks(_ e: [Float], _ most: Int, _ tint: SIMD4<Float>) -> [(hz: Double, db: Double, tint: SIMD4<Float>)] {
        let fine = AnalyzerView.even(e, 6), wide = AnalyzerView.even(e, 110)
        var found = (3..<e.count - 3).filter { fine[$0] > fine[$0 - 1] && fine[$0] >= fine[$0 + 1] && fine[$0] - wide[$0] > 3 && fine[$0] > -Float(look.range) }.sorted { fine[$0] - wide[$0] > fine[$1] - wide[$1] }
        var keep: [Int] = []
        while let f = found.first, keep.count < most { keep.append(f); found.removeAll { abs($0 - f) < 64 } }
        return keep.map { (FilterBank.hz(Double($0)), Double(e[$0]), tint) }
    }
    static func even(_ x: [Float], _ half: Int) -> [Float] {
        var sum = [Double](repeating: 0, count: x.count + 1)
        for i in x.indices { sum[i + 1] = sum[i] + Double(x[i]) }
        return x.indices.map { let a = max(0, $0 - half), b = min(x.count, $0 + half + 1); return Float((sum[b] - sum[a]) / Double(b - a)) }
    }
    /// The average as it is now, to compare with later.
    var snapshot: AnalyzerReference? { frame_.seconds > 0 ? frame_.energy.first.map { AnalyzerReference(name: "Snapshot", db: Curves.db($0.map { pow(10, $0 / 10) }, smooth: 1 / 6), own: true) } : nil }

    /// The frequency the mouse points at, in the curves or in the stereo picture.
    private var pointed: Double? {
        guard let c = cursor else { return nil }
        if scale.box.contains(c) { return scale.hz(c.x) }
        return floor.flatMap { $0.0.contains(c) ? $0.2(c.y) : nil }
    }

    // MARK: letters

    private static let small = NSFont.systemFont(ofSize: 10), mono = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
    private static func write(_ s: String, _ p: CGPoint, _ f: NSFont = small, _ c: NSColor = NSColor(white: 0.62, alpha: 1), align: CGFloat = 0) {
        let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c]), z = a.size()
        a.draw(at: CGPoint(x: p.x - z.width * align, y: p.y))
    }
    static func number(_ v: Double, _ digits: Int = 1) -> String { let s = String(format: "%.\(digits)f", abs(v)); return (v < 0 && Double(s) != 0 ? "−" : "") + s }
    private func letters() {
        let s = scale, W = AnalyzerView.self
        var last = -100.0
        for (f, name) in AnalyzerScale.lines where !s.box.isEmpty {
            let x = Double(s.x(f)), wide = s.hi - s.lo < 900                     // closer up every line has its name
            guard let n = name ?? (wide ? (f < 1000 ? "\(Int(f))" : "\(Int(f / 1000))k") : nil), x >= s.box.minX - 1, x <= s.box.maxX + 1, x - last > 24 else { continue }
            W.write(n, CGPoint(x: x, y: s.box.maxY + 4), align: 0.5); last = x
        }
        if !s.box.isEmpty { for v in stride(from: 0.0, through: -s.range, by: -20) { W.write(W.number(v, 0), CGPoint(x: s.box.minX - 6, y: min(s.box.maxY - 11, s.y(v) - 6)), align: 1) } }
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
                ink("True peak", CGPoint(x: b.midX, y: r.minY + 4), .systemFont(ofSize: 9), align: 0.5); ink("RMS", CGPoint(x: b.midX, y: r.maxY - 14), .systemFont(ofSize: 9), align: 0.5)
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
                                                 ("True peak", top, l.truePeak > 1 ? hot : big)]
        for (i, r) in rows.enumerated() {
            let y = t.minY + 7 + CGFloat(i) * 18.5
            let room = t.width >= 146; ink(r.0, CGPoint(x: t.minX + 9, y: y)); if room { ink(["LUFS", "LUFS", "LUFS", "LU", "dBTP"][i], CGPoint(x: t.maxX - 8, y: y + 1), .systemFont(ofSize: 9), SIMD4(0.45, 0.45, 0.45, 1), align: 1) }
            ink(r.1, CGPoint(x: t.maxX - (room ? 36 : 8), y: y - 1), W.mono, r.2, align: 1)
        }
    }
    private func readout() {
        let s = scale, W = AnalyzerView.self
        if look.meters, !s.box.isEmpty, boxes.table == nil, boxes.loud == nil, let i = frame_.levels.integrated {      // too narrow for the table: the two numbers that matter
            let p = Double(frame_.levels.truePeak)
            ink("\(W.number(i)) LUFS   \(p > 0.0003 ? W.number(20 * log10(p)) : "–") dBTP", CGPoint(x: s.box.maxX - 6, y: s.box.minY + 6), W.mono, W.orange, align: 1)
        }
        if look.peaks {
            var taken: [CGRect] = []
            for m in marks { let x = s.x(m.hz), y = s.y(m.db + tilt(m.hz)), n = m.hz < 1000 ? "\(Int(m.hz.rounded()))" : String(format: "%.1fk", m.hz / 1000), r = CGRect(x: x - 16, y: y - 18, width: 32, height: 13)
                if s.box.contains(CGPoint(x: x, y: y)) && r.minY > s.box.minY && !taken.contains(where: { $0.intersects(r) }) { taken.append(r); ink(n, CGPoint(x: x, y: r.minY), .systemFont(ofSize: 9.5, weight: .semibold), SIMD4(0.95, 0.95, 0.95, 1), align: 0.5) } }
        }
        guard let c = cursor, let hz = pointed, let live = frame_.live.first else { return }
        guard s.box.contains(c) else {
            // the stereo picture: the frequency, and where it stands
            guard let (b, _, _) = floor, !frame_.stage.isEmpty else { return }
            let v = frame_.stage[min(frame_.stage.count - 1, max(0, Int(FilterBank.band(hz) / 1920 * Double(frame_.stage.count))))], side = Int((v.at * 100).rounded())
            let f = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium), quiet = v.power < 1e-9
            let l = [hz < 1000 ? "\(Int(hz.rounded())) Hz" : String(format: "%.1f kHz", hz / 1000), quiet ? "–" : side == 0 ? "centre" : side < 0 ? "\(-side) L" : "\(side) R"] + (quiet ? [] : ["width \(Int((min(1, v.wide) * 100).rounded()))"])
            let w = l.map { painter.letters.width($0, f) }.max() ?? 0, h = CGFloat(l.count) * 12, x = min(max(b.minX, c.x + 8), b.maxX - w - 6), y = c.y < b.midY ? c.y + 8 : c.y - h - 10
            plate = CGRect(x: x, y: y, width: w + 8, height: h + 4)
            for (i, s) in l.enumerated() { ink(s, CGPoint(x: x + 4, y: y + 2 + CGFloat(i) * 12), f, SIMD4(0.95, 0.95, 0.95, 1)) }
            return
        }
        let i = min(FilterBank.count - 1, max(0, Int(FilterBank.band(hz).rounded()))), v = { (l: [Float]?) in l.map { $0[i] > -119 ? W.number(Double($0[i])) : "–" } ?? "–" }
        let pale = SIMD4<Float>(0.75, 0.75, 0.75, 1); var all: [(String, SIMD4<Float>)] = [(hz < 1000 ? String(format: "%.1f Hz", hz) : String(format: "%.2f kHz", hz / 1000), SIMD4(0.96, 0.96, 0.96, 1)), (AnalyzerScale.note(hz), W.orange), ("Now " + v(live), pale)]
        if !layers.isEmpty { all.removeLast(); for (k, f) in frame_.layers.enumerated() where k < layers.count { all.append((layers[k].name.prefix(14) + " " + v(look.energy ? f.energy : f.live), layers[k].tint)) } }
        else { if look.energy { all.append(("Energy " + v(frame_.energy.first), pale)) }
        if look.hold { all.append(("Hold " + v(frame_.hold.first), pale)) } }
        let f = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), wide = all.map { painter.letters.width($0.0, f) + 10 }, z = wide.reduce(-10, +)
        var x = min(max(s.box.minX + 6, c.x + 10), s.box.maxX - z - 14)
        plate = CGRect(x: x - 7, y: s.box.minY + 5, width: z + 14, height: 20)
        for (a, w) in zip(all, wide) { ink(a.0, CGPoint(x: x, y: s.box.minY + 8), f, a.1); x += w }
    }

    // MARK: the mouse

    private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func mouseMoved(with e: NSEvent) {
        let p = at(e), g = boxes.gaps.firstIndex { $0.at.insetBy(dx: $0.at.height > $0.at.width ? -3 : 0, dy: $0.at.height > $0.at.width ? 0 : -3).contains(p) }
        if g != hover { hover = g; stir() }
        if let g { (boxes.gaps[g].at.height > boxes.gaps[g].at.width ? NSCursor.resizeLeftRight : .resizeUpDown).set() } else { NSCursor.arrow.set() }
        cursor = g == nil && (scale.box.contains(p) || floor?.0.contains(p) == true) ? p : nil; stale = true; stir()
    }
    override func mouseExited(with e: NSEvent) { cursor = nil; hover = nil; NSCursor.arrow.set(); stale = true; stir() }
    override func mouseDown(with e: NSEvent) {
        mouseMoved(with: e)
        if let g = hover {
            if e.clickCount == 2 { resized?(AnalyzerView.standard(boxes.gaps[g].left, boxes.gaps[g].right, look)); return }
            // what is seen now is what is moved, also where a small window has made something narrower
            var l = look; for one in AnalyzerPanes(bounds.width, bounds.height, look).list { l[keyPath: AnalyzerPanes.key(one.pane)] = Double(one.wide) }
            grab = (g, boxes.gaps[g].left == nil && boxes.gaps[g].right == nil ? at(e).y : at(e).x, l); stir()
        } else if e.clickCount == 2, scale.box.contains(at(e)) { whole() }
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
        guard scale.box.contains(at(e)) else { return }; scale.move(-e.deltaX); cursor = nil; text.needsDisplay = true; stale = true; stir()
    }
    override func mouseUp(with e: NSEvent) { guard grab != nil else { return }; grab = nil; resized?(look); mouseMoved(with: e) }
    override func scrollWheel(with e: NSEvent) {
        let p = at(e); guard scale.box.contains(p) else { return }
        let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 8
        if abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) { scale.move(-e.scrollingDeltaX * k) } else { scale.zoom(exp(Double(e.scrollingDeltaY * k) * 0.012), at: p.x) }
        text.needsDisplay = true; stale = true; stir()
    }
    override func magnify(with e: NSEvent) { let p = at(e); scale.zoom(1 + Double(e.magnification), at: p.x); text.needsDisplay = true; stale = true; stir() }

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
