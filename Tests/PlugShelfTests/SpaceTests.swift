import XCTest
import Metal
@testable import PlugShelf

/// The analyzer in three dimensions: what is drawn, and what the mouse does with it.
final class SpaceTests: XCTestCase {
    private func strand(_ f: @escaping (Double) -> Double) -> Strand {
        let s = Strand(); s.begin(48000, .high)
        for k in 0..<250 { let x = (0..<480).map { Float(f(Double(k * 480 + $0) / 48000)) }; _ = s.take(x, x, fresh: false) }
        return s
    }
    private func keep(_ v: AnalyzerView, _ name: String) throws {
        let p = try XCTUnwrap(v.picture()); if let d = ProcessInfo.processInfo.environment["PLUGSHELF_PICTURES"] { try p.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d + "/3d-\(name).png")) }
    }
    func testFlatItIsTheSamePictureAndOldSettingsStay() throws {
        var s = Spectrum3D.Scene(size: CGSize(width: 900, height: 400), box: CGRect(x: 30, y: 8, width: 800, height: 350), pixelsPerPoint: 2, lo: 300, hi: 1500, range: 80, slope: 1.5, layers: [.init(number: 1, name: "A", curves: []), .init(number: 2, name: "B", curves: [])], camera: .init(yaw: 0, pitch: 0, depth: 0))
        var flat = AnalyzerScale(); flat.box = s.box; flat.lo = 300; flat.hi = 1500; flat.range = 80
        for hz in [80.0, 440, 3000] { for db in [-70.0, -20] { for l in 0...1 {
            let p = Spectrum3D.place(index: FilterBank.band(hz), db: db, layer: l, in: s); XCTAssertEqual(p.x, flat.x(hz), accuracy: 0.05); XCTAssertEqual(p.y, flat.y(db + 1.5 * log2(hz / 1000)), accuracy: 0.05)
        } } }
        s.layers = []; XCTAssertTrue(Spectrum3D.labels(s).isEmpty); XCTAssertNil(Spectrum3D.hit(CGPoint(x: 100, y: 100), in: s))
        let old = AnalyzerLook.read(Data(#"{"range":60,"pick":true}"#.utf8)); XCTAssertFalse(old.solid); XCTAssertEqual(old.camera, .standard); XCTAssertEqual(old.range, 60)
        var new = old; new.solid = true; new.camera.yaw = -12; XCTAssertEqual(AnalyzerLook.read(try JSONEncoder().encode(new)), new)
    }
    func testTheMouse() throws {
        guard let painter = AnalyzerRenderer() else { throw XCTSkip("No graphics chip here") }
        let a = Analyzer(), v = AnalyzerView(a, painter), w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 520), styleMask: [.titled], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = v
        for k in 0..<250 { let x = (0..<480).map { i -> Float in let t = Double(k * 480 + i) / 48000; return Float(0.4 * sin(2 * .pi * 60 * t) + 0.2 * sin(2 * .pi * 900 * t) + 0.05 * sin(2 * .pi * 6000 * t)) }; a.feed(rate: 48000, x, x) }
        let kick = strand { 0.5 * sin(2 * .pi * 60 * $0) }, lead = strand { t in (1...6).reduce(0) { $0 + 0.2 / Double($1) * sin(2 * .pi * 400 * Double($1) * t) } }; usleep(300_000)
        v.look.solid = true; v.look.peaksNow = false; try keep(v, "master"); XCTAssertEqual(v.scene?.layers.map(\.number), [0])
        v.layers = [AnalyzerLayer(number: 1, name: "Kick", tint: SIMD4(1, 0.5, 0.4, 1), strand: kick, offset: 0), AnalyzerLayer(number: 2, name: "Lead", tint: SIMD4(0.4, 0.8, 1, 1), strand: lead, offset: 0)]
        try keep(v, "tracks"); var s = try XCTUnwrap(v.scene); XCTAssertEqual(s.layers.map(\.number), [1, 2, 0], "the master is at the back")
        XCTAssertFalse(v.marked.isEmpty)

        func mouse(_ k: NSEvent.EventType, _ p: CGPoint, _ clicks: Int = 1) throws { let e = try XCTUnwrap(NSEvent.mouseEvent(with: k, location: v.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)); switch k { case .leftMouseDown: v.mouseDown(with: e); case .leftMouseUp: v.mouseUp(with: e); case .mouseMoved: v.mouseMoved(with: e); default: v.mouseDragged(with: e) } }
        func drag(_ from: CGPoint, _ x: Int64, _ y: Int64) throws {
            try mouse(.leftMouseDown, from)
            let c = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: CGPoint(x: 5, y: 5), mouseButton: .left)); c.setIntegerValueField(.mouseEventDeltaX, value: x); c.setIntegerValueField(.mouseEventDeltaY, value: y)
            let at = v.convert(CGPoint(x: from.x + CGFloat(x), y: from.y + CGFloat(y)), to: nil); c.location = CGPoint(x: at.x, y: NSScreen.screens[0].frame.height - at.y)      // without a window an event lies in the coordinates of the screen
            v.mouseDragged(with: try XCTUnwrap(NSEvent(cgEvent: c))); try mouse(.leftMouseUp, from); _ = v.picture()
        }
        func wheel(_ y: Int32, _ f: CGEventFlags = [], across x: Int32 = 0) throws {
            let c = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)); c.flags = f
            let at = v.convert(CGPoint(x: 330, y: 200), to: nil); c.location = CGPoint(x: at.x, y: NSScreen.screens[0].frame.height - at.y); v.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: c))); _ = v.picture()
        }
        var saved: AnalyzerLook?; v.resized = { saved = $0 }
        // on nothing: the corner on the lower left
        let empty = CGPoint(x: s.box.minX + 6, y: s.box.maxY - 6); XCTAssertNil(v.under(empty))
        try drag(empty, -40, 30); XCTAssertEqual(v.look.camera.yaw, 42, accuracy: 0.1); XCTAssertEqual(v.look.camera.pitch, 34.5, accuracy: 0.1); XCTAssertEqual(saved?.camera, v.look.camera, "remembered"); XCTAssertTrue(v.pins.isEmpty)
        try keep(v, "turned")
        // up to the flat view, and on to a look from underneath: there the back plane stands lower than the front one
        func floors() -> CGFloat { Spectrum3D.place(index: 900, db: -80, layer: 0, in: v.scene!).y - Spectrum3D.place(index: 900, db: -80, layer: 2, in: v.scene!).y }
        let above = v.look.camera; XCTAssertGreaterThan(floors(), 0)
        for (p, name) in [(4.0, "low"), (0, "level"), (-12, "under"), (-30, "lowest")] {
            v.look.camera = above.turned(by: CGSize(width: 0, height: (p - above.pitch) / 0.35)); XCTAssertEqual(v.look.camera.pitch, p, accuracy: 0.01); try keep(v, name)
            if p < -5 { XCTAssertLessThan(floors(), 0) }
        }
        XCTAssertEqual(v.look.camera.turned(by: CGSize(width: 0, height: -999)).pitch, -30); v.look.camera = above; _ = v.picture()
        // the front goes where the mouse goes
        func front() -> CGFloat { Spectrum3D.place(index: 900, db: -80, layer: 0, in: v.scene!).x - Spectrum3D.place(index: 900, db: -80, layer: 2, in: v.scene!).x }
        let was = front(); try drag(empty, 30, 0); XCTAssertGreaterThan(front(), was)
        // the wheel: not before a click, not with the pointer gone
        try mouse(.mouseMoved, CGPoint(x: 330, y: 200)); v.mouseExited(with: try XCTUnwrap(NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)))
        let depth = v.look.camera.depth; try wheel(60); XCTAssertEqual(v.look.camera.depth, depth, "only looked at")
        try mouse(.leftMouseDown, empty); try mouse(.leftMouseUp, empty); try wheel(60); XCTAssertGreaterThan(v.look.camera.depth, depth); try keep(v, "deep"); try wheel(-2000); XCTAssertEqual(v.look.camera.depth, 0)
        // two fingers sideways turn it and leave the distance alone
        let yaw = v.look.camera.yaw; try wheel(3, across: 40); XCTAssertEqual(v.look.camera.yaw, yaw - 14, accuracy: 0.1); XCTAssertEqual(v.look.camera.depth, 0)
        try mouse(.leftMouseDown, empty, 1); try mouse(.leftMouseUp, empty, 1); try mouse(.leftMouseDown, empty, 2); try mouse(.leftMouseUp, empty, 2); _ = v.picture(); XCTAssertEqual(v.look.camera, .standard); XCTAssertEqual(saved?.camera, .standard)

        // a click on a curve marks its peak, and the mark lies on it; or holds the curve
        s = v.scene!; let l = s.layers[1].curves[0].live, top = (900..<1000).filter { abs($0 - Int(FilterBank.band(400))) < 30 }.max { l[$0] < l[$1] } ?? Int(FilterBank.band(400)), at = Spectrum3D.place(index: Double(top), db: Double(l[top]), layer: 1, in: s)
        XCTAssertEqual(v.under(at), 2); try mouse(.leftMouseDown, at); try mouse(.leftMouseUp, at); XCTAssertEqual(v.pins.first?.number, 2); XCTAssertEqual(try XCTUnwrap(v.spot(v.pins[0])).at.x, at.x, accuracy: 6)
        try mouse(.mouseMoved, at); try keep(v, "hover"); v.unpin()
        v.look.pick = true; try mouse(.leftMouseDown, at); try mouse(.leftMouseUp, at); XCTAssertEqual(v.picked, 2); try keep(v, "held"); v.look.pick = false
        // closer: on a curve the range moves, beside it the picture still turns
        try wheel(120, .maskCommand); XCTAssertTrue(v.closer); s = v.scene!
        let live = s.layers[2].curves[0].live, i = (Int(s.lo) + 1..<Int(s.hi)).max { live[$0] < live[$1] }!, on = Spectrum3D.place(index: Double(i), db: Double(live[i]), layer: 2, in: s), camera = v.look.camera, lo = v.scale.lo
        XCTAssertNotNil(v.under(on)); try drag(on, 25, 0); XCTAssertEqual(v.look.camera, camera); XCTAssertNotEqual(v.scale.lo, lo)
        try drag(empty, 25, 0); XCTAssertNotEqual(v.look.camera, camera); try keep(v, "closer")
        v.reference = AnalyzerReference(name: "Flat", db: [Float](repeating: 0, count: 60), own: true); v.whole(); v.look.camera = .standard; v.setFrameSize(NSSize(width: 420, height: 700)); try keep(v, "docked")
        v.look.solid = false; try keep(v, "flat"); XCTAssertNil(v.scene)
        // the sliders in the corner: there with the mouse, Depth only in 3D, and under them no line for the pointer
        v.setFrameSize(NSSize(width: 1100, height: 520))
        for deep in [false, true] {
            v.look.solid = deep; v.whole(); _ = v.picture(); try mouse(.mouseMoved, CGPoint(x: 300, y: 200)); XCTAssertFalse(v.strip.isHidden); XCTAssertEqual(v.knobs.isHidden, !deep); XCTAssertEqual(v.zoomKnob.doubleValue, 0, accuracy: 0.001)
            v.zoomKnob.doubleValue = 0.4; v.zoomKnob.sendAction(v.zoomKnob.action, to: v.zoomKnob.target); XCTAssertTrue(v.closer); XCTAssertEqual(v.scale.closeness, 0.4, accuracy: 0.001)
            if deep { v.depthKnob.doubleValue = 1.2; v.depthKnob.sendAction(v.depthKnob.action, to: v.depthKnob.target); XCTAssertEqual(v.look.camera.depth, 1.2, accuracy: 0.001); XCTAssertEqual(saved?.camera.depth ?? 0, 1.2, accuracy: 0.001) }
            try mouse(.mouseMoved, CGPoint(x: 300, y: 200)); if let d = ProcessInfo.processInfo.environment["PLUGSHELF_PICTURES"] {
                let p = try XCTUnwrap(v.picture()), shot = NSGraphicsContext(bitmapImageRep: p)
                for k in [v.strip, v.knobs] where !k.isHidden { let b = try XCTUnwrap(k.bitmapImageRepForCachingDisplay(in: k.bounds)); k.cacheDisplay(in: k.bounds, to: b); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = shot; let r = NSRect(x: k.frame.minX, y: v.bounds.height - k.frame.maxY, width: k.frame.width, height: k.frame.height); NSColor(white: 0.12, alpha: 1).setFill(); r.fill(); b.draw(in: r); NSGraphicsContext.restoreGraphicsState() }
                try p.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d + "/3d-knobs\(deep).png"))
            }
            try mouse(.mouseMoved, CGPoint(x: v.strip.frame.midX, y: v.strip.frame.midY)); XCTAssertNil(v.pointed); XCTAssertFalse(v.strip.isHidden)
            v.whole(); XCTAssertEqual(v.zoomKnob.doubleValue, 0, accuracy: 0.001)
        }
        // the picture itself larger: the place it grows from stays, on a curve it is moved, and nothing leaves its box
        v.whole(); v.look.camera = .standard; _ = v.picture(); let one = v.scene!, spot = Spectrum3D.place(index: 900, db: -40, layer: 0, in: one), b = one.box
        v.look.camera = v.look.camera.sized(2, at: CGPoint(x: (spot.x - b.midX) / b.width, y: (spot.y - b.midY) / b.height)); try keep(v, "large"); let big = v.scene!
        let now = Spectrum3D.place(index: 900, db: -40, layer: 0, in: big); XCTAssertEqual(now.x, spot.x, accuracy: 0.1); XCTAssertEqual(now.y, spot.y, accuracy: 0.1)
        let wideOne = Spectrum3D.place(index: 1000, db: -40, layer: 0, in: one).x - spot.x; XCTAssertEqual(Spectrum3D.place(index: 1000, db: -40, layer: 0, in: big).x - now.x, 2 * wideOne, accuracy: 0.2)
        XCTAssertTrue(Spectrum3D.labels(big).allSatisfy { b.insetBy(dx: -1, dy: -1).contains($0.at) }); XCTAssertNotNil(v.home)
        XCTAssertEqual(Spectrum3D.Camera.standard.sized(9).size, 4); XCTAssertEqual(Spectrum3D.Camera.standard.sized(3).moved(to: CGPoint(x: 9, y: -9)).x, 1); XCTAssertEqual(v.look.camera.sized(1).x, 0)
        try mouse(.leftMouseDown, CGPoint(x: v.home!.midX, y: v.home!.midY)); try mouse(.leftMouseUp, CGPoint(x: 5, y: 5)); XCTAssertEqual(v.look.camera.size, 1, "Whole picture")
        XCTAssertEqual(try JSONDecoder().decode(Spectrum3D.Camera.self, from: Data(#"{"yaw":5,"pitch":6,"depth":0.2}"#.utf8)), .init(yaw: 5, pitch: 6, depth: 0.2), "saved by an earlier version")
        // each view comes back as it was left
        v.look.camera.yaw = -20; v.zoomKnob.doubleValue = 0.5; v.zoomKnob.sendAction(v.zoomKnob.action, to: v.zoomKnob.target); let range = v.scale.lo
        v.look.solid = false; XCTAssertFalse(v.closer); v.look.solid = true; XCTAssertEqual(v.scale.lo, range); XCTAssertEqual(v.look.camera.yaw, -20); v.whole()
        v.setFrameSize(NSSize(width: 420, height: 700))
        v.look.solid = true; v.layers = []; v.master = false; try keep(v, "nothing")
        // what it costs beside 2D, with the letters
        v.master = true; v.setFrameSize(NSSize(width: 1100, height: 520))
        for on in [false, true] { v.look.solid = on; v.rehearse(5) {}; let t = clock(); v.rehearse(200) {}; print("3D \(on): \(String(format: "%.2f", Double(clock() - t) / Double(CLOCKS_PER_SEC) * 1000 / 200)) ms CPU per picture") }
    }
}
