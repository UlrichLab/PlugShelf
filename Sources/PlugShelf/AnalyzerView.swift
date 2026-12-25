import AppKit
import Metal
import MetalKit

/// How the analyzer looks; remembered between starts.
struct AnalyzerLook: Codable, Equatable {
    enum Sides: String, Codable { case both, ms, lr }
    var sides = Sides.both, energy = true, hold = true, peaks = true, rainbow = true
    var stereo = true, meters = true, scope = true, onTop = true, autoClear = true
    var detail = "high", slope = 0.0, fall = 0.15, smooth = 0.0, range = 80.0, reference = "", source = "live"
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
    private struct Uniform { var size = SIMD2<Float>.zero, view = SIMD2<Float>.zero, box = SIMD4<Float>.zero, tint = SIMD4<Float>.zero, range: Float = 0, slope: Float = 0, width: Float = 0, alpha: Float = 0, dash: Float = 0, rainbow: Float = 0, count: UInt32 = 0, foot: Float = 0 }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float2 size, view; float4 box, tint; float range, slope, width, alpha, dash, rainbow; uint count; float foot; };
    struct V { float2 at; float4 color; };
    struct P { float4 pos [[position]]; float4 color; float along; };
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
    vertex P line(uint id [[vertex_id]], device const float *db [[buffer(0)]], constant U &u [[buffer(1)]]) {
        const int i = id / 2; const float2 a = place(db, i - 1, u), b = place(db, i, u), c = place(db, i + 1, u);
        float2 d = c - a; d /= max(length(d), 1e-4);
        const float2 p = b + float2(-d.y, d.x) * u.width * ((id & 1) ? .5 : -.5);
        return P { clip(p, u), float4(mix(u.tint.rgb, hue(i), u.rainbow), b.y > u.box.y + u.box.w - .5 ? 0 : u.alpha), b.x };
    }
    fragment float4 paint(P p [[stage_in]], constant U &u [[buffer(1)]]) {
        float a = p.color.a;
        if (u.dash > 0) { const float t = abs(fract(p.along / u.dash) - .5) * u.dash; a *= saturate(u.dash * .3 - t + .5); }
        return float4(p.color.rgb * a, a);
    }
    vertex P flat_v(uint id [[vertex_id]], device const V *v [[buffer(0)]], constant U &u [[buffer(1)]]) { return P { clip(v[id].at, u), v[id].color, 0 }; }
    fragment float4 flat_f(P p [[stage_in]]) { return float4(p.color.rgb * p.color.a, p.color.a); }
    """

    /// Coloured shapes, in points.
    struct Shapes {
        var solid: [Vertex] = [], lines: [Vertex] = []
        mutating func rect(_ r: CGRect, _ c: SIMD4<Float>, _ low: SIMD4<Float>? = nil) {
            let a = SIMD2(Float(r.minX), Float(r.minY)), b = SIMD2(Float(r.maxX), Float(r.maxY)), d = low ?? c
            let p = [Vertex(at: a, color: c), Vertex(at: SIMD2(b.x, a.y), color: c), Vertex(at: SIMD2(a.x, b.y), color: d), Vertex(at: b, color: d)]
            solid += [p[0], p[1], p[2], p[1], p[3], p[2]]
        }
        mutating func strip(_ l: [(SIMD2<Float>, SIMD2<Float>, SIMD4<Float>, SIMD4<Float>)]) {
            for (p, q) in zip(l, l.dropFirst()) {
                let v = [Vertex(at: p.0, color: p.2), Vertex(at: p.1, color: p.3), Vertex(at: q.0, color: q.2), Vertex(at: q.1, color: q.3)]
                solid += [v[0], v[1], v[2], v[1], v[3], v[2]]
            }
        }
        mutating func line(_ a: CGPoint, _ b: CGPoint, _ c: SIMD4<Float>) { lines += [Vertex(at: SIMD2(Float(a.x), Float(a.y)), color: c), Vertex(at: SIMD2(Float(b.x), Float(b.y)), color: c)] }
    }
    static func hue(_ band: Double) -> SIMD3<Float> {
        let c: [SIMD3<Float>] = [[1, 0.30, 0.30], [1, 0.42, 0.30], [1, 0.64, 0.26], [1, 0.85, 0.32], [0.33, 0.90, 0.54], [0.30, 0.82, 1], [0.50, 0.60, 1], [0.76, 0.52, 1]], s = [0.0, 260, 560, 860, 1200, 1500, 1690, 1900]
        guard let i = s.indices.dropFirst().first(where: { band < s[$0] }) else { return c[7] }
        let t = Float(max(0, (band - s[i - 1]) / (s[i] - s[i - 1])))
        return c[i - 1] + (c[i] - c[i - 1]) * t
    }

    let device: MTLDevice
    private let queue: MTLCommandQueue, fill: MTLRenderPipelineState, line: MTLRenderPipelineState, flat: MTLRenderPipelineState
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
        guard let a = pipe("fill", "paint"), let b = pipe("line", "paint"), let c = pipe("flat_v", "flat_f") else { return nil }
        self.device = device; queue = q; fill = a; line = b; flat = c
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
    func draw(_ pass: MTLRenderPassDescriptor, size: CGSize, pixels: CGSize, scale s: AnalyzerScale, slope: Double, behind: Shapes, curves: [Curve], front: Shapes, show: MTLDrawable?, wait: Bool = false) {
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
                u.alpha = c.alpha; u.foot = c.alpha * 0.18; u.width = c.width; u.dash = c.kind == .dash ? 5 : 0; u.rainbow = c.tint == nil ? 1 : 0; u.tint = c.tint ?? .zero
                e.setRenderPipelineState(c.kind == .fill ? fill : line); e.setVertexBuffer(b, offset: 0, index: 0)
                e.setVertexBytes(&u, length: MemoryLayout<Uniform>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<Uniform>.stride, index: 1)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 2 * from, vertexCount: 2 * n)
            }
            e.setScissorRect(all)
        }
        flats(front, "f")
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
    }
    private struct Boxes { var plot = CGRect.zero, stereo: CGRect?, bars: CGRect?, table: CGRect?, corr: CGRect?, scope: CGRect? }
    let source: Analyzer, painter: AnalyzerRenderer
    var look = AnalyzerLook() { didSet { source.curves.fall = look.fall; scale.range = look.range; arrange() } }
    var reference: AnalyzerReference? { didSet { stir() } }
    var note = "" { didSet { if note != oldValue { text.needsDisplay = true } } }
    var frozen = false { didSet { stir() } }
    private(set) var scale = AnalyzerScale()
    private var boxes = Boxes(), frame_ = Frame(), count = 0, until = Date(), cursor: CGPoint?, marks: [(hz: Double, db: Double)] = [], lift: Double?
    private let text = Overlay(), figures = Overlay(), tip = Overlay()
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
        for v in [text, figures, tip] { v.wantsLayer = true; addSubview(v) }
        text.paint = { [unowned self] _ in letters() }; figures.paint = { [unowned self] _ in numbers() }; tip.paint = { [unowned self] _ in readout() }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        arrange()
    }
    required init(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { isPaused = true } else { stir() } }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); arrange() }

    private func arrange() {
        let w = bounds.width, h = bounds.height, pad: CGFloat = 6
        var right = w - pad, b = Boxes()
        let show = (stereo: look.stereo && w >= 620, meters: look.meters && w >= 480, scope: look.scope && w >= 480)
        if show.meters || show.scope {
            let x = right - 148; var y = pad, foot = h - pad
            if show.scope && (!show.meters || h > 400) { let side = min(148, h - 2 * pad); b.scope = CGRect(x: x, y: foot - side, width: 148, height: side); foot -= side + pad }
            if show.meters {
                b.table = CGRect(x: x, y: y, width: 148, height: 104); y += 104 + pad
                b.corr = CGRect(x: x, y: foot - 30, width: 148, height: 30); foot -= 30 + pad
                b.bars = foot - y > 60 ? CGRect(x: x, y: y, width: 148, height: foot - y) : nil
            }
            right = x - pad
        }
        if show.stereo { b.stereo = CGRect(x: right - 118, y: pad, width: 118, height: h - 2 * pad); right -= 118 + pad }
        b.plot = CGRect(x: pad, y: pad, width: max(10, right - pad), height: max(10, h - 2 * pad))
        boxes = b
        scale.box = CGRect(x: b.plot.minX + 30, y: b.plot.minY + 8, width: b.plot.width - 40, height: b.plot.height - 28)
        for v in [text, tip] { v.frame = bounds }
        figures.frame = CGRect(x: right, y: 0, width: max(0, w - right), height: h)
        text.needsDisplay = true; figures.needsDisplay = true; tip.needsDisplay = true
        stir()
    }
    /// Something changed: draw for a moment, even when nothing plays.
    func stir() { until = Date().addingTimeInterval(0.4); if window?.occlusionState.contains(.visible) ?? false { isPaused = false } }
    func whole() { scale.lo = 0; scale.hi = AnalyzerScale.whole; text.needsDisplay = true; stir() }

    // MARK: each picture

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { stir() }
    func draw(in view: MTKView) {
        if source.state != .playing && Date() > until { isPaused = true }
        guard let d = currentDrawable, let p = currentRenderPassDescriptor else { return }
        gather(); render(p, pixels: drawableSize, show: d)
        if count % 6 == 0 { figures.needsDisplay = true; if cursor != nil { tip.needsDisplay = true } }
        if count % 20 == 0 { mark(); tip.needsDisplay = true }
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
            if boxes.stereo != nil { frame_.calm = c.stage(60, average: true) }
        }
        if boxes.stereo != nil { frame_.stage = c.stage(60, average: false) }
        frame_.levels = source.levels
        if boxes.scope != nil { frame_.trace = source.trace }
    }
    func render(_ pass: MTLRenderPassDescriptor, pixels: CGSize, show: MTLDrawable?, wait: Bool = false) {
        var back = AnalyzerRenderer.Shapes(), front = AnalyzerRenderer.Shapes(), curves: [AnalyzerRenderer.Curve] = []
        let faint = SIMD4<Float>(1, 1, 1, 0.055), strong = SIMD4<Float>(1, 1, 1, 0.13), s = scale
        for r in [boxes.plot, boxes.stereo, boxes.bars, boxes.table, boxes.corr, boxes.scope].compactMap({ $0 }) { back.rect(r, AnalyzerView.ground) }
        for (f, name) in AnalyzerScale.lines { let x = s.x(f).rounded(); if x >= s.box.minX - 1 && x <= s.box.maxX + 1 { back.rect(CGRect(x: x, y: s.box.minY, width: 1, height: s.box.height), name == nil ? faint : strong) } }
        for v in stride(from: 0.0, through: -s.range, by: -10) { back.rect(CGRect(x: s.box.minX, y: s.y(v).rounded(), width: s.box.width, height: 1), v.truncatingRemainder(dividingBy: 20) == 0 ? strong : faint) }
        compare(&back)
        for i in frame_.live.indices {
            let own: SIMD4<Float>? = parts.count == 1 ? (look.rainbow ? nil : AnalyzerView.orange) : i == 0 ? AnalyzerView.orange : AnalyzerView.blue
            curves.append(.init(kind: .fill, db: frame_.live[i], width: 0, alpha: parts.count == 1 ? 0.62 : 0.4, tint: own))
            curves.append(.init(kind: .line, db: frame_.live[i], width: 1, alpha: 0.75, tint: own))
        }
        for i in frame_.live.indices where frame_.seconds > 0 {
            let own: SIMD4<Float>? = parts.count == 1 ? (look.rainbow ? nil : AnalyzerView.orange) : i == 0 ? AnalyzerView.orange : AnalyzerView.blue
            if look.hold { curves.append(.init(kind: .line, db: frame_.hold[i], width: parts.count == 1 ? 1.6 : 1.2, alpha: 1, tint: own)) }
            if look.energy { curves.append(.init(kind: .dash, db: frame_.energy[i], width: 2, alpha: 1, tint: own)) }
        }
        if look.peaks { for m in marks { let x = s.x(m.hz), y = s.y(m.db + tilt(m.hz)); if s.box.contains(CGPoint(x: x, y: y)) { dot(&front, x, y) } } }
        if let c = cursor, s.box.contains(c) { front.rect(CGRect(x: c.x.rounded(), y: s.box.minY, width: 1, height: s.box.height), SIMD4(1, 1, 1, 0.45)) }
        stage(&front); bars(&front); round(&front)
        painter.draw(pass, size: bounds.size, pixels: pixels, scale: s, slope: look.slope, behind: back, curves: curves, front: front, show: show, wait: wait)
    }
    private func tilt(_ hz: Double) -> Double { look.slope * log2(hz / 1000) }
    private func dot(_ s: inout AnalyzerRenderer.Shapes, _ x: CGFloat, _ y: CGFloat) {
        let c = SIMD2(Float(x), Float(y))
        s.strip((0...12).map { i in let a = Float(i) / 12 * 2 * .pi; return (c, c + SIMD2(cos(a), sin(a)) * 3, AnalyzerView.white, AnalyzerView.white) })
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
    private func stage(_ out: inout AnalyzerRenderer.Shapes) {
        guard let r = boxes.stereo else { return }
        let in_ = r.insetBy(dx: 8, dy: 8), top = in_.minY + 16, h = in_.height - 32, mid = r.midX, half = in_.width / 2
        out.rect(CGRect(x: mid.rounded(), y: top, width: 1, height: h), SIMD4(1, 1, 1, 0.22))
        for f in [100.0, 1000, 10000] { out.rect(CGRect(x: in_.minX, y: (top + h * (1 - FilterBank.band(f) / 1920)).rounded(), width: in_.width, height: 1), SIMD4(1, 1, 1, 0.07)) }
        func shape(_ raw: [(at: Float, wide: Float, power: Float)], _ alpha: Float, _ least: Float) {
            // neighbours share their shape, weighted by how loud they are
            let s = raw.indices.map { i -> (at: Float, wide: Float, power: Float) in
                var a: Float = 0, w: Float = 0, p: Float = 1e-20
                for k in max(0, i - 3)...min(raw.count - 1, i + 3) { let g = raw[k].power * exp(-Float((k - i) * (k - i)) / 4); a += raw[k].at * g; w += raw[k].wide * g; p += g }
                return (a / p, w / p, raw[i].power)
            }
            guard let top_ = s.map(\.power).max(), top_ > 1e-9 else { return }
            out.strip(s.indices.map { i in
                let v = s[i], y = Float(top + h * (1 - (CGFloat(i) + 0.5) / CGFloat(s.count))), seen = min(1, max(0, 1 + log10(v.power / top_ + 1e-9) / 5))
                let x = Float(mid) + v.at * Float(half) * 0.95, w = max(least, v.wide * Float(half) * 0.9)
                let low = Double(i) * 32 < FilterBank.band(120) && v.wide > 0.3
                let c = low ? SIMD3<Float>(1, 0.25, 0.25) : look.rainbow ? AnalyzerRenderer.hue(Double(i) * 32) : SIMD3(1, 0.682, 0.329), a = SIMD4(c, alpha * seen)
                return (SIMD2(max(Float(in_.minX), x - w), y), SIMD2(min(Float(in_.maxX), x + w), y), a, a)
            })
        }
        if frame_.seconds > 0 { shape(frame_.calm, 0.28, 2) }
        shape(frame_.stage, 0.9, 1.2)
    }
    private static func level(_ v: Double) -> Double { v > 0 ? max(-60, 20 * log10(v)) : -60 }
    private var column: (CGRect, (Double) -> CGFloat)? {
        guard let r = boxes.bars else { return nil }
        let b = CGRect(x: r.minX + 26, y: r.minY + 8, width: r.width - 34, height: r.height - 26)
        return (b, { v in b.minY + b.height * min(1, max(0, -v / 60)) })
    }
    private func bars(_ out: inout AnalyzerRenderer.Shapes) {
        let l = frame_.levels, green = SIMD4<Float>(0.27, 0.88, 0.54, 1), dark = SIMD4<Float>(0.09, 0.50, 0.29, 1), red = SIMD4<Float>(1, 0.42, 0.42, 1)
        if let (b, y) = column {
            for v in stride(from: 0.0, through: -60, by: -12) { out.rect(CGRect(x: b.minX, y: y(v).rounded(), width: b.width, height: 1), SIMD4(1, 1, 1, 0.09)) }
            let w = (b.width - 14) / 4
            for c in 0..<2 {
                let x = b.minX + CGFloat(c) * (w + 2), p = y(AnalyzerView.level(Double(l.peak[c]))), q = y(AnalyzerView.level(l.rms[c])), t = y(AnalyzerView.level(Double(l.held[c])))
                out.rect(CGRect(x: x, y: p, width: w, height: max(0, b.maxY - p)), dark); out.rect(CGRect(x: x, y: q, width: w, height: max(0, b.maxY - q)), green)
                if l.held[c] > 0.001 { out.rect(CGRect(x: x, y: t, width: w, height: 1.5), l.held[c] >= 0.999 ? red : green) }
            }
            for (c, v) in [l.momentary, l.short].enumerated() { let x = b.minX + 2 * w + 12 + CGFloat(c) * (w + 2); if v > -60 { out.rect(CGRect(x: x, y: y(v), width: w, height: b.maxY - y(v)), AnalyzerView.orange * SIMD4(1, 1, 1, c == 0 ? 0.6 : 1)) } }
        }
        if let r = boxes.corr {
            let b = CGRect(x: r.minX + 10, y: r.minY + 8, width: r.width - 20, height: 4), v = CGFloat(l.correlation), x = b.midX + b.width / 2 * v
            out.rect(b, SIMD4(1, 1, 1, 0.12)); out.rect(CGRect(x: b.midX, y: b.minY - 2, width: 1, height: 8), SIMD4(1, 1, 1, 0.4))
            if l.rms[0] + l.rms[1] > 1e-4 { out.rect(CGRect(x: min(x, b.midX), y: b.minY, width: abs(x - b.midX), height: 4), v < 0 ? red : green); out.rect(CGRect(x: x - 1, y: b.minY - 3, width: 2, height: 10), AnalyzerView.white) }
        }
    }
    /// The scope: up is the middle, sideways is what differs between left and right.
    private func round(_ out: inout AnalyzerRenderer.Shapes) {
        guard let r = boxes.scope else { return }
        let c = CGPoint(x: r.midX, y: r.midY), k = min(r.width, r.height) / 2 - 10, dim = SIMD4<Float>(1, 1, 1, 0.12)
        for (a, b) in [(CGPoint(x: -k, y: 0), CGPoint(x: k, y: 0)), (CGPoint(x: 0, y: -k), CGPoint(x: 0, y: k)), (CGPoint(x: -k * 0.7, y: -k * 0.7), CGPoint(x: k * 0.7, y: k * 0.7)), (CGPoint(x: k * 0.7, y: -k * 0.7), CGPoint(x: -k * 0.7, y: k * 0.7))] {
            out.line(CGPoint(x: c.x + a.x, y: c.y + a.y), CGPoint(x: c.x + b.x, y: c.y + b.y), dim)
        }
        let t = frame_.trace; guard t.count > 1 else { return }
        // quiet music fills the picture as well, up to 12 dB louder
        let top = t.reduce(Float(0)) { max($0, abs($1.x), abs($1.y)) }, g = CGFloat(min(4, 0.95 / max(0.05, top))) * k * 0.5
        let p = t.map { CGPoint(x: c.x + CGFloat($0.y - $0.x) * g, y: c.y - CGFloat($0.x + $0.y) * g) }
        for i in 1..<p.count { out.line(p[i - 1], p[i], SIMD4(1, 0.72, 0.40, 0.25 + 0.65 * Float(i) / Float(p.count))) }
    }
    /// The frequencies that stand out of the average, strongest first.
    private func mark() {
        guard look.peaks, frame_.seconds > 1, let e = frame_.energy.first else { marks = []; return }
        let fine = AnalyzerView.even(e, 6), wide = AnalyzerView.even(e, 110)
        var found = (3..<e.count - 3).filter { fine[$0] > fine[$0 - 1] && fine[$0] >= fine[$0 + 1] && fine[$0] - wide[$0] > 3 && fine[$0] > -Float(look.range) }.sorted { fine[$0] - wide[$0] > fine[$1] - wide[$1] }
        var keep: [Int] = []
        while let f = found.first, keep.count < 6 { keep.append(f); found.removeAll { abs($0 - f) < 64 } }
        marks = keep.map { (FilterBank.hz(Double($0)), Double(e[$0])) }
    }
    static func even(_ x: [Float], _ half: Int) -> [Float] {
        var sum = [Double](repeating: 0, count: x.count + 1)
        for i in x.indices { sum[i + 1] = sum[i] + Double(x[i]) }
        return x.indices.map { let a = max(0, $0 - half), b = min(x.count, $0 + half + 1); return Float((sum[b] - sum[a]) / Double(b - a)) }
    }
    /// The average as it is now, to compare with later.
    var snapshot: AnalyzerReference? { frame_.seconds > 0 ? frame_.energy.first.map { AnalyzerReference(name: "Snapshot", db: Curves.db($0.map { pow(10, $0 / 10) }, smooth: 1 / 6), own: true) } : nil }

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
        for (f, name) in AnalyzerScale.lines {
            let x = Double(s.x(f)), wide = s.hi - s.lo < 900                     // closer up every line has its name
            guard let n = name ?? (wide ? (f < 1000 ? "\(Int(f))" : "\(Int(f / 1000))k") : nil), x >= s.box.minX - 1, x <= s.box.maxX + 1, x - last > 24 else { continue }
            W.write(n, CGPoint(x: x, y: s.box.maxY + 4), align: 0.5); last = x
        }
        for v in stride(from: 0.0, through: -s.range, by: -20) { W.write(W.number(v, 0), CGPoint(x: s.box.minX - 6, y: min(s.box.maxY - 11, s.y(v) - 6)), align: 1) }
        if let r = boxes.stereo {
            W.write("L", CGPoint(x: r.minX + 9, y: r.minY + 6)); W.write("Stereo", CGPoint(x: r.midX, y: r.minY + 6), align: 0.5); W.write("R", CGPoint(x: r.maxX - 9, y: r.minY + 6), align: 1)
            for (f, n) in [(100.0, "100"), (1000, "1k"), (10000, "10k")] { let h = r.height - 48; W.write(n, CGPoint(x: r.minX + 8, y: r.minY + 24 + h * (1 - FilterBank.band(f) / 1920) - 13), .systemFont(ofSize: 9), NSColor(white: 0.45, alpha: 1)) }
        }
        if let (b, y) = column {
            for v in stride(from: 0.0, through: -48, by: -12) { W.write(W.number(v, 0), CGPoint(x: b.minX - 4, y: y(v) - 6), .systemFont(ofSize: 9), align: 1) }
            let w = (b.width - 14) / 4
            for (i, n) in ["L", "R", "M", "S"].enumerated() { W.write(i < 2 ? n : i == 2 ? "LUFS" : "", CGPoint(x: i < 2 ? b.minX + CGFloat(i) * (w + 2) + w / 2 : b.minX + 3 * w + 13, y: b.maxY + 3), .systemFont(ofSize: 9), align: 0.5) }
        }
        if let r = boxes.corr { W.write("−1", CGPoint(x: r.minX + 9, y: r.minY + 16), .systemFont(ofSize: 9)); W.write("Correlation", CGPoint(x: r.midX, y: r.minY + 16), .systemFont(ofSize: 9), align: 0.5); W.write("+1", CGPoint(x: r.maxX - 9, y: r.minY + 16), .systemFont(ofSize: 9), align: 1) }
        if !note.isEmpty {
            let p = NSMutableParagraphStyle(); p.alignment = .center
            let a = NSAttributedString(string: note, attributes: [.font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: NSColor(white: 0.72, alpha: 1), .paragraphStyle: p]), w = min(360, s.box.width - 20)
            a.draw(with: CGRect(x: s.box.midX - w / 2, y: s.box.minY + s.box.height * 0.22, width: w, height: 90), options: .usesLineFragmentOrigin)
        }
    }
    private func numbers() {
        guard let t = boxes.table else { return }
        let l = frame_.levels, W = AnalyzerView.self, dx = figures.frame.minX, big = NSColor(white: 0.93, alpha: 1), db = { (v: Double) in v > -70 ? W.number(v) : "–" }
        let rows: [(String, String, NSColor)] = [("Integrated", l.integrated.map(db) ?? "–", W.tone(W.orange)), ("Short", db(l.short), big), ("Momentary", db(l.momentary), big), ("Range", l.range.map { W.number($0) } ?? "–", big),
                                                 ("True peak", l.truePeak > 0.0003 ? W.number(20 * log10(Double(l.truePeak))) : "–", l.truePeak > 1 ? NSColor(red: 1, green: 0.42, blue: 0.42, alpha: 1) : big)]
        for (i, r) in rows.enumerated() {
            let y = t.minY + 7 + CGFloat(i) * 18.5
            W.write(r.0, CGPoint(x: t.minX - dx + 9, y: y)); W.write(["LUFS", "LUFS", "LUFS", "LU", "dBTP"][i], CGPoint(x: t.maxX - dx - 8, y: y + 1), .systemFont(ofSize: 9), NSColor(white: 0.45, alpha: 1), align: 1)
            W.write(r.1, CGPoint(x: t.maxX - dx - 36, y: y - 1), W.mono, r.2, align: 1)
        }
    }
    private static func tone(_ c: SIMD4<Float>) -> NSColor { NSColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: CGFloat(c.w)) }
    private func readout() {
        let s = scale, W = AnalyzerView.self
        if look.meters, boxes.table == nil, let i = frame_.levels.integrated {      // too narrow for the table: the two numbers that matter
            let p = Double(frame_.levels.truePeak)
            W.write("\(W.number(i)) LUFS   \(p > 0.0003 ? W.number(20 * log10(p)) : "–") dBTP", CGPoint(x: s.box.maxX - 6, y: s.box.minY + 6), W.mono, W.tone(W.orange), align: 1)
        }
        if look.peaks {
            var taken: [CGRect] = []
            for m in marks { let x = s.x(m.hz), y = s.y(m.db + tilt(m.hz)), n = m.hz < 1000 ? "\(Int(m.hz.rounded()))" : String(format: "%.1fk", m.hz / 1000), r = CGRect(x: x - 16, y: y - 18, width: 32, height: 13)
                if s.box.contains(CGPoint(x: x, y: y)) && r.minY > s.box.minY && !taken.contains(where: { $0.intersects(r) }) { taken.append(r); W.write(n, CGPoint(x: x, y: r.minY), .systemFont(ofSize: 9.5, weight: .semibold), NSColor(white: 0.95, alpha: 1), align: 0.5) } }
        }
        guard let c = cursor, s.box.contains(c), let live = frame_.live.first else { return }
        let hz = s.hz(c.x), i = min(FilterBank.count - 1, max(0, Int(FilterBank.band(hz).rounded()))), v = { (l: [Float]?) in l.map { $0[i] > -119 ? W.number(Double($0[i])) : "–" } ?? "–" }
        var all: [(String, NSColor)] = [(hz < 1000 ? String(format: "%.1f Hz", hz) : String(format: "%.2f kHz", hz / 1000), NSColor(white: 0.96, alpha: 1)), (AnalyzerScale.note(hz), W.tone(W.orange)), ("Now " + v(live), NSColor(white: 0.75, alpha: 1))]
        if look.energy { all.append(("Energy " + v(frame_.energy.first), NSColor(white: 0.75, alpha: 1))) }
        if look.hold { all.append(("Hold " + v(frame_.hold.first), NSColor(white: 0.75, alpha: 1))) }
        let line = NSMutableAttributedString()
        for (i, (t, k)) in all.enumerated() { line.append(NSAttributedString(string: (i > 0 ? "   " : "") + t, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: k])) }
        let z = line.size(), x = min(max(s.box.minX + 6, c.x + 10), s.box.maxX - z.width - 14)
        NSColor(white: 0.1, alpha: 0.88).setFill(); CGRect(x: x - 7, y: s.box.minY + 5, width: z.width + 14, height: z.height + 6).fill()
        line.draw(at: CGPoint(x: x, y: s.box.minY + 8))
    }

    // MARK: the mouse

    private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func mouseMoved(with e: NSEvent) { let p = at(e); cursor = scale.box.contains(p) ? p : nil; tip.needsDisplay = true; stir() }
    override func mouseExited(with e: NSEvent) { cursor = nil; tip.needsDisplay = true; stir() }
    override func mouseDown(with e: NSEvent) { if e.clickCount == 2, scale.box.contains(at(e)) { whole() } }
    override func mouseDragged(with e: NSEvent) { guard scale.box.contains(at(e)) else { return }; scale.move(-e.deltaX); cursor = nil; text.needsDisplay = true; tip.needsDisplay = true; stir() }
    override func scrollWheel(with e: NSEvent) {
        let p = at(e); guard scale.box.contains(p) else { return }
        let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 8
        if abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) { scale.move(-e.scrollingDeltaX * k) } else { scale.zoom(exp(Double(e.scrollingDeltaY * k) * 0.012), at: p.x) }
        text.needsDisplay = true; tip.needsDisplay = true; stir()
    }
    override func magnify(with e: NSEvent) { let p = at(e); scale.zoom(1 + Double(e.magnification), at: p.x); text.needsDisplay = true; tip.needsDisplay = true; stir() }

    /// The whole picture as an image, letters included, without a screen.
    func picture(_ k: CGFloat = 2) -> NSBitmapImageRep? {
        count = 0; gather(); mark()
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
        letters(); g.cgContext.saveGState(); g.cgContext.translateBy(x: figures.frame.minX, y: 0); numbers(); g.cgContext.restoreGState(); readout()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
}
