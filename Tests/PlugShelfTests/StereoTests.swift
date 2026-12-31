import XCTest
import Metal
@testable import PlugShelf

/// The correlation meter and the stereo picture against signals whose correlation is known beforehand.
final class StereoTests: XCTestCase {
    /// Two noises that share as much as `r` says: −1 against each other, 0 nothing in common, 1 the same.
    static func noise(_ r: Double, _ n: Int, seed: UInt64 = 7) -> ([Float], [Float]) {
        var x = seed
        func one() -> Double { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Double(x >> 11) / Double(1 << 53) * 2 - 1 }
        var l = [Float](), q = [Float](); l.reserveCapacity(n); q.reserveCapacity(n)
        for _ in 0..<n { let a = one(), b = one(); l.append(Float(0.3 * a)); q.append(Float(0.3 * (r * a + (1 - r * r).squareRoot() * b))) }
        return (l, q)
    }
    func testCorrelationIsWhatTheSignalHas() {
        for r in [-1.0, -0.7, -0.3, 0, 0.3, 0.7, 1] {
            for quiet in [Float(1), 0.1] {
                let m = Loudness(rate: 48000), (a, b) = Self.noise(r, 48000 * 3)
                for k in 0..<300 { m.feed(Array(a[k * 480..<(k + 1) * 480]), b[k * 480..<(k + 1) * 480].map { $0 * quiet }) }
                XCTAssertEqual(m.correlation, r, accuracy: 0.03, "\(r), right side times \(quiet)")
            }
        }
    }
    /// Wide is no fault: on average only what works against each other may be red, above the bass, where width is welcome.
    func testOnlyWhatCancelsIsRed() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No graphics chip here") }
        for (r, bad) in [(-0.7, true), (-0.5, true), (0.0, false), (0.3, false), (1.0, false)] {
            let s = Strand(); s.begin(48000, .high); let (a, b) = Self.noise(r, 48000 * 4)
            for k in 0..<400 { _ = s.take(Array(a[k * 480..<(k + 1) * 480]), Array(b[k * 480..<(k + 1) * 480]), fresh: false) }
            usleep(200_000)
            let v = s.curves.stage(AnalyzerView.rows, average: true), high = v.indices.filter { AnalyzerView.bass[$0] == 0 }, p = high.reduce(Float(0)) { $0 + v[$1].power }
            let red = high.reduce(Float(0)) { $0 + AnalyzerView.warns($1, v[$1].wide, v[$1].against) * v[$1].power } / p
            if bad { XCTAssertGreaterThan(red, 0.95, "\(r)") } else { XCTAssertLessThan(red, 0.02, "\(r)") }
        }
    }
    func testEveryPartIsExplained() {
        XCTAssertEqual(AnalyzerHelp.pages.map(\.name).filter { $0 != "3D view" }, AnalyzerWindow.parts.map(\.0))
        if let to = ProcessInfo.processInfo.environment["PLUGSHELF_PICTURES"] {
            for (i, p) in AnalyzerHelp.pages.enumerated() {
                let h = AnalyzerHelp(), w = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false); w.appearance = NSAppearance(named: .darkAqua); w.contentViewController = h; w.setContentSize(h.preferredContentSize); w.backgroundColor = NSColor(white: 0.16, alpha: 1)
                h.view.subviews[0].subviews.compactMap { $0 as? NSButton }.first { $0.title == p.name }?.performClick(nil); h.view.layoutSubtreeIfNeeded()
                h.view.wantsLayer = true; h.view.layer?.backgroundColor = NSColor(white: 0.16, alpha: 1).cgColor
                let b = h.view.bitmapImageRepForCachingDisplay(in: h.view.bounds)!; h.view.cacheDisplay(in: h.view.bounds, to: b); try? b.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: to + "/help\(i).png"))
            }
        }
    }
    /// The button is the last one on the right, and to be seen however narrow the window is.
    func testInfoIsAlwaysAtTheRight() throws {
        guard AnalyzerRenderer() != nil else { throw XCTSkip("No graphics chip here") }
        let own = "plugshelf.info.\(getpid())", store = UserDefaults(suiteName: own)!; defer { store.removePersistentDomain(forName: own) }
        let w = AnalyzerWindow(store: store, engine: Analyzer(), folder: FileManager.default.temporaryDirectory.appendingPathComponent(own)), box = try XCTUnwrap(w.make())
        let bar = try XCTUnwrap(box.subviews.first { $0 is NSStackView } as? NSStackView), info = try XCTUnwrap(bar.arrangedSubviews.last)
        XCTAssertEqual(info.accessibilityLabel(), "How to read the analyzer")
        for wide in [1400.0, 1060, 840, 680, 600, 480, 446, 420, 356] {
            box.frame = CGRect(x: 0, y: 0, width: wide, height: 470); w.fit(); box.layoutSubtreeIfNeeded()
            XCTAssertLessThanOrEqual(info.convert(info.bounds, to: box).maxX, wide, "\(wide)"); XCTAssertGreaterThan(info.convert(info.bounds, to: box).maxX, wide - 8, "\(wide)")
            let there = bar.arrangedSubviews.filter { !$0.isHidden }.compactMap { ($0 as? NSButton)?.title } + w.moreMenu().items.map(\.title)
            for t in ["Energy", "Hold", "Pick", "3D"] { XCTAssertEqual(there.filter { $0 == t }.count, 1, "\(t) \(wide)") }
            if let to = ProcessInfo.processInfo.environment["PLUGSHELF_PICTURES"] { let b = bar.bitmapImageRepForCachingDisplay(in: bar.bounds)!; bar.cacheDisplay(in: bar.bounds, to: b); try b.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: to + "/bar\(Int(wide)).png")) }
        }
    }
}
