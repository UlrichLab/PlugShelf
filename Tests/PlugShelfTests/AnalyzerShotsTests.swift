import AppKit
import AVFoundation
import Metal
import XCTest
@testable import PlugShelf

/// Snapshots, the difference of two curves, the user's own marks and the crest factor.
final class AnalyzerShotsTests: XCTestCase {
    private var folder: URL!, own = ""
    override func setUp() { own = "plugshelf.shots.\(getpid()).\(UUID().uuidString)"; folder = FileManager.default.temporaryDirectory.appendingPathComponent(own) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder); UserDefaults(suiteName: own)?.removePersistentDomain(forName: own) }

    private func play(_ a: Analyzer, _ seconds: Double, _ l: (Double) -> Double, _ r: ((Double) -> Double)? = nil) {
        for k in 0..<Int(seconds * 100) { let t = (0..<480).map { Double(k * 480 + $0) / 48000 }; let x = t.map { Float(l($0)) }; a.feed(rate: 48000, x, r.map { f in t.map { Float(f($0)) } } ?? x) }
        usleep(200_000)
    }
    private func sine(_ hz: Double, _ level: Double) -> (Double) -> Double { { level * sin(2 * .pi * hz * $0) } }
    private func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }

    func testCurvesAreKeptToAHundredthOfADecibel() throws {
        let x = (0..<FilterBank.count).map { i -> Float in i == 7 ? 0 : pow(10, Float.random(in: -12...1)) }, y = try XCTUnwrap(AnalyzerShots.unpack(AnalyzerShots.pack(x)))
        XCTAssertEqual(AnalyzerShots.pack(x).count, 3840); XCTAssertEqual(y[7], 0)
        for i in x.indices where i != 7 { XCTAssertEqual(10 * log10(x[i]), 10 * log10(y[i]), accuracy: 0.006) }
        XCTAssertNil(AnalyzerShots.unpack(Data([1, 2, 3])))
    }
    func testSnapshotsAreStillThereTomorrow() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No graphics chip here") }
        let a = Analyzer(), s = AnalyzerShots(folder); XCTAssertNil(s.add("Master", 0, a.curves, a.levels), "nothing measured")
        play(a, 2, sine(1000, 0.5), sine(1000, 0.25))
        let one = try XCTUnwrap(s.add("Master", 0xFF8040, a.curves, a.levels)), two = try XCTUnwrap(s.add("Kick", 0x40FF80, a.curves, a.levels))
        XCTAssertEqual([one.number, two.number], [-1, -2]); XCTAssertTrue(one.title.hasPrefix("Master ")); XCTAssertTrue(one.note.contains("LUFS"))
        try Data("not a snapshot".utf8).write(to: folder.appendingPathComponent("broken.json"))
        let again = AnalyzerShots(folder); XCTAssertEqual(again.all.map(\.name), ["Master", "Kick"]); XCTAssertEqual(again.all[0].color, 0xFF8040); XCTAssertEqual(again.all.map(\.id), [one.id, two.id])
        for p in Curves.Part.allCases { XCTAssertEqual(10 * log10(again.all[0].energy[p]!.max()!), 10 * log10(a.curves.energy(p).max()!), accuracy: 0.01, "\(p)") }
        XCTAssertEqual(try XCTUnwrap(again.all[0].peak), -6.02, accuracy: 0.1)
        again.remove(-1); XCTAssertEqual(AnalyzerShots(folder).all.map(\.name), ["Kick"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("broken.json").path), "what cannot be read is left alone")
    }
    /// The buttons themselves: a snapshot before, a change, and what the change did.
    func testBeforeAndAfter() throws {
        guard AnalyzerRenderer() != nil else { throw XCTSkip("No graphics chip here") }
        let store = UserDefaults(suiteName: own)!, a = Analyzer(), w = AnalyzerWindow(store: store, engine: a, folder: folder)
        let box = try XCTUnwrap(w.make()); box.frame = CGRect(x: 0, y: 0, width: 1200, height: 700); box.layoutSubtreeIfNeeded()
        let view = try XCTUnwrap(all(box).first { $0 is AnalyzerView } as? AnalyzerView), list = try XCTUnwrap(all(box).first { $0 is AnalyzerList } as? AnalyzerList)
        func chip(_ l: String) throws -> AnalyzerWindow.Chip { try XCTUnwrap(all(box).first { $0 is NSButton && ($0.accessibilityLabel() ?? "").hasPrefix(l) } as? AnalyzerWindow.Chip, l) }
        try chip("Snapshot of the master").performClick(nil); XCTAssertTrue(view.stills.isEmpty); XCTAssertTrue(list.text.hasPrefix("Nothing has been measured"), list.text)
        play(a, 2, sine(1000, 0.25)); try chip("Snapshot of the master").performClick(nil); XCTAssertEqual(view.stills.map(\.number), [-1])
        a.clear(); play(a, 3, sine(1000, 0.5))
        try chip("Difference with the master").performClick(nil); _ = view.picture(); XCTAssertFalse(view.differs, "one alone, and nothing to compare it with"); XCTAssertTrue(try chip("Difference with the master").on)
        try chip("Difference with Master ").performClick(nil); _ = view.picture()
        XCTAssertEqual(try XCTUnwrap(view.difference(at: 1000)), 6.02, accuracy: 0.1); XCTAssertNil(view.difference(at: 40), "there is nothing in both"); XCTAssertEqual(view.compared.first, "Master"); XCTAssertTrue(view.compared.last!.hasPrefix("Master "))
        // the first off and on again: now it is the other way round
        try chip("Difference with the master").performClick(nil); try chip("Difference with the master").performClick(nil); _ = view.picture(); XCTAssertEqual(try XCTUnwrap(view.difference(at: 1000)), -6.02, accuracy: 0.1)
        // what was chosen for the snapshot is there after a new start, and so is the snapshot
        try chip("Difference with the master").performClick(nil); try chip("Difference with Master ").performClick(nil); _ = view.picture(); XCTAssertFalse(view.differs)
        let m = w.channelMenu(-1); m.performActionForItem(at: try XCTUnwrap(m.items.firstIndex { $0.title == "Mid" })); try chip("Show Master ").performClick(nil); XCTAssertTrue(view.stills.isEmpty)
        let next = AnalyzerWindow(store: store, engine: Analyzer(), folder: folder), box2 = try XCTUnwrap(next.make()), view2 = try XCTUnwrap(all(box2).first { $0 is AnalyzerView } as? AnalyzerView)
        XCTAssertTrue(view2.stills.isEmpty, "it was switched off"); try XCTUnwrap(all(box2).first { ($0.accessibilityLabel() ?? "").hasPrefix("Show Master ") } as? NSButton).performClick(nil); XCTAssertEqual(view2.stills.count, 1)
        XCTAssertEqual((all(box2).first { ($0.accessibilityLabel() ?? "").hasPrefix("Channel of Master ") } as? NSButton)?.title, "Mid")
        let d = next.shotMenu(-1); XCTAssertEqual(d.items.map(\.title), ["Delete this snapshot"]); d.performActionForItem(at: 0); XCTAssertTrue(view2.stills.isEmpty); XCTAssertTrue(AnalyzerShots(folder).all.isEmpty)
    }
    func testDifferenceOfSidesAndReferences() throws {
        guard let p = AnalyzerRenderer() else { throw XCTSkip("No graphics chip here") }
        let a = Analyzer(), v = AnalyzerView(a, p); v.setFrameSize(NSSize(width: 900, height: 400)); play(a, 2, sine(1000, 0.5), sine(1000, 0.25))
        func side(_ s: AnalyzerLook.Sides, _ offset: Double = 0) -> AnalyzerSide { AnalyzerSide(number: 0, name: "Master", tint: AnalyzerView.orange, sides: s, offset: offset, smooth: 0) { a.curves.energy($0) } }
        func at(_ hz: Double) throws -> Double { _ = v.picture(); return try XCTUnwrap(v.difference(at: hz)) }
        v.diff = [side(.ms)]; XCTAssertEqual(try at(1000), 20 * log10(0.375 / 0.125), accuracy: 0.1); XCTAssertEqual(v.compared, ["Master mid", "Master side"])
        v.diff = [side(.lr)]; XCTAssertEqual(try at(1000), 6.02, accuracy: 0.1); v.diff = [side(.left, 3), side(.right)]; XCTAssertEqual(try at(1000), 9.02, accuracy: 0.1)
        // noise that is as loud in every octave is flat beside a flat reference, whether it is a style or a song of one's own
        let b = Analyzer(); v.diff = []
        var g = SystemRandomNumberGenerator(), rows = [Double](repeating: 0, count: 16), n = 0
        func pink(_: Double) -> Double { n += 1; for k in rows.indices where n % (1 << k) == 0 { rows[k] = Double.random(in: -1...1, using: &g) }; return rows.reduce(0, +) / 60 }
        play(b, 12, pink)
        let u = AnalyzerView(b, p); u.setFrameSize(NSSize(width: 900, height: 400)); u.diff = [AnalyzerSide(number: 0, name: "Master", tint: AnalyzerView.orange, sides: .both, offset: 0, smooth: 1) { b.curves.energy($0) }]
        for own in [false, true] {
            u.reference = AnalyzerReference(name: "Flat", db: [Float](repeating: 0, count: 60), own: own); _ = u.picture()
            for hz in [150.0, 400, 1000, 2500, 6000] { XCTAssertEqual(try XCTUnwrap(u.difference(at: hz)), 0, accuracy: 2.5, "\(own) \(hz)") }
            u.reference = AnalyzerReference(name: "Bass", db: (0..<60).map { $0 < 20 ? 12 : 0 }, own: own); _ = u.picture()
            XCTAssertEqual(try XCTUnwrap(u.difference(at: 1500)) - XCTUnwrap(u.difference(at: 100)), 12, accuracy: 3, "\(own)")
        }
        XCTAssertEqual(Difference.span([5, -11, .nan], from: 12), 12); XCTAssertEqual(Difference.span([5, -20, .nan], from: 12), 24); XCTAssertEqual(Difference.span([300, 300], from: 12), 48); XCTAssertEqual(Difference.span([.nan], from: 12), 12)
    }
    func testOwnMarks() throws {
        guard let p = AnalyzerRenderer() else { throw XCTSkip("No graphics chip here") }
        let a = Analyzer(), v = AnalyzerView(a, p); v.setFrameSize(NSSize(width: 900, height: 400)); play(a, 3) { t in [300.0, 450, 3000].reduce(0) { $0 + 0.2 * sin(2 * .pi * $1 * t) } }
        _ = v.picture(); let s = v.scale
        v.pin(CGPoint(x: s.x(3000) + 6, y: s.y(-20))); XCTAssertEqual(v.pins.count, 1); XCTAssertFalse(v.pins[0].dip); XCTAssertEqual(FilterBank.hz(Double(v.pins[0].band)), 3000, accuracy: 15); XCTAssertEqual(try XCTUnwrap(v.spot(v.pins[0])).db, -13.98, accuracy: 0.3)
        // between two tones: the hole
        let low = try XCTUnwrap((Int(FilterBank.band(310))..<Int(FilterBank.band(440))).min { a.curves.energy(.all)[$0] < a.curves.energy(.all)[$1] }), hole = Double(10 * log10(a.curves.energy(.all)[low]))
        v.pin(CGPoint(x: s.x(FilterBank.hz(Double(low))) + 2, y: s.y(hole))); XCTAssertEqual(v.pins.count, 2); XCTAssertTrue(v.pins[1].dip); XCTAssertEqual(Double(v.pins[1].band), Double(low), accuracy: 6)
        // the height goes along with the curve; without Energy it is the curve of this moment, and in a pause there is none
        v.look.energy = false; _ = v.picture(); XCTAssertEqual(try XCTUnwrap(v.spot(v.pins[0])).db, -13.98, accuracy: 0.3)
        play(a, 3.6) { _ in 0 }; _ = v.picture(); XCTAssertNil(v.spot(v.pins[0])); v.look.energy = true; _ = v.picture(); XCTAssertNotNil(v.spot(v.pins[0]))
        let there = try XCTUnwrap(v.spot(v.pins[0])).at; v.pin(CGPoint(x: there.x + 3, y: there.y - 3)); XCTAssertEqual(v.pins.count, 1, "a click on it takes it away"); XCTAssertTrue(v.pins[0].dip)
        v.pin(CGPoint(x: 2, y: 2)); XCTAssertEqual(v.pins.count, 1); v.unpin(); XCTAssertTrue(v.pins.isEmpty)
    }
    /// With real events: two fingers alone change nothing, ⌘ comes closer, and the button and a double-click lead back.
    func testComesCloserOnlyOnPurpose() throws {
        guard let p = AnalyzerRenderer() else { throw XCTSkip("No graphics chip here") }
        let a = Analyzer(), v = AnalyzerView(a, p), w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 400), styleMask: .borderless, backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false; w.contentView = v; play(a, 2, sine(1000, 0.5)); _ = v.picture()
        func scroll(_ y: Int32, _ x: Int32, _ f: CGEventFlags = []) throws {
            let c = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)); c.flags = f
            // without a window an event lies in the coordinates of the screen
            let mid = v.convert(CGPoint(x: v.scale.box.midX, y: v.scale.box.midY), to: nil), top = NSScreen.screens.first?.frame.height ?? 0; c.location = CGPoint(x: mid.x, y: top - mid.y)
            v.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: c))); _ = v.picture()
        }
        func click(_ at: CGPoint, _ n: Int) throws { for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { let e = try XCTUnwrap(NSEvent.mouseEvent(with: t, location: v.convert(at, to: nil), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1)); t == .leftMouseDown ? v.mouseDown(with: e) : v.mouseUp(with: e) } }
        try scroll(80, 0); try scroll(0, 80); XCTAssertFalse(v.closer); XCTAssertNil(v.home)
        try scroll(80, 0, .maskCommand); XCTAssertTrue(v.closer); let lo = v.scale.lo, wide = v.scale.hi - lo; try scroll(80, 0); XCTAssertEqual(v.scale.hi - v.scale.lo, wide, accuracy: 0.01); try scroll(0, 80); XCTAssertNotEqual(v.scale.lo, lo, "closer, two fingers move it to the side")
        let b = try XCTUnwrap(v.home); try click(CGPoint(x: b.midX, y: b.midY), 1); XCTAssertFalse(v.closer); XCTAssertTrue(v.pins.isEmpty, "the button sets no mark"); _ = v.picture(); XCTAssertNil(v.home)
        try scroll(80, 0, .maskCommand); let m = CGPoint(x: v.scale.box.midX, y: v.scale.box.midY); try click(m, 1); XCTAssertEqual(v.pins.count, 1); try click(m, 2); XCTAssertFalse(v.closer); XCTAssertTrue(v.pins.isEmpty)
        if let d = ProcessInfo.processInfo.environment["PLUGSHELF_PICTURE"] { try scroll(80, 0, .maskCommand); try v.picture()?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d + "/shots-closer.png")) }
    }
    func testCrestFactor() throws {
        func crest(_ l: (Double) -> Double, _ r: ((Double) -> Double)? = nil, _ seconds: Double = 4, rest: Bool = false) -> Double? {
            let m = Loudness(rate: 48000)
            for k in 0..<Int(seconds * 100) { let t = (0..<480).map { Double(k * 480 + $0) / 48000 }, x = t.map { Float(l($0)) }; m.feed(x, r.map { f in t.map { Float(f($0)) } } ?? x) }
            if rest { m.rest() }
            return m.crest
        }
        let tone = sine(997, 0.5)
        XCTAssertEqual(try XCTUnwrap(crest(tone)), 3.01, accuracy: 0.02); XCTAssertEqual(try XCTUnwrap(crest { tone($0) > 0 ? 0.5 : -0.5 }), 0, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(crest(tone, { _ in 0 })), 3.01, accuracy: 0.02, "only the left side"); XCTAssertEqual(try XCTUnwrap(crest { max(-0.25, min(0.25, tone($0))) }), try XCTUnwrap(crest { max(-0.5, min(0.5, 2 * tone($0))) }), accuracy: 0.01, "how loud it is does not matter")
        // half of the time silence: 3 dB more
        XCTAssertEqual(try XCTUnwrap(crest { $0.truncatingRemainder(dividingBy: 1) < 0.5 ? tone($0) : 0 }), 6.02, accuracy: 0.35)
        // after the end it does not run away, and in a pause there is none
        XCTAssertEqual(try XCTUnwrap(crest({ $0 < 4 ? tone($0) : 0 }, nil, 6)), 3.01, accuracy: 0.05); XCTAssertNil(crest(tone, rest: true)); XCTAssertNil(crest { _ in 0 })
    }
    /// How it looks; only written where PLUGSHELF_PICTURE says.
    func testPictures() throws {
        guard AnalyzerRenderer() != nil else { throw XCTSkip("No graphics chip here") }
        let env = ProcessInfo.processInfo.environment, store = UserDefaults(suiteName: own)!, a = Analyzer(), w = AnalyzerWindow(store: store, engine: a, folder: folder)
        a.tracks.set([.init(id: "a", name: "Kick", color: 0xFF6B61, number: 1), .init(id: "b", name: "Bass", color: 0x5CB8FF, number: 2)])
        let box = try XCTUnwrap(w.make()); box.frame = CGRect(x: 0, y: 0, width: 1400, height: 780); box.layoutSubtreeIfNeeded(); let v = try XCTUnwrap(all(box).first { $0 is AnalyzerView } as? AnalyzerView), l = try XCTUnwrap(all(box).first { $0 is AnalyzerList } as? AnalyzerList)
        func press(_ s: String) throws { try XCTUnwrap(all(box).first { $0 is NSButton && ($0.accessibilityLabel() ?? "").hasPrefix(s) } as? NSButton, s).performClick(nil) }
        func keep(_ n: String) throws {
            box.layoutSubtreeIfNeeded(); let r = try XCTUnwrap(v.picture()); guard let d = env["PLUGSHELF_PICTURE"] else { return }
            let c = try XCTUnwrap(l.bitmapImageRepForCachingDisplay(in: l.bounds)); l.cacheDisplay(in: l.bounds, to: c)
            for (rep, k) in [(r, ""), (c, "-list")] { try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d + "/shots-" + n + k + ".png")) }
        }
        let song = env["PLUGSHELF_SONG"].flatMap { try? AVAudioFile(forReading: URL(fileURLWithPath: $0)) }; var bass = 0.0
        /// The same part of the song, brighter and with less bass the second time.
        func part(_ change: Bool) {
            guard let song, let b = AVAudioPCMBuffer(pcmFormat: song.processingFormat, frameCapacity: 512) else { 
                let gain = change ? 0.06 : 0.1
                func saw(_ t: Double) -> Double { var y = 0.0; for k in 1...30 { let n = Double(k); y += gain / n * sin(2 * Double.pi * 110 * n * t) }; return y }
                return play(a, 2, saw)
            }
            song.framePosition = min(song.length / 3, 20 * 44100)
            for _ in 0..<900 { guard (try? song.read(into: b)) != nil, let d = b.floatChannelData else { break }
                let x = (0..<Int(b.frameLength)).map { i -> Float in let s = Double(d[0][i]); bass += (s - bass) * 0.03; return Float(change ? s - 0.6 * bass : s) }; a.feed(rate: song.processingFormat.sampleRate, x, x) }
            usleep(200_000)
        }
        part(false); try press("Show Kick"); try press("Show Bass"); try press("Snapshot of the master"); a.clear(); part(true); try keep("both")
        let s = v.scale; for f in [60.0, 1300] { v.pin(CGPoint(x: s.x(f), y: s.y(-30))) }; try keep("marks")
        try press("Difference with the master"); try press("Difference with Master "); _ = v.picture(); v.beat?(); v.unpin(); v.pin(CGPoint(x: s.x(200), y: s.box.midY + 60)); try keep("diff"); XCTAssertTrue(v.differs); XCTAssertTrue(l.text.contains(" minus "), l.text)
        box.frame = CGRect(x: 0, y: 0, width: 456, height: 640); try keep("narrow")
    }
}
