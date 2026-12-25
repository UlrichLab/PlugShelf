import Metal
import XCTest
@testable import PlugShelf

final class FilterBankTests: XCTestCase {
    private func run(_ rate: Double, _ detail: FilterBank.Detail, _ seconds: Double, chunk: Int = 640, clearAt: Double = 0, _ f: (Double) -> (Double, Double)) throws -> Curves {
        guard let b = FilterBank(rate: rate, detail: detail) else { throw XCTSkip("No graphics chip here") }
        let c = Curves(), n = Int(seconds * rate)
        var i = 0, cleared = false, last: (any NSObjectProtocol)?
        while i < n {
            let m = min(chunk, n - i)
            var x = [Float](repeating: 0, count: 2 * m)
            for k in 0..<m { let v = f(Double(i + k) / rate); x[2 * k] = Float(v.0); x[2 * k + 1] = Float(v.1) }
            if !cleared && Double(i) / rate >= clearAt { (last as? any MTLCommandBuffer)?.waitUntilCompleted(); c.clear(); cleared = true }
            last = b.feed(x, m) { o, k in c.take(o, seconds: Double(k) / rate, count: true) }
            i += m
        }
        let e = DispatchSemaphore(value: 0); b.feed([0, 0], 1) { _, _ in e.signal() }; e.wait()
        return c
    }
    private func top(_ db: [Float], near hz: Double, octaves: Double = 0.5) -> (hz: Double, db: Double) {
        let c = Int(FilterBank.band(hz)), w = Int(octaves * 192), r = max(0, c - w)...min(1919, c + w), i = r.max { db[$0] < db[$1] }!
        return (FilterBank.hz(Double(i)), Double(db[i]))
    }
    private func tone(_ hz: Double, _ t: Double, _ db: Double = 0) -> Double { pow(10, db / 20) * sin(2 * .pi * hz * t) }

    func testToneStandsAtItsPlaceWithItsLevel() throws {
        for (rate, detail) in [(44100.0, FilterBank.Detail.high), (48000, .ultra), (96000, .fast)] {
            let c = try run(rate, detail, 4, clearAt: 2) { t in let v = self.tone(41.2, t, -12) + self.tone(1000, t, -20) + self.tone(12345, t, -30); return (v, v) }
            for curve in [c.energy(.all), c.hold(.all), c.live(.middle)] {
                let d = Curves.db(curve)
                for (hz, db) in [(41.2, -12.0), (1000, -20), (12345, -30)] {
                    let p = top(d, near: hz)
                    XCTAssertEqual(p.db, db, accuracy: 0.15, "\(hz) Hz at \(rate) \(detail)")
                    XCTAssertEqual(log2(p.hz / hz) * 1200, 0, accuracy: 4, "\(hz) Hz at \(rate) \(detail): cents")
                }
            }
            XCTAssertLessThan(Curves.db(c.energy(.side)).max()!, -100)
            XCTAssertLessThan(top(Curves.db(c.energy(.all)), near: 200, octaves: 0.3).db, -85, "nothing where nothing sounds")
        }
    }
    func testWidthOfAFilterIsWhatItSays() throws {
        for d in FilterBank.Detail.allCases {
            let c = Curves.db(try run(48000, d, 4, clearAt: 2) { t in let v = self.tone(1000, t); return (v, v) }.energy(.all))
            let inside = c.indices.filter { c[$0] > -3.01 }, w = FilterBank.hz(Double(inside.last!)) - FilterBank.hz(Double(inside.first!))
            XCTAssertEqual(w, d.width(1000), accuracy: 8, "\(d)")
        }
    }
    func testTwoBassNotesAHalfToneApartAreTwoPeaks() throws {
        let c = Curves.db(try run(48000, .ultra, 8, clearAt: 4) { t in let v = self.tone(49, t, -10) + self.tone(51.91, t, -10); return (v, v) }.energy(.all))
        let a = Int(FilterBank.band(49)), b = Int(FilterBank.band(51.91)), between = c[a...b].min()!
        XCTAssertLessThan(between, min(c[a], c[b]) - 2)
    }
    func testHighSoundsAnswerAtOnce() throws {
        // 5 ms after the start of a tone at 5 kHz it must be there; an FFT of 16384 samples is still waiting for its window
        let c = Curves.db(try run(48000, .high, 0.005, chunk: 48) { t in let v = self.tone(5000, t); return (v, v) }.live(.all))
        XCTAssertGreaterThan(top(c, near: 5000, octaves: 0.05).db, -4)
    }
    func testSidesAndStage() throws {
        let c = try run(48000, .high, 3, clearAt: 1) { t in (self.tone(100, t, -10) + self.tone(1000, t, -10) + self.tone(5000, t, -10), self.tone(100, t, -10) - self.tone(5000, t, -10)) }
        XCTAssertEqual(top(Curves.db(c.energy(.left)), near: 1000).db, -10, accuracy: 0.2)
        XCTAssertLessThan(top(Curves.db(c.energy(.right)), near: 1000, octaves: 0.05).db, -60)
        XCTAssertEqual(top(Curves.db(c.energy(.side)), near: 5000).db, -10, accuracy: 0.2)
        XCTAssertEqual(top(Curves.db(c.energy(.middle)), near: 100).db, -10, accuracy: 0.2)
        for average in [true, false] {
            let s = c.stage(60, average: average), row = { (hz: Double) in s[Int(FilterBank.band(hz)) / 32] }
            XCTAssertEqual(row(100).at, 0, accuracy: 0.02); XCTAssertLessThan(row(100).wide, 0.03)
            XCTAssertLessThan(row(1000).at, -0.97)
            XCTAssertGreaterThan(row(5000).wide, 0.95)
        }
    }
    func testPinkNoiseIsLevelAndStaysExactForLong() throws {
        // chunks of changing length, as sound cards deliver them; Paul Kellet's filter makes the noise
        var g = SystemRandomNumberGenerator(), b = [Double](repeating: 0, count: 7)
        let c = try run(48000, .high, 30, chunk: 1001) { _ in
            let w = Double.random(in: -1...1, using: &g)
            b[0] = 0.99886 * b[0] + w * 0.0555179; b[1] = 0.99332 * b[1] + w * 0.0750759; b[2] = 0.96900 * b[2] + w * 0.1538520; b[3] = 0.86650 * b[3] + w * 0.3104856
            b[4] = 0.55000 * b[4] + w * 0.5329522; b[5] = -0.7616 * b[5] - w * 0.0168980
            let v = (b[0] + b[1] + b[2] + b[3] + b[4] + b[5] + b[6] + w * 0.5362) * 0.1; b[6] = w * 0.115926
            return (v, v)
        }
        let d = Curves.db(c.energy(.all), smooth: 1), at = { (hz: Double) in Double(d[Int(FilterBank.band(hz))]) }
        for hz in [300.0, 1000, 3000, 9000] { XCTAssertEqual(at(hz), at(1000), accuracy: 1.2, "\(hz)") }
    }
    func testLoudnessCountsLikeTheSongMeasurement() {
        let rate = 48000.0, a = Loudness(rate: rate), m = Measure(rate: rate)
        for s in 0..<40 {
            let g = [0.05, 0.3, 0.12, 0.5][s / 10]
            let l = (0..<48000).map { Float(g * (sin(2 * .pi * 997 * Double($0) / rate) + 0.4 * sin(2 * .pi * 90 * Double($0) / rate))) }, r = l.map { $0 * 0.7 }
            a.feed(l, r); m.feed(l, r)
        }
        XCTAssertEqual(a.integrated!, m.integrated, accuracy: 0.05)
        XCTAssertEqual(a.short, m.short, accuracy: 0.01); XCTAssertEqual(a.momentary, m.momentary, accuracy: 0.01)
        XCTAssertEqual(a.range!, m.range!.high - m.range!.low, accuracy: 0.2)
        XCTAssertEqual(a.truePeak, m.peak, accuracy: 0.001)
        XCTAssertEqual(a.correlation, 1, accuracy: 0.001)
        a.clear(); XCTAssertNil(a.integrated)
    }
    /// How long the chip works for a second of sound; the analyzer is meant to run all day.
    func testCostsLittle() throws {
        guard let b = FilterBank(rate: 48000, detail: .ultra) else { throw XCTSkip("No graphics chip here") }
        let x = (0..<1280).map { _ in Float.random(in: -0.5...0.5) }; var gpu = 0.0, all: [any MTLCommandBuffer] = []
        for _ in 0..<150 { if let c = b.feed(x, 640, { _, _ in }) { all.append(c) }; usleep(3000) }
        all.last?.waitUntilCompleted(); for c in all { gpu += c.gpuEndTime - c.gpuStartTime }
        print("GPU per second of sound:", gpu / 2 * 1000, "ms")
        XCTAssertLessThan(gpu / 2, 0.5)
    }
}
