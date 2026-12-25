import AppKit
import Metal

/// The numbers on the picture. Every digit and every word is drawn once and kept on the graphics chip; from then on it is only put in its place,
/// which costs next to nothing, while letting macOS write them anew ten times a second was the dearest part of the whole analyzer.
final class Letters {
    struct Vertex { var at: SIMD2<Float>, uv: SIMD2<Float>, color: SIMD4<Float> }
    private struct Key: Hashable { let font: NSFont, text: String }
    /// In pixels: where it is in the store, how big, and how far the next one is.
    private struct Cell { var at = SIMD2<Float>.zero, size = SIMD2<Float>.zero, step: Float = 0 }
    static let side = 1024, pad = 2

    private let device: MTLDevice
    private(set) var store: MTLTexture?, vertices: [Vertex] = []
    private var cells: [Key: Cell] = [:], next = (x: 0, y: 0, row: 0), full = false, scale: CGFloat = 2
    init(_ device: MTLDevice) { self.device = device }

    /// Everything that is to be read, written anew. `scale`: pixels in a point.
    func write(_ k: CGFloat, _ all: () -> Void) {
        if k != scale || store == nil { empty(k) }
        vertices.removeAll(keepingCapacity: true); full = false; all()
        // no room for another word: what is needed now gets a store of its own
        if full { empty(k); vertices.removeAll(keepingCapacity: true); full = false; all() }
    }
    private func empty(_ k: CGFloat) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: Letters.side, height: Letters.side, mipmapped: false); d.usage = .shaderRead; d.storageMode = .shared
        store = device.makeTexture(descriptor: d); cells = [:]; next = (0, 0, 0); scale = k
    }
    /// Digits and signs one by one, letters as whole words.
    static func parts(_ s: String) -> [String] {
        var out: [String] = [], word = ""
        for c in s {
            if c.isLetter || c == "♯" { word.append(c); continue }
            if !word.isEmpty { out.append(word); word = "" }
            out.append(String(c))
        }
        return word.isEmpty ? out : out + [word]
    }
    func width(_ s: String, _ f: NSFont) -> CGFloat { Letters.parts(s).reduce(0) { $0 + CGFloat(cell(Key(font: f, text: $1)).step) } / scale }
    /// `p`: the upper left corner of the line; `align` 0.5 is centred, 1 ends there.
    @discardableResult
    func put(_ s: String, _ p: CGPoint, _ f: NSFont, _ c: SIMD4<Float>, align: CGFloat = 0) -> CGFloat {
        let l = Letters.parts(s).map { cell(Key(font: f, text: $0)) }, wide = l.reduce(0) { $0 + $1.step }, k = Float(scale)
        // whole pixels, else the letters are blurred
        var x = (Float(p.x) * k - wide * Float(align)).rounded(); let y = (Float(p.y) * k).rounded()
        for g in l {
            if g.size.x > 0 {
                let a = SIMD2(x - Float(Letters.pad), y), b = a + g.size, q = [(a, g.at), (SIMD2(b.x, a.y), g.at + SIMD2(g.size.x, 0)), (SIMD2(a.x, b.y), g.at + SIMD2(0, g.size.y)), (b, g.at + g.size)].map { Vertex(at: $0 / k, uv: $1, color: c) }
                vertices.append(q[0]); vertices.append(q[1]); vertices.append(q[2]); vertices.append(q[1]); vertices.append(q[3]); vertices.append(q[2])
            }
            x += g.step
        }
        return CGFloat(wide) / scale
    }
    private func cell(_ key: Key) -> Cell {
        if let c = cells[key] { return c }
        let a = NSAttributedString(string: key.text, attributes: [.font: key.font, .foregroundColor: NSColor.white]), z = a.size()
        var c = Cell(); c.step = Float((z.width * scale).rounded())
        let w = min(Letters.side, Int((z.width * scale).rounded(.up)) + 2 * Letters.pad), h = min(Letters.side, Int((z.height * scale).rounded(.up)) + 1)
        if key.text != " " {
            if next.x + w > Letters.side { next = (0, next.row, next.row) }
            guard next.y + h <= Letters.side else { full = true; return c }
            guard let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let m = g.data else { return c }
            g.translateBy(x: CGFloat(Letters.pad), y: CGFloat(h)); g.scaleBy(x: scale, y: -scale)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true); a.draw(at: .zero); NSGraphicsContext.restoreGraphicsState()
            let p = m.assumingMemoryBound(to: UInt8.self), ink = (0..<w * h).map { p[4 * $0 + 3] }
            store?.replace(region: MTLRegionMake2D(next.x, next.y, w, h), mipmapLevel: 0, withBytes: ink, bytesPerRow: w)
            c.at = SIMD2(Float(next.x), Float(next.y)); c.size = SIMD2(Float(w), Float(h))
            next.x += w; next.row = max(next.row, next.y + h)
        }
        cells[key] = c
        return c
    }
}
