import Accelerate
import Foundation
import Metal
import simd

/// The spectrum without an FFT: 1920 filters side by side, 192 in every octave, each as narrow as its place needs. All of them run on the
/// graphics chip, sample by sample, so there is no window that has to fill up first: a high sound is there after about a millisecond.
/// Every filter turns its frequency down to zero and lets six gentle low-passes in a row keep only what is close to it.
final class FilterBank {
    static let perOctave = 192, count = 1920, low = 20.0, longest = 2048
    private static let poles = 6
    static func hz(_ band: Double) -> Double { low * pow(2, band / Double(perOctave)) }
    static func band(_ hz: Double) -> Double { log2(max(1, hz) / low) * Double(perOctave) }

    /// How narrow: a part of an octave, and in the bass never narrower than a few hertz, because a narrower filter needs longer to answer.
    enum Detail: String, CaseIterable {
        case fast, high, ultra
        var octave: Double { [.fast: 1 / 12.0, .high: 1 / 24.0, .ultra: 1 / 48.0][self]! }
        var least: Double { [.fast: 6, .high: 3, .ultra: 1.5][self]! }
        /// Width in hertz, 3 dB down.
        func width(_ hz: Double) -> Double { let w = hz * (pow(2, octave / 2) - pow(2, -octave / 2)); return (w * w + least * least).squareRoot() }
    }
    /// One stretch of sound in one filter; a sine at full scale is 1. Mean: left, right, both multiplied. Highest: together, left, right, middle, side.
    struct Out { var ll: Float = 0, rr: Float = 0, lr: Float = 0, all: Float = 0, l: Float = 0, r: Float = 0, m: Float = 0, s: Float = 0 }
    private struct Band { var turn: SIMD2<Float>, a: Float, gain: Float }
    private struct Slot { let x: MTLBuffer, phase: MTLBuffer, out: MTLBuffer }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Band { float2 turn; float a; float gain; };
    struct Out { float ll, rr, lr, all, l, r, m, s; };
    kernel void bank(device const float2 *x [[buffer(0)]], device const Band *bands [[buffer(1)]], device const float2 *phase [[buffer(2)]],
                     device float4 *state [[buffer(3)]], device Out *out [[buffer(4)]], constant uint &n [[buffer(5)]], uint b [[thread_position_in_grid]]) {
        const Band k = bands[b];
        const float2 t = k.turn; const float a = k.a;
        float2 p = phase[b];
        device float4 *s = state + b * 6;
        float4 s0 = s[0], s1 = s[1], s2 = s[2], s3 = s[3], s4 = s[4], s5 = s[5];
        float ll = 0, rr = 0, lr = 0, all = 0, tl = 0, tr = 0, tm = 0, ts = 0;
        for (uint i = 0; i < n; i++) {
            const float2 v = x[i];
            const float4 z = float4(v.x * p, v.y * p);
            p = float2(p.x * t.x - p.y * t.y, p.x * t.y + p.y * t.x);
            s0 += a * (z - s0); s1 += a * (s0 - s1); s2 += a * (s1 - s2); s3 += a * (s2 - s3); s4 += a * (s3 - s4); s5 += a * (s4 - s5);
            const float l = dot(s5.xy, s5.xy), r = dot(s5.zw, s5.zw), c = dot(s5.xy, s5.zw), h = (l + r) * .5;
            ll += l; rr += r; lr += c;
            all = max(all, h); tl = max(tl, l); tr = max(tr, r); tm = max(tm, h + c); ts = max(ts, h - c);
        }
        s[0] = s0; s[1] = s1; s[2] = s2; s[3] = s3; s[4] = s4; s[5] = s5;
        const float g = k.gain, q = g / float(n);
        out[b] = Out { ll * q, rr * q, lr * q, all * g, tl * g, tr * g, tm * g * .5f, ts * g * .5f };
    }
    """

    let rate: Double, detail: Detail
    private let queue: MTLCommandQueue, pipe: MTLComputePipelineState, bands: MTLBuffer, state: MTLBuffer, slots: [Slot], free = DispatchSemaphore(value: 3)
    private var next = 0, turns = [Double](repeating: 0, count: FilterBank.count)
    private let steps: [Double]

    init?(rate: Double, detail: Detail, device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        let n = FilterBank.count, o = MTLCompileOptions()
        o.fastMathEnabled = false                                        // the order of the sums matters for the quiet end
        guard let device, let queue = device.makeCommandQueue(), let f = try? device.makeLibrary(source: FilterBank.shader, options: o).makeFunction(name: "bank"),
              let pipe = try? device.makeComputePipelineState(function: f) else { return nil }
        self.rate = rate; self.detail = detail; self.queue = queue; self.pipe = pipe
        let hz = (0..<n).map { FilterBank.hz(Double($0)) }
        steps = hz.map { -$0 / rate }
        // six equal low-passes are 3 dB down together where each is 3/6 dB down
        let each = (pow(2, 1 / Double(FilterBank.poles)) - 1).squareRoot()
        var b = hz.map { f -> Band in
            let w = -2 * Double.pi * f / rate, cut = detail.width(f) / 2 / each
            return Band(turn: SIMD2(Float(cos(w)), Float(sin(w))), a: Float(1 - exp(-2 * .pi * cut / rate)), gain: f < rate * 0.49 ? 4 : 0)
        }
        func buffer(_ bytes: Int) -> MTLBuffer? { device.makeBuffer(length: bytes, options: .storageModeShared) }
        guard let bb = device.makeBuffer(bytes: &b, length: MemoryLayout<Band>.stride * n, options: .storageModeShared), let st = buffer(16 * FilterBank.poles * n) else { return nil }
        memset(st.contents(), 0, st.length)
        bands = bb; state = st
        slots = (0..<3).compactMap { _ in
            guard let x = buffer(8 * FilterBank.longest), let p = buffer(8 * n), let q = buffer(MemoryLayout<Out>.stride * n) else { return nil }
            return Slot(x: x, phase: p, out: q)
        }
        if slots.count < 3 { return nil }
    }

    /// `x`: left and right in turns, `n` pairs, at most `longest`. The answer comes on a thread of Metal, one after the other.
    @discardableResult
    func feed(_ x: UnsafePointer<Float>, _ n: Int, _ done: @escaping (UnsafeBufferPointer<Out>, Int) -> Void) -> MTLCommandBuffer? {
        guard n > 0, n <= FilterBank.longest else { return nil }
        free.wait()
        let s = slots[next]; next = (next + 1) % slots.count
        memcpy(s.x.contents(), x, 8 * n)
        // where every oscillator stands is kept in double precision, so it stays exact for days
        let p = s.phase.contents().bindMemory(to: Float.self, capacity: 2 * FilterBank.count)
        let angle = vDSP.multiply(2 * Double.pi, turns), c = vForce.cos(angle), d = vForce.sin(angle)
        for i in 0..<FilterBank.count {
            p[2 * i] = Float(c[i]); p[2 * i + 1] = Float(d[i])
            let t = turns[i] + steps[i] * Double(n); turns[i] = t - t.rounded(.down)
        }
        var m = UInt32(n)
        guard let cb = queue.makeCommandBuffer(), let e = cb.makeComputeCommandEncoder() else { free.signal(); return nil }
        e.setComputePipelineState(pipe)
        for (i, b) in [s.x, bands, s.phase, state, s.out].enumerated() { e.setBuffer(b, offset: 0, index: i) }
        e.setBytes(&m, length: 4, index: 5)
        e.dispatchThreads(MTLSize(width: FilterBank.count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: min(64, pipe.maxTotalThreadsPerThreadgroup), height: 1, depth: 1))
        e.endEncoding()
        cb.addCompletedHandler { [free] cb in
            if cb.status == .completed { done(UnsafeBufferPointer(start: s.out.contents().bindMemory(to: Out.self, capacity: FilterBank.count), count: FilterBank.count), n) }
            free.signal()
        }
        cb.commit()
        return cb
    }
    deinit { for _ in 0..<3 { free.wait() }; for _ in 0..<3 { free.signal() } }
}

/// What the curves show, for as long as the analyzer runs: now, the average since the last Clear, and the highest.
final class Curves {
    enum Part: Int, CaseIterable { case all, left, right, middle, side }
    private let lock = NSLock(), n = FilterBank.count
    // side by side as in `FilterBank.Out`, so that a filter is one step: ll, rr, lr, together, left, right, middle, side
    private var now: [SIMD8<Float>], top: [SIMD8<Float>], sum: [SIMD4<Double>], fast: [SIMD4<Float>], time = 0.0
    /// Seconds until the picture has fallen by about 4 dB.
    var fall = 0.15

    init() {
        now = [SIMD8<Float>](repeating: .zero, count: FilterBank.count); top = now
        sum = [SIMD4<Double>](repeating: .zero, count: FilterBank.count); fast = [SIMD4<Float>](repeating: .zero, count: FilterBank.count)
    }
    func clear() {
        lock.lock(); defer { lock.unlock() }
        for i in 0..<n { top[i] = .zero; sum[i] = .zero }
        time = 0
    }
    /// Nothing sounds any more.
    func rest() { lock.lock(); defer { lock.unlock() }; for i in 0..<n { now[i] = .zero; fast[i] = .zero } }
    /// `count`: whether this stretch belongs to the average (a pause does not).
    func take(_ o: UnsafeBufferPointer<FilterBank.Out>, seconds dt: Double, count: Bool) {
        guard o.count == n, let base = o.baseAddress else { return }
        lock.lock(); defer { lock.unlock() }
        let keep = Float(exp(-dt / fall)), slow = Float(1 - exp(-dt / 0.2)), n = n
        base.withMemoryRebound(to: SIMD8<Float>.self, capacity: n) { x in
            now.withUnsafeMutableBufferPointer { a in for i in 0..<n { a[i] = simd_max(x[i], a[i] * keep) } }
            fast.withUnsafeMutableBufferPointer { f in for i in 0..<n { f[i] += (x[i].lowHalf - f[i]) * slow } }
            guard count else { return }
            top.withUnsafeMutableBufferPointer { b in for i in 0..<n { b[i] = simd_max(x[i], b[i]) } }
            sum.withUnsafeMutableBufferPointer { s in for i in 0..<n { s[i] += simd_double(x[i].lowHalf) * dt } }
        }
        if count { time += dt }
    }
    var seconds: Double { lock.lock(); defer { lock.unlock() }; return time }
    /// Every eighth number, from the one that belongs to `p` on.
    private func column(_ x: [SIMD8<Float>], _ p: Part) -> [Float] {
        [Float](unsafeUninitializedCapacity: n) { o, used in
            x.withUnsafeBytes { vDSP_mmov($0.bindMemory(to: Float.self).baseAddress! + 3 + p.rawValue, o.baseAddress!, 1, vDSP_Length(n), 8, 1) }
            used = n
        }
    }
    func live(_ p: Part) -> [Float] { lock.lock(); defer { lock.unlock() }; return column(now, p) }
    func hold(_ p: Part) -> [Float] { lock.lock(); defer { lock.unlock() }; return column(top, p) }
    func energy(_ p: Part) -> [Float] {
        lock.lock(); defer { lock.unlock() }
        guard time > 0 else { return [Float](repeating: 0, count: n) }
        let t = 1 / time
        return sum.map { Curves.power($0, p) * Float(t) }
    }
    /// The mean of the last fifth of a second.
    func recent(_ p: Part) -> [Float] { lock.lock(); defer { lock.unlock() }; return fast.map { Curves.power(simd_double($0), p) } }
    private static func power(_ v: SIMD4<Double>, _ p: Part) -> Float {
        switch p {
        case .all: return Float((v.x + v.y) / 2)
        case .left: return Float(v.x)
        case .right: return Float(v.y)
        case .middle: return Float(max(0, (v.x + v.y) / 2 + v.z) / 2)
        case .side: return Float(max(0, (v.x + v.y) / 2 - v.z) / 2)
        }
    }
    /// Where the sound stands in `rows` ranges from low to high: −1 left … 1 right, how wide (0 mono … 1 nothing in the middle), how strong,
    /// and how much left and right work against each other (0 … 1), so that it gets quieter in mono.
    func stage(_ rows: Int, average: Bool) -> [(at: Float, wide: Float, power: Float, against: Float)] {
        lock.lock(); defer { lock.unlock() }
        let per = n / rows
        return (0..<rows).map { r in
            var v = SIMD4<Double>.zero
            for i in r * per..<(r + 1) * per { v += average ? sum[i] : simd_double(fast[i]) }
            let a = v.x, b = v.y, c = v.z
            let s = a + b
            guard s > 0 else { return (0, 0, 0, 0) }
            // taken by itself, a sound that is only panned is not wide: what is left after turning it back to the middle
            let both = c / max(1e-30, (a * b).squareRoot()), share = Float(min(1, 2 * min(a, b) / s * 4))
            return (Float((b - a) / s), Float(max(0, 1 - max(0, both))) * share, Float(s / 2 / Double(per) / (average ? max(time, 1e-9) : 1)), Float(min(1, max(0, -both))) * share)
        }
    }

    /// Powers as dB, on request averaged over a part of an octave.
    static func db(_ p: [Float], smooth: Double = 0) -> [Float] {
        var x = p
        // three times over a narrower part: as wide in all, but round. Once would turn every tone into a block with steps at its sides
        let half = Int((smooth * Double(FilterBank.perOctave) / 2 / 3.0.squareRoot()).rounded())
        if smooth > 0, half > 0 {
            var sum = [Double](repeating: 0, count: p.count + 1)
            for _ in 0..<3 {
                for i in x.indices { sum[i + 1] = sum[i] + Double(x[i]) }
                for i in x.indices { let a = max(0, i - half), b = min(x.count, i + half + 1); x[i] = Float(max(0, sum[b] - sum[a]) / Double(b - a)) }
            }
        }
        return vDSP.add(multiplication: (vForce.log10(vDSP.clip(x, to: 1e-15...1e9)), 10), 0)
    }
}
