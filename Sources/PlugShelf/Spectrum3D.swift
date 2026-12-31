import AppKit
import Metal
import simd

/// The view in three dimensions: one plane for every layer.
final class Spectrum3D {
    struct Curve {
        var live: [Float]
        var average: [Float] = []
        var hold: [Float] = []
        var color: SIMD4<Float>?
    }
    struct Layer {
        var number: Int
        var name: String
        var curves: [Curve]
        var emphasis: Float = 1
    }
    struct Camera: Codable, Equatable {
        var yaw: Double
        var pitch: Double
        var depth: Double
        /// How many times larger than it fits, and how far moved, in parts of the box.
        var size = 1.0, x = 0.0, y = 0.0
        static let standard = Camera(yaw: 28, pitch: 24, depth: 0.7)
        func turned(by delta: CGSize) -> Camera {
            var c = self
            c.yaw = min(65, max(-65, yaw + delta.width * 0.35)); c.pitch = min(60, max(-30, pitch + delta.height * 0.35))      // below 0 one looks from underneath
            return c
        }
        /// Larger or smaller; the place `at`, counted from the middle of the box in parts of it, stays where it is.
        func sized(_ to: Double, at: CGPoint = .zero) -> Camera {
            var c = self; c.size = min(4, max(1, to)); let k = c.size / size
            return c.moved(to: CGPoint(x: at.x - (at.x - x) * k, y: at.y - (at.y - y) * k))
        }
        func moved(to p: CGPoint) -> Camera { var c = self; let most = (size - 1) / 2; c.x = min(most, max(-most, p.x)); c.y = min(most, max(-most, p.y)); return c }
    }
    struct Scene {
        var size: CGSize
        var box: CGRect
        var pixelsPerPoint: CGFloat
        var lo: Double, hi: Double, range: Double, slope: Double
        var layers: [Layer]
        var camera: Camera
        var pointed: Double?
    }
    struct Label {
        enum Kind { case frequency, level, layer(number: Int) }
        var kind: Kind, text: String, at: CGPoint
        var align: CGFloat
        var opacity: Float
    }
    struct Hit { var number: Int, curve: Int, index: Int, db: Float, at: CGPoint }

    private static let perspective = 0.17
    private static let frequencies = [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]
    private static func bin(_ hz: Int) -> Double { 192 * log2(Double(hz) / 20) }

    // Homogeneous screen points. Input is (visible fraction, height above floor, layer depth, 1).
    private struct View {
        let matrix: simd_double4x4
        let reversed: Bool
        let count: Int
        let first: Int, interior: Int, groups: Int

        init?(_ s: Scene) {
            let b = s.box, c = s.camera
            guard !s.layers.isEmpty, b.width > 0, b.height > 0, !b.isInfinite,
                  s.lo >= 0, s.hi <= 1919, s.hi > s.lo, s.range > 0,
                  s.range.isFinite, s.slope.isFinite, c.yaw.isFinite, c.pitch.isFinite,
                  c.depth.isFinite else { return nil }
            count = s.layers.count
            let a = c.yaw * .pi / 180, p = c.pitch * .pi / 180
            let ca = cos(a), sa = sin(a), cp = cos(p), sp = sin(p)
            reversed = ca * cp < 0
            let depth = count == 1 ? 0 : min(1.5, max(0, c.depth))
            let tilt = min(1, (abs(a) + abs(p) + depth) * 15)
            let height = b.height / b.width * (1 - 0.22 * tilt)
            let k = Spectrum3D.perspective * tilt / max(1, height)
            let x = SIMD4<Double>(ca, sa * sp, sa * cp, -k * sa * cp)
            let y = SIMD4<Double>(0, -cp, sp, -k * sp) * height
            let z = SIMD4<Double>(-sa, ca * sp, ca * cp, -k * ca * cp) * depth
            let origin = SIMD4<Double>(0, 0, 0, 1) - (x + y) * 0.5
            let rotation = simd_double4x4(columns: (x, y, z, origin))
            var low = SIMD2<Double>(repeating: .infinity), high = -low
            for i in 0..<8 {
                let v = rotation * SIMD4(Double(i & 1), Double((i >> 1) & 1), Double(i >> 2) - 0.5, 1)
                let q = SIMD2(v.x, v.y) / v.w
                low = simd_min(low, q)
                high = simd_max(high, q)
            }
            // names and levels stand on the side of the back plane: the other one needs little room
            let pad = min(74, b.width * 0.21), sideways = { (turn: Double) in pad * (0.2 + 0.8 * min(1, max(0, 0.75 + turn * 5))) * tilt }
            let padL = count == 1 ? pad * tilt : sideways(-a), padR = count == 1 ? pad * tilt : sideways(a)
            let padY = min(17, b.height * 0.1) * tilt
            // it may be stretched a little to fill the box
            let wide = (b.width - padL - padR) / max(1e-10, high.x - low.x), tall = (b.height - 2 * padY) / max(1e-10, high.y - low.y)
            let sx = min(wide, tall * 1.8), sy = min(tall, wide * 1.8)
            let center = SIMD2<Double>(b.midX + (padL - padR) / 2, b.midY - padY * 0.4) - (high + low) * SIMD2(sx, sy) * 0.5
            let middle = SIMD2<Double>(b.midX, b.midY), at = middle + (center - middle) * c.size + SIMD2(c.x * b.width, c.y * b.height)
            let fit = simd_double4x4(columns: (SIMD4(sx * c.size,0,0,0), SIMD4(0,sy * c.size,0,0),
                                             SIMD4(0,0,1,0), SIMD4(at.x,at.y,0,1)))
            matrix = fit * rotation
            first = Int(s.lo.rounded(.down)) + 1
            interior = max(0, Int(s.hi.rounded(.up)) - first)
            let width = min(b.width * c.size, hypot(sx * x.x, sy * x.y) * c.size / max(0.5, 1 - k))
            // A strip uses an incoming and an outgoing pair at each join.
            groups = min(interior, max(1, Int(min(1920, width)) - 2))
        }

        func z(_ layer: Int) -> Double { count == 1 ? 0 : 0.5 - Double(layer) / Double(count - 1) }
        var front: Int { reversed ? count - 1 : 0 }
        var back: Int { reversed ? 0 : count - 1 }
        func point(_ u: Double, _ height: Double, _ layer: Int) -> CGPoint {
            let q = matrix * SIMD4(u, height, z(layer), 1)
            return CGPoint(x: q.x / q.w, y: q.y / q.w)
        }
    }

    private static func level(_ db: Double, _ i: Double, _ s: Scene) -> Double {
        guard db.isFinite else { return 0 }
        return max(0, min(1, 1 + (db + s.slope * (i - 1083.6) / 192) / s.range))
    }

    static func place(index: Double, db: Double, layer: Int, in scene: Scene) -> CGPoint {
        guard let v = View(scene) else { return scene.box.origin }
        return v.point((index - scene.lo) / (scene.hi - scene.lo), level(db, index, scene), layer)
    }

    static func labels(_ s: Scene) -> [Label] {
        guard let v = View(s) else { return [] }
        var result = [Label](), used = [CGRect]()
        func add(_ kind: Label.Kind, _ text: String, _ p: CGPoint, _ align: CGFloat, _ opacity: Float) {
            let width = CGFloat(text.count) * 6
            guard width > 0, width <= s.box.width, s.box.height >= 12 else { return }
            // enlarged: what lies outside has no label, but the scales stay at the edge
            if p.y < s.box.minY - 8 || p.y > s.box.maxY + 8 { if case .frequency = kind {} else { return } }
            if case .frequency = kind, p.x < s.box.minX || p.x > s.box.maxX { return }
            let x = min(s.box.maxX - width, max(s.box.minX, p.x - width * align))
            let y = min(s.box.maxY - 12, max(s.box.minY, p.y - 6))
            let rect = CGRect(x: x, y: y, width: width, height: 12)
            guard !used.contains(where: { $0.intersects(rect) }) else { return }
            used.append(rect.insetBy(dx: -4, dy: -2))
            result.append(Label(kind: kind, text: text, at: CGPoint(x: x + width * align, y: y + 6),
                                align: align, opacity: opacity))
        }
        let shift = v.point(0.5, 0, v.back).x - v.point(0.5, 0, v.front).x
        let left = shift <= 0
        let forward = v.point(0, 0, v.front).x <= v.point(1, 0, v.front).x
        let side: Double = left == forward ? 0 : 1
        for i in 0..<v.count {
            let n = v.reversed ? v.count - i - 1 : i
            let layer = s.layers[n]
            var q = v.point(side, 0, n)
            let capacity = max(s.camera.size > 1 ? 12 : 1, Int(((left ? q.x - s.box.minX : s.box.maxX - q.x) - 6) / 6))
            let name = layer.name.count > capacity ? String(layer.name.prefix(capacity - 1)) + "…" : layer.name
            q.x += left ? -6 : 6
            add(.layer(number: layer.number), name, q, left ? 1 : 0, layer.emphasis)
        }
        // below the plane that stands lowest: seen from underneath that is the back one
        let lowest = v.point(0.5, 0, v.back).y > v.point(0.5, 0, v.front).y ? v.back : v.front
        for hz in frequencies {
            let i = bin(hz)
            guard i >= s.lo, i <= s.hi else { continue }
            var q = v.point((i - s.lo) / (s.hi - s.lo), 0, lowest)
            q.y += 15
            add(.frequency, hz < 1000 ? String(hz) : "\(hz / 1000)k", q, 0.5, 0.78)
        }
        let scaleLeft = shift < 0
        let edge: Double = scaleLeft == forward ? 0 : 1
        let outer = v.point(edge, 0, v.front).x
        for db in stride(from: 0, through: Int(s.range), by: 10) {
            var q = v.point(edge, 1 - Double(db) / s.range, v.back)
            q.x = scaleLeft ? min(q.x, outer) - 6 : max(q.x, outer) + 6
            add(.level, db == 0 ? "0 dB" : "−\(db)", q, scaleLeft ? 1 : 0, 0.66)
        }
        return result
    }

    private static func clean(_ x: Float) -> Float { x.isFinite ? x : -150 }
    private static func interpolate(_ a: [Float], _ i: Double) -> Float {
        let j = Int(i)
        return simd_mix(clean(a[j]), clean(a[min(1919, j + 1)]), Float(i - Double(j)))
    }

    // Same peak buckets as the vertex shader. Only dash lengths and picking need them on CPU.
    private static func sample(_ a: [Float], _ j: Int, _ v: View, _ s: Scene) -> SIMD2<Float> {
        if j == 0 || j == v.groups + 1 {
            let i = j == 0 ? s.lo : s.hi
            return SIMD2(Float(i), Float(level(Double(interpolate(a, i)), i, s)))
        }
        let start = v.first + (j - 1) * v.interior / v.groups
        let end = v.first + j * v.interior / v.groups
        let slope = Float(s.slope) / 192
        var best = start
        var db = clean(a[start]) + slope * (Float(start) - 1083.6)
        for i in (start + 1)..<end {
            let value = clean(a[i]) + slope * (Float(i) - 1083.6)
            if value > db { best = i; db = value }
        }
        return SIMD2(Float(best), max(0, min(1, 1 + db / Float(s.range))))
    }

    static func hit(_ p: CGPoint, in s: Scene) -> Hit? {
        guard s.box.contains(p), let v = View(s) else { return nil }
        let mouse = SIMD2<Double>(p.x, p.y)
        for k in 0..<v.count {
            let layer = v.reversed ? v.count - k - 1 : k
            for (c, curve) in s.layers[layer].curves.enumerated() where curve.live.count == 1920 {
                var best: Hit?, distance = 25.0
                var prev = SIMD2<Double>.zero, last = SIMD2<Float>.zero
                for j in 0...(v.groups + 1) {
                    let t = sample(curve.live, j, v, s)
                    let pt = v.point((Double(t.x) - s.lo) / (s.hi - s.lo), Double(t.y), layer)
                    let pos = SIMD2<Double>(pt.x, pt.y)
                    defer { prev = pos; last = t }
                    guard j > 0, max(t.y, last.y) > 0 else { continue }
                    let d = pos - prev
                    let f = min(1, max(0, dot(mouse - prev, d) / max(1e-12, dot(d, d))))
                    let near = prev + f * d
                    let r = simd_distance_squared(mouse, near)
                    guard r < distance else { continue }
                    distance = r
                    let i = Int((Double(last.x) + f * Double(t.x - last.x)).rounded())
                    best = Hit(number: s.layers[layer].number, curve: c, index: i,
                               db: clean(curve.live[i]), at: CGPoint(x: near.x, y: near.y))
                }
                if let hit = best { return hit }
            }
        }
        return nil
    }
    private struct Frame {
        var matrix: simd_float4x4
        var axis: SIMD4<Float>
        var viewport: SIMD4<Float>
        var bins: SIMD4<Int32>
    }
    private struct Brush {
        var color: SIMD4<Float>
        var style: SIMD4<Float>
        var ends: SIMD4<Float>
    }
    private let pipeline: MTLRenderPipelineState
    private var buffers = [MTLBuffer?](repeating: nil, count: 3)

    init?(device: MTLDevice, pixelFormat: MTLPixelFormat, sampleCount: Int) {
        do {
            let library = try device.makeLibrary(source: Self.source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "spectrumVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "spectrumFragment")
            descriptor.rasterSampleCount = sampleCount
            guard let target = descriptor.colorAttachments[0] else { return nil }
            target.pixelFormat = pixelFormat
            target.isBlendingEnabled = true
            target.sourceRGBBlendFactor = .one
            target.sourceAlphaBlendFactor = .one
            target.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            NSLog("Spectrum3D: %@", error.localizedDescription)
            return nil
        }
    }

    private static func dashes(_ a: [Float], to dst: UnsafeMutableRawPointer, _ v: View,
                               _ s: Scene, _ frame: Frame, _ z: Float) {
        let out = dst.assumingMemoryBound(to: SIMD4<Float>.self)
        let m = frame.matrix.columns
        let base = m.3 + z * m.2
        var previous = SIMD2<Float>.zero, length: Float = 0
        for j in 0...(v.groups + 1) {
            let q = sample(a, j, v, s)
            let u = (q.x - frame.axis.x) / (frame.axis.y - frame.axis.x)
            let p = base + u * m.0 + q.y * m.1
            let pos = SIMD2(p.x, p.y) / p.w
            if j != 0 { length += simd_distance(previous, pos) }
            out[j] = SIMD4(q.x, q.y, length, 0)
            previous = pos
        }
    }

    func draw(_ encoder: MTLRenderCommandEncoder, _ scene: Scene, turn: Int) {
        let s = scene, scale = s.pixelsPerPoint
        guard buffers.indices.contains(turn), let v = View(s), scale > 0 else { return }
        let w = (s.size.width * scale).rounded(), h = (s.size.height * scale).rounded()
        guard w > 0, h > 0, w <= 65536, h <= 65536 else { return }
        let b = s.box
        let x = max(0, ceil(b.minX * scale)), y = max(0, ceil(b.minY * scale))
        let right = min(w, floor(b.maxX * scale)), bottom = min(h, floor(b.maxY * scale))
        guard right > x, bottom > y else { return }

        let bytes = 1920 * MemoryLayout<Float>.stride
        var needed = 0
        for layer in s.layers {
            for c in layer.curves {
                if c.live.count == 1920 { needed += bytes }
                if c.hold.count == 1920 { needed += bytes }
                if c.average.count == 1920 { needed += 4 * bytes }
            }
        }
        needed = max(needed, 256)
        if (buffers[turn]?.length ?? 0) < needed {
            buffers[turn] = pipeline.device.makeBuffer(length: needed, options: .storageModeShared)
        }
        guard let buffer = buffers[turn] else { return }
        let memory = buffer.contents()
        var offset = 0
        encoder.setRenderPipelineState(pipeline)
        encoder.setCullMode(.none)
        encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: w, height: h, znear: 0, zfar: 1))
        encoder.setScissorRect(MTLScissorRect(x: Int(x), y: Int(y), width: Int(right-x), height: Int(bottom-y)))
        defer {
            encoder.setScissorRect(MTLScissorRect(x: 0, y: 0, width: Int(w), height: Int(h)))
        }
        let lo = Float(s.lo), hi = Float(s.hi)
        let m = v.matrix.columns
        var frame = Frame(matrix: simd_float4x4(columns: (SIMD4<Float>(m.0), SIMD4<Float>(m.1),
                                                        SIMD4<Float>(m.2), SIMD4<Float>(m.3))),
                          axis: SIMD4(lo, hi, Float(s.range), Float(s.slope) / 192),
                          viewport: SIMD4(2 / Float(s.size.width), -2 / Float(s.size.height), 0, 0),
                          bins: SIMD4(Int32(v.first), Int32(v.interior), Int32(v.groups), 0))
        encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        let white = SIMD4<Float>(repeating: 1), spectrum = SIMD4<Float>(0, 0, 0, -1)
        let far = Float(v.z(v.back)), near = Float(v.z(v.front))
        let span = SIMD4<Float>(lo, 0, hi, 0)
        let vertices = 2 * (v.groups + 2)
        let lineVertices = 4 * (v.groups + 1)
        func paint(_ mode: Float, _ z: Float, _ color: SIMD4<Float>, _ alpha: Float,
                   _ width: Float, _ ends: SIMD4<Float>, _ count: Int = 4) {
            var brush = Brush(color: color, style: SIMD4(z, mode, width, alpha), ends: ends)
            encoder.setVertexBytes(&brush, length: MemoryLayout<Brush>.stride, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: count)
        }
        func upload(_ a: [Float]) {
            a.withUnsafeBytes { src in
                if let p = src.baseAddress { memory.advanced(by: offset).copyMemory(from: p, byteCount: bytes) }
            }
            encoder.setVertexBufferOffset(offset, index: 0)
            offset += bytes
        }
        for hz in Self.frequencies {
            let i = Float(Self.bin(hz))
            if i >= lo && i <= hi && far != near {
                paint(1, far, white, 0.095, 0.8, SIMD4(i,0,i,near))
            }
        }
        for db in stride(from: 0, through: Int(s.range), by: 10) {
            let t = 1 - Float(db) / Float(s.range)
            paint(0, far, white, db % 20 == 0 ? 0.145 : 0.078, 0.8, SIMD4(lo,t,hi,t))
        }
        let pointer = s.pointed.map { Float($0) } ?? -1
        let pointed = pointer >= lo && pointer <= hi
        if pointed {
            if far != near { paint(1, far, white, 0.42, 1, SIMD4(pointer,0,pointer,near)) }
            paint(0, far, white, 0.42, 1, SIMD4(pointer,0,pointer,1))
        }
        for k in 0..<v.count {
            let n = v.reversed ? k : v.count - k - 1
            let layer = s.layers[n], z = Float(v.z(n)), strength = layer.emphasis
            let tint = layer.curves.first?.color ?? spectrum
            paint(0, z, tint, 0.35 * strength, 0.9, span, tint.w < 0 ? 66 : 4)
            for c in layer.curves.indices.reversed() {
                let curve = layer.curves[c], color = curve.color ?? spectrum
                if curve.live.count == 1920 {
                    upload(curve.live)
                    paint(2, z, color, (c == 0 ? 0.42 : 0.15) * strength, 0, span, vertices)
                    paint(3, z, color, 0.95 * strength, 1.2, span, lineVertices)
                }
                if curve.average.count == 1920 {
                    Self.dashes(curve.average, to: memory.advanced(by: offset), v, s, frame, z)
                    encoder.setVertexBufferOffset(offset, index: 0)
                    offset += 4 * bytes
                    paint(4, z, color, 0.9 * strength, 1.8, span, lineVertices)
                }
                if curve.hold.count == 1920 {
                    upload(curve.hold)
                    paint(3, z, color, 0.8 * strength, 1.4, span, lineVertices)
                }
                if pointed && c == 0 && curve.live.count == 1920 {
                    let db = Self.interpolate(curve.live, Double(pointer))
                    let height = Float(Self.level(Double(db), Double(pointer), s))
                    paint(5, z, color, strength, 6, SIMD4(pointer,height,0,0))
                }
            }
        }
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Frame { float4x4 matrix; float4 axis, viewport; int4 bins; };
    struct Brush { float4 color, style, ends; };
    struct Raster {
        float4 position [[position]];
        float4 color;
        float2 local;
        float3 clip;
        float radius [[flat]];
        int mode [[flat]];
    };
    constant float keys[] = {0,260,560,860,1200,1500,1690,1900};
    constant float3 colors[] = {
        {1,.30,.30},{1,.42,.30},{1,.64,.26},{1,.85,.32},
        {.33,.90,.54},{.30,.82,1},{.50,.60,1},{.76,.52,1}
    };
    float3 rainbow(float x) {
        int i = 0;
        while (i < 6 && x > keys[i+1]) ++i;
        return mix(colors[i], colors[i+1], saturate((x-keys[i])/(keys[i+1]-keys[i])));
    }
    float readDB(device const float *data, int i) {
        float a = data[i];
        return (as_type<uint>(a) & 0x7f800000u) == 0x7f800000u ? -150.f : a;
    }
    float3 peak(device const float *data, constant Frame &f, int j, int mode) {
        if (mode == 4) return ((device const float4 *)data)[j].xyz;
        int first = f.bins.x, n = f.bins.y, groups = f.bins.z;
        float x, db;
        if (j == 0 || j == groups+1) {
            x = j == 0 ? f.axis.x : f.axis.y;
            int i = int(x);
            db = mix(readDB(data,i), readDB(data,min(1919,i+1)), fract(x)) + f.axis.w*(x-1083.6f);
        } else {
            int a = first + (j-1)*n/groups, b = first + j*n/groups;
            x = float(a);
            db = readDB(data,a) + f.axis.w*(x-1083.6f);
            for (int i = a+1; i < b; ++i) {
                float value = readDB(data,i) + f.axis.w*(float(i)-1083.6f);
                if (value > db) { db = value; x = float(i); }
            }
        }
        return float3(x, saturate(1.f+db/f.axis.z), 0);
    }
    float2 project(constant Frame &f, float2 q, float z) {
        float u = (q.x-f.axis.x)/(f.axis.y-f.axis.x);
        float4 p = f.matrix * float4(u,q.y,z,1);
        return p.xy / p.w;
    }
    float2 normal(float2 d) { return float2(-d.y,d.x)*rsqrt(max(1.e-14f,dot(d,d))); }
    float edge(float2 p, float2 a, float2 b, float2 inside) {
        float2 n = normal(b-a);
        return dot(p-a,n) * sign(dot(inside-a,n));
    }
    vertex Raster spectrumVertex(uint id [[vertex_id]], device const float *data [[buffer(0)]],
                                 constant Frame &f [[buffer(1)]], constant Brush &b [[buffer(2)]]) {
        int j = int(id/2), mode = int(b.style.y);
        float side = (id&1) ? 1.f : -1.f;
        float z = b.style.x, radius = b.style.z*.5f, alpha = b.style.w;
        float2 p, local = float2(side*(radius+.5f),0);
        float3 clip = float3(10);
        float x;
        if (mode <= 1) {
            float2 a = project(f,b.ends.xy,z);
            float2 end = mode == 1 ? project(f,float2(b.ends.z,0),b.ends.w) : project(f,b.ends.zw,z);
            float t = float(j) / (b.color.a < 0 ? 32.f : 1.f);
            x = mix(b.ends.x,b.ends.z,t);
            p = mix(a,end,t) + normal(end-a)*local.x;
        } else if (mode == 5) {
            x = b.ends.x;
            local.y = (j == 0 ? -1.f : 1.f)*(radius+.5f);
            p = project(f,b.ends.xy,z) + local;
            clip.x = edge(p,project(f,float2(f.axis.x,0),z),project(f,float2(f.axis.y,0),z),
                          project(f,float2(x,1),z));
        } else {
            bool incoming = (j & 1) != 0;
            if (mode != 2) j = (j+1)/2;
            float3 q = peak(data,f,j,mode);
            x = q.x;
            float2 a = project(f,q.xy,z);
            float2 foot = project(f,float2(x,0),z);
            if (mode == 2) {
                p = side > 0 ? a : foot;
                alpha *= side > 0 ? 1.f : .045f;
            } else {
                float2 prev = project(f,peak(data,f,max(0,j-1),mode).xy,z);
                float2 next = project(f,peak(data,f,min(f.bins.z+1,j+1),mode).xy,z);
                float2 n0 = normal(a-prev), n1 = normal(next-a);
                if (j == 0) n0 = n1;
                if (j == f.bins.z+1) n1 = n0;
                float2 bisector = n0+n1;
                // Bevel acute turns so the stroke keeps its width up both flanks.
                float denom = dot(bisector,n1);
                float2 join = denom < .6f ? (incoming ? n0 : n1) : bisector/denom;
                p = a + join * local.x;
                local.y = q.z;
                float2 l = project(f,float2(f.axis.x,0),z), r = project(f,float2(f.axis.y,0),z);
                float2 top = project(f,float2(x,1),z);
                clip.x = edge(p,l,r,top);
                clip.y = edge(p,l,project(f,float2(f.axis.x,1),z),r);
                clip.z = edge(p,r,project(f,float2(f.axis.y,1),z),l);
            }
        }
        Raster o;
        o.position = float4(p*f.viewport.xy+float2(-1,1),0,1);
        o.color = b.color.a < 0 ? float4(rainbow(x),alpha) : float4(b.color.rgb, b.color.a*alpha);
        o.local = local; o.radius = radius; o.mode = mode; o.clip = clip;
        return o;
    }
    fragment float4 spectrumFragment(Raster in [[stage_in]]) {
        float a = in.color.a;
        if (in.mode != 2) {
            float d = in.mode == 5 ? length(in.local) : abs(in.local.x);
            a *= saturate(in.radius+.5f-d);
            a *= saturate(min(in.clip.x,min(in.clip.y,in.clip.z))+.5f);
            if (in.mode == 3 || in.mode == 4) a *= smoothstep(in.radius+.5f,3.5f,in.clip.x);
            if (in.mode == 4) a *= saturate(2.5f-abs(fract((in.local.y+1.5f)/7.f)*7.f-3.5f));
        }
        return float4(in.color.rgb*a,a);
    }
    """
}

// What an earlier version has saved has no size.
extension Spectrum3D.Camera {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(yaw: try c.decode(Double.self, forKey: .yaw), pitch: try c.decode(Double.self, forKey: .pitch), depth: try c.decode(Double.self, forKey: .depth),
                  size: try c.decodeIfPresent(Double.self, forKey: .size) ?? 1, x: try c.decodeIfPresent(Double.self, forKey: .x) ?? 0, y: try c.decodeIfPresent(Double.self, forKey: .y) ?? 0)
    }
}
