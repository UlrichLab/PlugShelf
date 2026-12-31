import AppKit
import AVFoundation
import Metal
import XCTest
@testable import PlugShelf

final class AnalyzerTests: XCTestCase {
    func testWindowStaysOnTheScreen() {
        let s = NSRect(x: 0, y: 0, width: 1800, height: 1130)
        XCTAssertEqual(AnalyzerWindow.inside(NSRect(x: 49, y: -54, width: 1687, height: 1055), s), NSRect(x: 49, y: 0, width: 1687, height: 1055))
        XCTAssertEqual(AnalyzerWindow.inside(NSRect(x: 300, y: 200, width: 900, height: 400), s), NSRect(x: 300, y: 200, width: 900, height: 400))
        XCTAssertEqual(AnalyzerWindow.inside(NSRect(x: 2500, y: 900, width: 2400, height: 1400), s), s)
    }
    func testScale() {
        var s = AnalyzerScale(); s.box = CGRect(x: 30, y: 8, width: 900, height: 400)
        XCTAssertEqual(s.hz(s.x(440)), 440, accuracy: 0.01)
        let x = s.x(100); s.zoom(4, at: x); XCTAssertEqual(s.x(100), x, accuracy: 0.01, "the place under the mouse stays")
        for _ in 0..<40 { s.zoom(2, at: x) }; XCTAssertEqual(s.hi - s.lo, 96, accuracy: 0.01)
        s.move(1e6); XCTAssertEqual(s.hi, AnalyzerScale.whole, accuracy: 0.01)
        for _ in 0..<40 { s.zoom(0.5, at: x) }; XCTAssertEqual(s.lo, 0, accuracy: 0.01); XCTAssertEqual(s.hi, AnalyzerScale.whole, accuracy: 0.01)
        XCTAssertEqual(AnalyzerScale.note(440), "A4"); XCTAssertEqual(AnalyzerScale.note(446), "A4 +23")
    }
    func testClearsWhenPlaybackStartsAndSleepsInAPause() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No graphics chip here") }
        let a = Analyzer(), tone = (0..<480).map { (i: Int) -> Float in let w = 2 * Double.pi * 1000 * Double(i) / 48000; return Float(0.5 * sin(w)) }, none = [Float](repeating: 0, count: 480)
        func play(_ x: [Float], _ s: Double) { for _ in 0..<Int(s * 100) { a.feed(rate: 48000, x, x) } }
        play(tone, 2); XCTAssertEqual(a.state, .playing); usleep(100_000); XCTAssertEqual(a.curves.seconds, 2, accuracy: 0.05)
        play(none, 5); usleep(100_000); XCTAssertEqual(a.state, .quiet); XCTAssertEqual(a.curves.seconds, 2.4, accuracy: 0.05, "a pause does not count")
        play(tone, 1); usleep(100_000); XCTAssertEqual(a.curves.seconds, 1, accuracy: 0.05, "a new start is a new measurement")
        a.autoClear = false; play(none, 5); play(tone, 1); usleep(100_000); XCTAssertEqual(a.curves.seconds, 2.4, accuracy: 0.05)
        a.clear(); play(tone, 20); XCTAssertEqual(a.levels.integrated!, -6.02, accuracy: 0.1)
    }
    /// Draws the window's picture without a screen. PLUGSHELF_PICTURE names a folder, PLUGSHELF_SONG a sound file: then the pictures are kept.
    func testPicture() throws {
        guard let p = AnalyzerRenderer() else { throw XCTSkip("No graphics chip here") }
        let a = Analyzer(), v = AnalyzerView(a, p), env = ProcessInfo.processInfo.environment
        v.setFrameSize(NSSize(width: 1180, height: 500))
        if let song = env["PLUGSHELF_SONG"], let f = try? AVAudioFile(forReading: URL(fileURLWithPath: song)), let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 512) {
            f.framePosition = min(f.length / 3, 20 * 44100)
            for _ in 0..<1200 { guard (try? f.read(into: b)) != nil, b.frameLength > 0, let d = b.floatChannelData else { break }
                a.feed(rate: f.processingFormat.sampleRate, Array(UnsafeBufferPointer(start: d[0], count: Int(b.frameLength))), Array(UnsafeBufferPointer(start: d[f.processingFormat.channelCount > 1 ? 1 : 0], count: Int(b.frameLength)))) }
        } else { for k in 0..<200 { let x = (0..<480).map { (i: Int) -> Float in let w = 2 * Double.pi * Double(k * 480 + i) / 48000; return Float(0.3 * sin(60 * w) + 0.1 * sin(1000 * w)) }; a.feed(rate: 48000, x, x) } }
        usleep(200_000)
        v.reference = AnalyzerReference(name: "Test", db: (0..<60).map { Float(-abs(Double($0) - 12) * 0.35) }, own: false)
        func keep(_ name: String) throws { let r = try XCTUnwrap(v.picture()); if let d = env["PLUGSHELF_PICTURE"] { try r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d + "/" + name + ".png")) }
            if name == "stereo" { let c = r.colorAt(x: 80, y: 30); XCTAssertEqual(c?.redComponent ?? 1, 0.07, accuracy: 0.08) } }
        try keep("stereo")
        v.look.sides = .ms; v.reference = nil; try keep("ms")
        v.look.sides = .both; v.look.rainbow = false; v.setFrameSize(NSSize(width: 600, height: 300)); try keep("small")
        v.look.rainbow = true; v.setFrameSize(NSSize(width: 456, height: 590)); try keep("narrow")
        // kick and bass over each other
        func play(_ s: Strand, _ f: (Double) -> Double) { s.begin(48000, .high); for k in 0..<250 { let x = (0..<480).map { (i: Int) -> Float in Float(f(Double(k * 480 + i) / 48000)) }; _ = s.take(x, x, fresh: false) } }
        let kick = Strand(), bass = Strand()
        play(kick) { t in let u = t.truncatingRemainder(dividingBy: 0.5), p = 2 * Double.pi * (50 * u + 6 * (1 - exp(-u * 40))); return 0.7 * exp(-u * 9) * sin(p) + 0.1 * exp(-u * 300) * sin(2 * .pi * 3000 * u) }
        play(bass) { t in (1...12).reduce(0) { $0 + 0.35 / Double($1) * sin(2 * .pi * 55 * Double($1) * t) } }
        usleep(200_000)
        let red = SIMD4<Float>(1, 0.42, 0.38, 1), blue = SIMD4<Float>(0.36, 0.72, 1, 1)
        v.layers = [AnalyzerLayer(number: 1, name: "Kick", tint: red, strand: kick, offset: 0), AnalyzerLayer(number: 2, name: "Bass", tint: blue, strand: bass, offset: 0)]
        try keep("tracks-narrow"); v.setFrameSize(NSSize(width: 1380, height: 640)); try keep("tracks")
        let o = v.hides; XCTAssertFalse(o.isEmpty)
        let both = v.layers; v.layers = both; XCTAssertEqual(v.hides, o, "the same tracks once more leave everything as it is")
        for i in v.layers.indices { v.layers[i].sides = i == 0 ? .side : .ms }; _ = v.picture(); XCTAssertTrue(v.hides.isEmpty, "the sides of a kick in the middle are silent"); for i in v.layers.indices { v.layers[i].sides = .both }; _ = v.picture()
        // one track in the hand: it stays as it was while everything goes on behind it, itself as well, and lets go on a second click
        v.look.pick = true; let on = CGPoint(x: 700, y: 560), who = try XCTUnwrap(v.under(on)); v.pick(on); XCTAssertEqual(v.picked, who); let grip = v.grip; try keep("tracks-taken"); XCTAssertEqual(v.colorspace?.name, CGColorSpace.sRGB)
        play(kick) { 0.5 * sin(2 * .pi * 4000 * $0) }; play(bass) { 0.4 * sin(2 * .pi * 900 * $0) }; usleep(200_000); try keep("tracks-held")
        XCTAssertEqual(v.grip, grip, "it stands still"); let moved = v.under(CGPoint(x: 700, y: 560)); XCTAssertEqual(moved, who); v.pick(on); XCTAssertNil(v.picked); XCTAssertTrue(v.grip.isEmpty)
        v.pick(on); v.look.pick = false; XCTAssertNil(v.picked, "the button lets go as well")
        // the master can be held beside tracks: above the tracks, below its line
        v.look.pick = true; let free = try XCTUnwrap(stride(from: 40.0, to: 600, by: 4).lazy.map { CGPoint(x: 160, y: $0) }.first { v.under($0) != nil }); XCTAssertEqual(v.under(CGPoint(x: free.x, y: free.y + 8)), 0); v.pick(CGPoint(x: free.x, y: free.y + 8)); XCTAssertEqual(v.picked, 0); XCTAssertFalse(v.grip.isEmpty); try keep("master-held"); v.look.pick = false
        play(kick) { t in let u = t.truncatingRemainder(dividingBy: 0.5), p = 2 * Double.pi * (50 * u + 6 * (1 - exp(-u * 40))); return 0.7 * exp(-u * 9) * sin(p) + 0.1 * exp(-u * 300) * sin(2 * .pi * 3000 * u) }
        play(bass) { t in (1...12).reduce(0) { $0 + 0.35 / Double($1) * sin(2 * .pi * 55 * Double($1) * t) } }; usleep(200_000); _ = v.picture()
        for i in v.layers.indices { v.layers[i].smooth = 0.33 }; try keep("tracks-smooth"); XCTAssertEqual(v.hides, o, "smooth curves meet where the others do")
        v.layers = []; try keep("wide"); v.look.smooth = 0.33; try keep("smooth"); v.look.smooth = 0; v.look.polar = true; try keep("polar"); v.look.scope = false; v.look.levelsWide = 200; try keep("polar-alone"); v.look = AnalyzerLook()
        // stopped: with Energy the overlap is still to be seen, without it there is no red over an empty picture
        let rate = a.strand.rate, none = [Float](repeating: 0, count: 480)
        func pause(_ seconds: Double) { for _ in 0..<Int(rate / 480 * seconds) { a.feed(rate: rate, none, none); for s in [kick, bass] { _ = s.take(none, none, fresh: false) } }; usleep(200_000) }
        pause(3.5)
        v.look.polar = true; v.layers = both; try keep("pause-energy"); let still = v.hides, first = v.picture()?.tiffRepresentation; XCTAssertFalse(still.isEmpty)
        pause(1); XCTAssertNotNil(first); XCTAssertEqual(v.picture()?.tiffRepresentation, first, "a second later it is the same picture"); XCTAssertEqual(v.hides, still); v.look.energy = false; v.look.hold = false; try keep("pause"); XCTAssertTrue(v.hides.isEmpty)
        v.look = AnalyzerLook(); XCTAssertEqual(a.levels.rms, [0, 0]); XCTAssertNotNil(a.levels.integrated)
        let l = AnalyzerList { _ in }, tint = { (t: SIMD4<Float>) in NSColor(red: CGFloat(t.x), green: CGFloat(t.y), blue: CGFloat(t.z), alpha: 1) }
        l.put([.init(number: 0, name: "Master", tint: .white, on: true, solo: false, offset: 0), .init(number: 1, name: "Kick", tint: tint(red), on: true, solo: false, offset: 0, smooth: 0.33, sides: .mid), .init(number: 2, name: "Bass with a rather long name", tint: tint(blue), on: false, solo: true, offset: -3)])
        l.levels { $0 == 0 ? a.levels : $0 == 1 ? kick.levels : bass.levels }; l.idle("Hidden  Bass by Kick 42–61 Hz", true)
        for (w, n) in [(1368.0, "list"), (560, "list-middle"), (444, "list-narrow")] {
            l.frame = CGRect(x: 0, y: 0, width: w, height: l.height); l.layoutSubtreeIfNeeded()
            let r = try XCTUnwrap(l.bitmapImageRepForCachingDisplay(in: l.bounds)); l.cacheDisplay(in: l.bounds, to: r)
            if let d = env["PLUGSHELF_PICTURE"] { try r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d + "/" + n + ".png")) }
        }
    }
    /// The buttons themselves, pressed as with the mouse.
    func testShowSoloAndSmoothInTheList() throws {
        guard AnalyzerRenderer() != nil else { throw XCTSkip("No graphics chip here") }
        let name = "plugshelf.test.\(getpid())", store = UserDefaults(suiteName: name)!, a = Analyzer(), w = AnalyzerWindow(store: store, engine: a, folder: FileManager.default.temporaryDirectory.appendingPathComponent(name)); defer { store.removePersistentDomain(forName: name) }
        a.tracks.set([.init(id: "a", name: "Kick", color: 0xFF3636, number: 1), .init(id: "b", name: "Bass", color: 0x5480E4, number: 2)])
        let box = try XCTUnwrap(w.make()); box.frame = CGRect(x: 0, y: 0, width: 1200, height: 600); box.layoutSubtreeIfNeeded()
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        let view = try XCTUnwrap(all(box).first { $0 is AnalyzerView } as? AnalyzerView)
        func press(_ l: String) throws { try XCTUnwrap(all(box).first { $0 is NSButton && $0.accessibilityLabel() == l } as? NSButton, l).performClick(nil) }
        func seen(_ master: Bool, _ l: [String], _ heard: Set<Int>, _ line: UInt = #line) { XCTAssertEqual(view.master, master, line: line); XCTAssertEqual(view.layers.map(\.name), l, line: line); XCTAssertEqual(a.tracks.on, heard, line: line) }
        seen(true, ["Kick", "Bass"], [1, 2])
        try press("Show Kick"); seen(true, ["Bass"], [2]); try press("Show the master"); seen(false, ["Bass"], [2])
        try press("Only Kick"); seen(false, ["Kick"], [1, 2]); try press("Only the master"); seen(true, ["Kick"], [1, 2])
        try press("Only the master"); try press("Only Kick"); seen(false, ["Bass"], [2])                  // as it was before
        try press("Only Bass"); try press("Show Kick"); seen(false, ["Bass"], [2])                         // a field ends the solo first
        try press("Show Kick"); try press("Show the master"); seen(true, ["Kick", "Bass"], [1, 2])
        // each line is as smooth as its own field says
        func field(_ l: String) throws -> AnalyzerList.Slide { try XCTUnwrap(all(box).first { $0.accessibilityLabel() == "Smoothing of " + l } as? AnalyzerList.Slide) }
        for _ in 0..<4 { _ = try field("Kick").accessibilityPerformIncrement() }; _ = try field("the master").accessibilityPerformIncrement()
        XCTAssertEqual(view.layers.map(\.smooth), [0.2, 0]); XCTAssertEqual(view.look.smooth, 0.05); XCTAssertEqual(try field("Kick").text, "Smooth 20 %")
        // and shows the side its own menu says; the buttons above are for all of them
        func choose(_ n: Int, _ s: String) throws { let m = w.channelMenu(n); m.performActionForItem(at: try XCTUnwrap(m.items.firstIndex { $0.title == s })) }
        func shows(_ l: String) throws -> String { try XCTUnwrap(all(box).first { $0.accessibilityLabel() == "Channel of " + l } as? NSButton).title }
        func lit(_ l: String) throws -> Bool { try XCTUnwrap(all(box).first { ($0 as? NSButton)?.title == l && $0.identifier != nil } as? AnalyzerWindow.Chip).on }
        XCTAssertEqual(w.channelMenu(1).items.map(\.title), ["Stereo", "Mid", "Side", "Left", "Right", "", "M/S", "L/R"]); XCTAssertTrue(try lit("Stereo"))
        try choose(1, "Mid"); XCTAssertEqual(view.layers.map(\.sides), [.mid, .both]); XCTAssertEqual(view.look.sides, .both); XCTAssertEqual(try shows("Kick"), "Mid"); XCTAssertEqual(try shows("Bass"), "Stereo"); XCTAssertFalse(try lit("Stereo"))
        try choose(0, "Side"); XCTAssertEqual(view.look.sides, .side); XCTAssertEqual(try shows("the master"), "Side"); XCTAssertEqual(view.layers.map(\.sides), [.mid, .both])
        try press("M/S"); XCTAssertEqual(view.look.sides, .ms); XCTAssertEqual(view.layers.map(\.sides), [.ms, .ms]); XCTAssertTrue(try lit("M/S")); try press("Stereo"); XCTAssertEqual(view.layers.map(\.sides), [.both, .both])
        XCTAssertEqual(AnalyzerWindow.heard(Array(1...10), hidden: [10], solo: [10]), [10, 1, 2, 3, 4, 5, 6, 7])
    }
    /// The marks lie on the curve as it is now; in a pause, or when that is chosen, on the average.
    /// Without its button nobody finds what a click can do, so it stays however narrow the view is, and nothing is cut off.
    func testPickIsAlwaysThere() throws {
        guard AnalyzerRenderer() != nil else { throw XCTSkip("No graphics chip here") }
        let own = "plugshelf.pick.\(getpid())", store = UserDefaults(suiteName: own)!; defer { store.removePersistentDomain(forName: own) }
        let w = AnalyzerWindow(store: store, engine: Analyzer(), folder: FileManager.default.temporaryDirectory.appendingPathComponent(own)), box = try XCTUnwrap(w.make()), host = NSView(frame: NSRect(x: 0, y: 0, width: 1300, height: 500)); host.addSubview(box)
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        box.translatesAutoresizingMaskIntoConstraints = true
        // 446 with the wide edge of the own window is as much room as 420 in the tab
        for x in [446.0, 480, 599, 601, 689, 691, 749, 751, 879, 881, 1019, 1021, 1100] {
            box.frame = NSRect(x: 0, y: 0, width: x, height: 400); w.windowDidResize(Notification(name: NSWindow.didResizeNotification)); box.layoutSubtreeIfNeeded()
            let chips = all(box).compactMap { $0 as? AnalyzerWindow.Chip }.filter { $0.superview is NSStackView && !$0.isHidden && !$0.title.isEmpty }
            XCTAssertTrue(chips.contains { $0.title == "Pick" }, "\(x)")
            for c in chips { XCTAssertGreaterThanOrEqual(c.frame.width, c.intrinsicContentSize.width - 0.5, "\(c.title) at \(x)"); XCTAssertLessThanOrEqual(c.convert(c.bounds, to: box).maxX, x, "\(c.title) at \(x)") }
        }
    }
    func testMarksFollowTheMoment() throws {
        guard let p = AnalyzerRenderer() else { throw XCTSkip("No graphics chip here") }
        let a = Analyzer(), v = AnalyzerView(a, p); v.setFrameSize(NSSize(width: 900, height: 400)); var at = 0
        func tone(_ hz: Double, _ level: Double, _ seconds: Double) { for _ in 0..<Int(seconds * 100) { let x = (0..<480).map { Float(level * sin(2 * .pi * hz * Double(at + $0) / 48000)) }; at += 480; a.feed(rate: 48000, x, x) }; usleep(150_000) }
        tone(300, 0.5, 2); tone(3000, 0.25, 3.5); _ = v.picture()
        XCTAssertEqual(v.marked.count, 1, "\(v.marked)"); XCTAssertEqual(v.marked[0].hz, 3000, accuracy: 15); XCTAssertEqual(v.marked[0].db, -12.04, accuracy: 0.3)
        // the height goes along at once, before another frequency is chosen
        tone(3000, 0.125, 1.2); v.rehearse(1) {}; XCTAssertEqual(v.marked[0].db, -18.06, accuracy: 0.3)
        v.look.peaksNow = false; _ = v.picture(); XCTAssertEqual(Set(v.marked.map { Int(($0.hz / 100).rounded()) }), [3, 30], "\(v.marked)")
        v.look.peaksNow = true; tone(100, 0, 3.6); _ = v.picture(); XCTAssertEqual(Set(v.marked.map { Int(($0.hz / 100).rounded()) }), [3, 30], "a pause shows the average")
        v.look.energy = false; _ = v.picture(); XCTAssertTrue(v.marked.isEmpty)
        // what is marked stays until something else stands out clearly more
        func hill(_ l: [(Int, Float)]) -> [Float] { (0..<FilterBank.count).map { i in l.reduce(-70) { max($0, $1.1 - Float(abs(i - $1.0)) * 0.5) } } }
        XCTAssertEqual(AnalyzerView.peaks(hill([(500, -20), (900, -21)]), 1, 80), [500]); XCTAssertEqual(AnalyzerView.peaks(hill([(500, -20), (900, -21)]), 1, 80, [900]), [900]); XCTAssertEqual(AnalyzerView.peaks(hill([(500, -10), (900, -62)]), 1, 80, [900]), [500])
    }
    /// Checked against what the terms mean: a steady tone is as high now, held and on average; middle and side are half of the sum and of the difference.
    func testLevelsOfTheCurves() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No graphics chip here") }
        func peak(_ l: Double, _ r: Double, _ p: Curves.Part) -> [Float] {
            let s = Strand(); s.begin(48000, .high)
            for k in 0..<300 { let w = (0..<480).map { sin(2 * .pi * 1000 * Double(k * 480 + $0) / 48000) }; _ = s.take(w.map { Float(l * $0) }, w.map { Float(r * $0) }, fresh: false) }
            usleep(200_000); return [s.curves.live(p), s.curves.hold(p), s.curves.energy(p)].map { Curves.db($0).max()! }
        }
        for (l, r, p, want) in [(0.5, 0.5, Curves.Part.all, -6.02), (0.5, 0.5, .middle, -6.02), (0.5, 0, .left, -6.02), (0.5, 0, .middle, -12.04), (0.5, 0, .side, -12.04), (0.5, -0.5, .side, -6.02), (0.5, 0.25, .right, -12.04)] {
            for v in peak(l, r, p) { XCTAssertEqual(Double(v), want, accuracy: 0.35, "\(l) \(r) \(p)") }
        }
        XCTAssertLessThan(peak(0.5, 0.5, .side).max()!, -80); XCTAssertLessThan(peak(0.5, -0.5, .middle).max()!, -80)
    }
    /// Left against right disappears in mono; that must not look like a sound that is only wide.
    func testWhatCancelsInMonoIsRed() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No graphics chip here") }
        func red(_ l: @escaping (Double) -> Double, _ r: @escaping (Double) -> Double) -> Float {
            let s = Strand(); s.begin(48000, .high)
            for k in 0..<200 { let t = (0..<480).map { Double(k * 480 + $0) / 48000 }; _ = s.take(t.map { Float(l($0)) }, t.map { Float(r($0)) }, fresh: false) }
            usleep(150_000); let v = s.curves.stage(AnalyzerView.rows, average: true), i = v.indices.max { v[$0].power < v[$1].power }!
            return AnalyzerView.warns(i, v[i].wide, v[i].against)
        }
        let a = { (t: Double) in 0.5 * sin(2 * .pi * 1000 * t) }, b = { (t: Double) in 0.5 * cos(2 * .pi * 1000 * t) }
        XCTAssertEqual(red(a, a), 0, "the same"); XCTAssertEqual(red(a, { _ in 0 }), 0, "only left"); XCTAssertEqual(red(a, b), 0, "wide, but it stays in mono")
        XCTAssertEqual(red(a, { -a($0) }), 1, "against each other"); XCTAssertEqual(red(a, { -0.5 * a($0) }), 1, "the quieter side against the other")
    }
    func testDirectionsOfThePolarMeter() {
        func at(_ l: Float, _ r: Float) -> (Int, Float) { var p = Polar(); p.take([SIMD2(l, r)], seconds: 0); let i = p.now.indices.max { p.now[$0] < p.now[$1] }!; return (i, p.now[i]) }
        let q = Polar.count / 4
        XCTAssertEqual(at(0.5, 0.5).0, 0); XCTAssertEqual(at(-0.5, -0.5).0, 0, "upside down it is the same place"); XCTAssertEqual(at(0.5, 0).0, q, "left"); XCTAssertEqual(at(0, 0.5).0, 3 * q, "right"); XCTAssertEqual(at(0.5, -0.5).0, 2 * q, "against each other")
        XCTAssertEqual(at(0.25, 0).1, 0.0625, "its power")
        var p = Polar(); p.take([SIMD2(1, 1)], seconds: 0); p.take([.zero], seconds: 0.3); XCTAssertEqual(p.now[0], exp(-1), accuracy: 0.001); XCTAssertEqual(p.top[0], 1)
        // nearly mono: the picture is narrow, although single samples lie everywhere
        var m = Polar(); m.take((0..<4000).map { let t = Float($0) / 4000 * 2 * .pi, a = 0.5 * sin(t * 7), b = 0.05 * sin(t * 11 + 1); return SIMD2(a + b, a - b) }, seconds: 0)
        let s = Polar.shape(m.now); XCTAssertGreaterThan(s[0], s[2 * q] + 0.25); XCTAssertGreaterThan(s[0], s[q] + 0.15)
        p.clear(); XCTAssertEqual(p.top.max(), 0)
    }
    func testSmoothingKeepsThePowerAndIsRound() {
        var x = [Float](repeating: 0, count: FilterBank.count); x[900] = 1
        let d = Curves.db(x, smooth: 1.0 / 3).map { pow(10, $0 / 10) }
        XCTAssertEqual(d.reduce(0, +), 1, accuracy: 0.01); XCTAssertEqual(d.indices.max { d[$0] < d[$1] }, 900); XCTAssertEqual(d[890], d[910], accuracy: 1e-4)
        XCTAssertGreaterThan(d[900], d[885]); XCTAssertGreaterThan(d[885], d[870]); XCTAssertGreaterThan(d[870], d[855])
        XCTAssertEqual(Curves.db([Float](repeating: 0.01, count: 1920), smooth: 1).map { abs($0 + 20) }.max()!, 0, accuracy: 0.01)
    }
    /// Against what the model is known to say: 1 kHz at 40 dB is one sone, ten dB more about twice as loud, and a sound the noise hides is nearly gone.
    func testMasking() {
        let n = Masking.parts.count, detail = FilterBank.Detail.high, none = [Float](repeating: 0, count: n)
        func level(_ f: (Double) -> Double?) -> [Float] { Masking.parts.map { hz in f(hz).map { db in
            // turned back into what the filters of the analyzer would show
            let x = [Float](repeating: Float(pow(10, (db - Masking.playback) / 10)) / 8, count: FilterBank.count), i = Masking.parts.firstIndex(of: hz)!
            return Masking.power(x, detail)[i] / Float(hz * log(2) / Double(FilterBank.perOctave) / detail.width(hz))
        } ?? 0 } }
        let near = Masking.parts.min { abs($0 - 1000) < abs($1 - 1000) }!
        func tone(_ db: Double) -> [Float] { level { $0 == near ? db : nil } }
        func sone(_ e: [Float]) -> Float { Masking.of([e, none], others: [[1], [0]]).loud[0].reduce(0, +) }          // half a step wide, and two ears
        for (db, s) in [(40.0, 1.0), (50, 2), (60, 4), (70, 8)] { XCTAssertEqual(Double(sone(tone(db))), s, accuracy: s * 0.12, "\(db) dB") }
        XCTAssertLessThan(sone(tone(0)), 0.02)
        let noise = level { _ in 55 }
        func left(_ db: Double) -> Float { let m = Masking.of([level { _ in db }, noise], others: [[1], [0]]); return 1 - m.lost[0].reduce(0, +) / m.loud[0].reduce(0, +) }
        XCTAssertLessThan(left(35), 0.05, "20 dB under a noise of the same kind"); XCTAssertGreaterThan(left(80), 0.9, "25 dB over it"); XCTAssertGreaterThan(left(60), left(55)); XCTAssertEqual(left(55), 0.3, accuracy: 0.2)
        // a low sound reaches further up than a high one down
        func tones(_ a: Double, _ b: Double) -> Float { let l = level { abs($0 / a - 1) < 0.015 ? 85 : nil }, h = level { abs($0 / b - 1) < 0.015 ? 50 : nil }, m = Masking.of([h, l], others: [[1], [0]]); return m.lost[0].reduce(0, +) / m.loud[0].reduce(0, +) }
        XCTAssertGreaterThan(tones(500, 800), tones(800, 500) + 0.2); XCTAssertLessThan(tones(100, 5000), 0.05)
        // hidden for a third of the time, and all the time
        let quiet = level { _ in 30 }; var m = Masked(); m.take([noise, none], [[1], [0]], 1); XCTAssertTrue(m.places.isEmpty)
        for k in 0..<240 { m.take([noise, k % 6 < 2 ? noise : none], [[1], [0]], 0.03) }; let some = m.rows[36].value
        for _ in 0..<240 { m.take([noise, noise], [[1], [0]], 0.03) }; XCTAssertGreaterThan(m.rows[36].value, some); XCTAssertGreaterThan(some, 0.05)
        for _ in 0..<240 { m.take([noise, quiet], [[1], [0]], 0.03) }; let p = m.places; XCTAssertFalse(p.isEmpty); XCTAssertTrue(p.allSatisfy { $0.who == 1 && $0.by == 0 })

    }
    func testAGroupDoesNotHideItsOwnTracks() {
        func one(_ id: String, _ above: [String]) -> AnalyzerLayer { AnalyzerLayer(number: 1, name: id, tint: .one, strand: Strand(), offset: 0, id: id, above: above) }
        XCTAssertEqual(Masking.others([one("group", []), one("drums", ["group"])]), [[], []])
        XCTAssertEqual(Masking.others([one("group", []), one("drums", ["group"]), one("bass", [])]), [[2], [2], [0]], "for the bass the drums count once, in their group")
    }
    func testSettingsOfAnOlderVersionStay() {
        let old = Data(#"{"sides":"ms","energy":false,"hold":true,"peaks":true,"rainbow":true,"stereo":true,"meters":true,"scope":true,"onTop":false,"autoClear":true,"detail":"ultra","slope":1.5,"fall":0.15,"smooth":0,"range":60,"reference":"Rock","source":"live"}"#.utf8)
        let l = AnalyzerLook.read(old)
        XCTAssertEqual(l.sides, .ms); XCTAssertEqual(l.detail, "ultra"); XCTAssertEqual(l.reference, "Rock"); XCTAssertFalse(l.onTop); XCTAssertEqual(l.target, -14); XCTAssertTrue(l.list)
        XCTAssertEqual(AnalyzerLook.read(nil), AnalyzerLook()); XCTAssertEqual(AnalyzerLook.read(Data("x".utf8)), AnalyzerLook())
    }
    func testSpreadOfTheLoudness() {
        let m = Loudness(rate: 48000), tone = { (g: Double) in (0..<4800).map { (i: Int) -> Float in Float(g * sin(2 * .pi * 1000 * Double(i) / 48000)) } }
        for _ in 0..<200 { let x = tone(0.1); m.feed(x, x) }; for _ in 0..<100 { let x = tone(0.4); m.feed(x, x) }
        // two loudnesses, two peaks: −20 LUFS twice as often as −8
        let s = m.spread(short: false); XCTAssertEqual(s.count, 600); XCTAssertEqual(s.firstIndex(of: s.max()!)!, 400, accuracy: 2)
        XCTAssertEqual(s[518...522].max()!, 0.5, accuracy: 0.1); XCTAssertEqual(s[460], 0, accuracy: 0.05)
        XCTAssertEqual(m.span!.upperBound, -8, accuracy: 0.3); XCTAssertEqual(m.span!.lowerBound, -20, accuracy: 0.3); XCTAssertEqual(m.range!, 12, accuracy: 0.4)
    }
    /// The curves keep their room; what does not fit gets narrower first and then goes.
    func testPanes() {
        var l = AnalyzerLook(); l.stereo = true; l.meters = true; l.loudness = true
        let sum = { (p: AnalyzerPanes, w: CGFloat) in p.plot + p.list.reduce(0) { $0 + $1.wide } + 6 * CGFloat(p.list.count + 2) }
        for w in stride(from: CGFloat(480), through: 2400, by: 60) {
            let p = AnalyzerPanes(w, 600, l); XCTAssertEqual(sum(p, w), w, accuracy: 0.01, "\(w)"); if !p.list.isEmpty { XCTAssertGreaterThanOrEqual(p.plot, 299.9) }
            for x in p.list { XCTAssertGreaterThanOrEqual(x.wide, AnalyzerPanes.least(x.pane) - 0.01) }
        }
        XCTAssertEqual(AnalyzerPanes(1400, 600, l).list.map(\.pane), [.stereo, .levels, .loud]); XCTAssertEqual(AnalyzerPanes(1400, 600, l).list.last!.wide, 270)
        let low = AnalyzerPanes(456, 590, l); XCTAssertTrue(low.below); XCTAssertEqual(low.list.map(\.pane), [.levels, .loud]); XCTAssertEqual(low.list.reduce(0) { $0 + $1.wide }, 456 - 18, accuracy: 0.01)
        XCTAssertTrue(AnalyzerPanes(456, 300, l).list.isEmpty)
        l.plot = false; let p = AnalyzerPanes(900, 600, l); XCTAssertEqual(p.plot, 0); XCTAssertEqual(p.list.reduce(0) { $0 + $1.wide }, 900 - 24, accuracy: 0.01)
        l.stereo = false; l.meters = false; l.corr = false; l.scope = false; l.loudness = false; XCTAssertGreaterThan(AnalyzerPanes(900, 600, l).plot, 800, "never nothing at all")
        // borders
        let d = AnalyzerLook(), size = CGSize(width: 1400, height: 600)
        XCTAssertEqual(AnalyzerView.moved(nil, .stereo, by: -40, in: size, d).stereoWide, 158); XCTAssertEqual(AnalyzerView.moved(nil, .stereo, by: 500, in: size, d).stereoWide, 80)
        let m = AnalyzerView.moved(.levels, .loud, by: 30, in: size, d); XCTAssertEqual(m.levelsWide, 178); XCTAssertEqual(m.loudWide, 240)
        XCTAssertEqual(AnalyzerPanes(1400, 600, AnalyzerView.moved(nil, .stereo, by: -5000, in: size, d)).plot, 300, accuracy: 0.01)
        XCTAssertEqual(AnalyzerView.standard(.levels, .loud, m), d)
    }
    /// The border between two parts, moved with the mouse; a double-click puts it back.
    func testDraggingABorder() throws {
        guard let painter = AnalyzerRenderer() else { throw XCTSkip("No graphics chip here") }
        let v = AnalyzerView(Analyzer(), painter), w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 600), styleMask: .borderless, backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false; w.contentView = v; v.setFrameSize(NSSize(width: 1400, height: 600))
        var saved: AnalyzerLook?; v.resized = { saved = $0; v.look = $0 }
        func mouse(_ k: NSEvent.EventType, _ x: CGFloat, _ clicks: Int = 1) { let e = NSEvent.mouseEvent(with: k, location: NSPoint(x: x, y: 300), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
            switch k { case .leftMouseDown: v.mouseDown(with: e); case .leftMouseDragged: v.mouseDragged(with: e); default: v.mouseUp(with: e) } }
        let gap = 1400 - 6 - 270 - 3.0
        mouse(.leftMouseDown, gap); mouse(.leftMouseDragged, gap - 20); mouse(.leftMouseDragged, gap - 50); XCTAssertNil(saved, "kept when the button is let go"); mouse(.leftMouseUp, gap - 50)
        // the levels beside it can give 32 points, then it stops
        XCTAssertEqual(saved?.loudWide ?? 0, 302, accuracy: 0.5); XCTAssertEqual(saved?.levelsWide ?? 0, 116, accuracy: 0.5)
        mouse(.leftMouseDown, 1400 - 6 - CGFloat(v.look.loudWide) - 3, 2); XCTAssertEqual(v.look.loudWide, 270); XCTAssertEqual(v.look.levelsWide, 148)
        // in the curves nothing is moved
        saved = nil; mouse(.leftMouseDown, 300); mouse(.leftMouseDragged, 340); mouse(.leftMouseUp, 340); XCTAssertNil(saved)
        for (_, k) in AnalyzerWindow.parts { v.look[keyPath: k] = false }; XCTAssertNotNil(v.picture(1)); for (_, k) in AnalyzerWindow.parts { v.look[keyPath: k] = true; XCTAssertNotNil(v.picture(1)); v.look[keyPath: k] = false }
        v.look.loudness = true; v.look.plot = false; v.setFrameSize(NSSize(width: 700, height: 600)); XCTAssertNotNil(v.picture(1))
    }
    /// What a second of music costs, in milliseconds of one core: measuring, and drawing it as on the screen. Only on request: PLUGSHELF_COST=8, for so many seconds of music.
    func testCost() throws {
        guard let long = ProcessInfo.processInfo.environment["PLUGSHELF_COST"].flatMap(Int.init), let painter = AnalyzerRenderer() else { throw XCTSkip("only on request") }
        // the time depends on the core and its clock; the number of instructions does not
        func used() -> (ms: Double, work: Double) {
            var r = rusage_info_v4(); _ = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
            var u = rusage(); getrusage(RUSAGE_SELF, &u)
            return (Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) * 1000 + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1000, Double(r.ri_instructions) / 1e6)
        }
        func say(_ what: String, _ a: (ms: Double, work: Double), _ b: (ms: Double, work: Double)) { print(String(format: "COST %@ %.1f ms, %.0f million instructions per second", what, (b.ms - a.ms) / Double(long), (b.work - a.work) / Double(long))); fflush(stdout) }
        let a = Analyzer(), v = AnalyzerView(a, painter); v.look.sides = .lr; if ProcessInfo.processInfo.environment["PLUGSHELF_ALL"] != nil { v.look.polar = true; v.look.smooth = 0.33 }; v.setFrameSize(NSSize(width: 1422, height: 590)); a.strand.begin(48000, .high)
        var g = SystemRandomNumberGenerator(), at = 0
        func sound(_ n: Int) -> ([Float], [Float]) { let r = (0..<n).map { i -> (Float, Float) in let t = Double(at + i) / 48000, s = 0.3 * sin(2 * .pi * 55 * t) * exp(-(t * 2).truncatingRemainder(dividingBy: 1) * 4); let x = Float(s), n1 = Float.random(in: -0.05...0.05, using: &g), n2 = Float.random(in: -0.05...0.05, using: &g); return (x + n1, x + n2) }; at += n; return (r.map(\.0), r.map(\.1)) }
        let parts = (0..<(long * 94)).map { _ in sound(512) }
        for p in parts.prefix(200) { _ = a.strand.take(p.0, p.1, fresh: false); usleep(2000) }
        var last = used(); for p in parts { _ = a.strand.take(p.0, p.1, fresh: false); usleep(1000) }; usleep(50_000)
        say("measuring", last, used())
        last = used(); v.rehearse(60 * long) { usleep(4000) }; say("drawing", last, used())
    }
    /// The numbers under the mouse, in the curves and in the stereo picture; words are kept whole, digits one by one.
    func testNumbersUnderTheMouse() throws {
        XCTAssertEqual(Letters.parts("−15.4 LUFS C♯2 +3"), ["−", "1", "5", ".", "4", " ", "LUFS", " ", "C♯", "2", " ", "+", "3"])
        guard let painter = AnalyzerRenderer() else { throw XCTSkip("No graphics chip here") }
        let l = painter.letters; var n = 0
        l.write(2) { XCTAssertGreaterThan(l.put("−15.4", CGPoint(x: 10, y: 10), .systemFont(ofSize: 11), SIMD4(1, 1, 1, 1)), 20); n = l.vertices.count }
        XCTAssertEqual(n, 30); let store = l.store; l.write(2) { l.put("−15.4", .zero, .systemFont(ofSize: 11), SIMD4(1, 1, 1, 1)) }; XCTAssertTrue(store === l.store)
        // more words than fit: a new store, and everything asked for last is there
        let abc = "abcdefghijklmnopqrstuvwxyz".map(String.init)
        for k in 0..<900 {
            let word: String = "WWWWWWWWWWWWWW" + abc[k % 26] + abc[k / 26 % 26] + abc[k / 676]
            l.write(2) { l.put(word, .zero, .systemFont(ofSize: 20), SIMD4(1, 1, 1, 1)) }; XCTAssertEqual(l.vertices.count, 6)
        }
        let a = Analyzer(), v = AnalyzerView(a, painter), w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 520), styleMask: .borderless, backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false; w.contentView = v; v.setFrameSize(NSSize(width: 1100, height: 520)); v.look.sides = .lr
        let x: [Float] = (0..<96000).map { (i: Int) -> Float in let p = 2 * Double.pi * 440 * Double(i) / 48000; return Float(0.2 * sin(p)) }
        a.feed(rate: 48000, x, x.map { $0 * 0.5 }); usleep(200_000)
        let left: [Float] = (0..<96000).map { (i: Int) -> Float in let t = 2 * Double.pi * Double(i) / 48000; return Float(0.2 * sin(70 * t) + 0.05 * sin(900 * t) + 0.04 * sin(4000 * t)) }
        let right: [Float] = (0..<96000).map { (i: Int) -> Float in let t = 2 * Double.pi * Double(i) / 48000; return Float(0.2 * cos(70 * t) + 0.05 * sin(900 * t) + 0.04 * cos(4000 * t)) }
        if let d = ProcessInfo.processInfo.environment["PLUGSHELF_PICTURE"] { let b = Analyzer(), u = AnalyzerView(b, painter); u.setFrameSize(NSSize(width: 1100, height: 520)); b.feed(rate: 48000, left, right); usleep(200_000); try u.picture()?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d + "/bass.png")) }
        let places: [(String, CGPoint)] = [("curves", CGPoint(x: 260, y: 300)), ("side", CGPoint(x: 604, y: 280))]
        for (k, at) in places {
            v.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: at, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
            let p = v.picture(); XCTAssertNotNil(p); XCTAssertGreaterThan(l.vertices.count, 200)
            if let d = ProcessInfo.processInfo.environment["PLUGSHELF_PICTURE"] { try p?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d + "/mouse-\(k).png")) }
        }
    }
    /// What cannot be a new peak is left out; that must never change the result.
    func testTruePeakLeavesOutNothing() {
        var g = SystemRandomNumberGenerator(), quick = TruePeak(), whole = TruePeak(), top: Float = 0, all: Float = 0
        XCTAssertGreaterThan(TruePeak.most, 1.5); XCTAssertLessThan(TruePeak.most, 5)
        for k in 0..<400 {
            let loud = Float.random(in: 0.01...1, using: &g), n = [1, 63, 64, 65, 512, 777][k % 6], x = (0..<n).map { i in loud * (k % 3 == 0 ? Float.random(in: -1...1, using: &g) : Float(sin(Double(i) * Double.random(in: 1.5...1.6, using: &g) + 0.7))) }
            top = max(top, quick.feed(x, above: top)); all = max(all, whole.feed(x))
            XCTAssertEqual(top, all, accuracy: 1e-6)
        }
    }
    /// Red in the stereo picture: a wide bass, and nothing else.
    func testOnlyAWideBassWarns() {
        let row = { (hz: Double) in Int(FilterBank.band(hz) / 1920 * Double(AnalyzerView.rows)) }
        XCTAssertEqual(AnalyzerView.warns(row(60), 0.05), 0, "in the middle"); XCTAssertEqual(AnalyzerView.warns(row(60), 0.6), 1)
        XCTAssertEqual(AnalyzerView.warns(row(140), 1), 0.5, accuracy: 0.1); XCTAssertEqual(AnalyzerView.warns(row(300), 1), 0); XCTAssertEqual(AnalyzerView.warns(row(8000), 1), 0)
    }
    func testWayAlongACurve() {
        var s = AnalyzerScale(); s.box = CGRect(x: 0, y: 0, width: AnalyzerScale.whole, height: 800); s.range = 80
        let flat = AnalyzerRenderer.way([Float](repeating: -40, count: 1920), s, 0); XCTAssertEqual(flat[0], 0); XCTAssertEqual(flat[1919], 1919, accuracy: 0.5)
        let step = AnalyzerRenderer.way((0..<1920).map { $0 < 900 ? -40 : -10 }, s, 0); XCTAssertEqual(step[900] - step[899], 300, accuracy: 0.5, "30 dB are 300 points")
        XCTAssertEqual(AnalyzerRenderer.way((0..<1920).map { $0 < 900 ? -90 : -200 }, s, 0)[1919], 1919, accuracy: 0.5, "what is below the picture has no length")
    }
    func testScaleOfTheLoudness() {
        var s = LoudScale.start(-14, "fit"); XCTAssertEqual(s, LoudScale(hi: -5, lo: -29))
        func one(_ v: Double) -> [Float] { var h = [Float](repeating: 0, count: 600); h[Int((v + 60) * 10)] = 1; return h }
        s.grow([one(-20)]); XCTAssertEqual(s, LoudScale(hi: -5, lo: -29)); s.grow([one(-3)]); XCTAssertEqual(s.hi, -2); s.grow([one(-40)]); XCTAssertEqual(s.lo, -41); s.grow([]); XCTAssertEqual(s, LoudScale(hi: -2, lo: -41))
        XCTAssertEqual(LoudScale.start(0, "whole"), LoudScale(hi: 0, lo: -60)); XCTAssertEqual(LoudScale.start(-9, "near"), LoudScale(hi: -3, lo: -21))
    }
    func testBalance() {
        let m = Loudness(rate: 48000), x = (0..<480).map { (i: Int) -> Float in Float(0.5 * sin(2 * .pi * 1000 * Double(i) / 48000)) }
        for _ in 0..<400 { m.feed(x, x.map { $0 * 0.5 }) }
        XCTAssertEqual(m.balance, -0.6, accuracy: 0.01); XCTAssertEqual(m.ways.side.x, -0.6, accuracy: 0.02); XCTAssertEqual(m.correlation, 1, accuracy: 0.001)
        XCTAssertEqual(20 * log10(m.tops[0]), -6.02, accuracy: 0.05); XCTAssertEqual(20 * log10(m.tops[1]), -12.04, accuracy: 0.05)
    }
    func testColoursOfTracksCanBeToldApart() {
        XCTAssertEqual(AnalyzerWindow.colours([0xFFFFFF, 0xFF3636])[1].greenComponent, CGFloat(0x36) / 255, accuracy: 0.001, "keeps the colour it has in Live")
        let c = AnalyzerWindow.colours([0xFF3636, 0xFF3A30, 0x101010, 0x5480E4, 0xFFFFFF])
        for i in c.indices { XCTAssertGreaterThan(max(c[i].redComponent, c[i].greenComponent, c[i].blueComponent), 0.75); XCTAssertGreaterThan(abs(c[i].redComponent - 0.85) + abs(c[i].greenComponent - 0.85) + abs(c[i].blueComponent - 0.85), 0.45, "like the master"); for k in 0..<i { XCTAssertGreaterThan(abs(c[i].redComponent - c[k].redComponent) + abs(c[i].greenComponent - c[k].greenComponent) + abs(c[i].blueComponent - c[k].blueComponent), 0.4) } }
    }

    /// For a program next to PlugShelf: the numbers are laid out like those of Song Analysis, where white noise is flat, and a tone is at its place.
    func testValuesForOthers() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No graphics chip here") }
        let a = Analyzer(), noise = (0..<48000 * 6).map { _ in Float.random(in: -0.3...0.3) }
        for i in stride(from: 0, to: noise.count, by: 512) { let x = Array(noise[i..<min(noise.count, i + 512)]); a.feed(rate: 48000, x, x) }
        let v = AnalyzerWindow.values(a.strand), c = try XCTUnwrap(v["average"] as? [Double]); XCTAssertEqual(c.count, 120)
        let mid = c[36..<112].reduce(0, +) / 76; for x in c[36..<112] { XCTAssertEqual(x, mid, accuracy: 2.5) }
        XCTAssertNotNil(v["integrated"])
        a.clear(); usleep(50_000)
        for i in 0..<400 { let x = (0..<512).map { Float(0.4 * sin(2 * .pi * 300 * Double(i * 512 + $0) / 48000)) }; a.feed(rate: 48000, x, x) }
        let t = try XCTUnwrap(AnalyzerWindow.values(a.strand)["average"] as? [Double]); XCTAssertEqual(t.firstIndex(of: t.max()!), Int(12 * log2(300.0 / 20)))
    }
}
