import AppKit
import AVFoundation
import Metal
import XCTest
@testable import PlugShelf

final class AnalyzerTests: XCTestCase {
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
    }
}
