import XCTest
@testable import PlugShelf

final class MeasureTests: XCTestCase {
    private func sine(_ hz: Double, _ amp: Double, _ seconds: Double, rate: Double = 48000) -> [Float] {
        (0..<Int(seconds * rate)).map { Float(amp * sin(2 * .pi * hz * Double($0) / rate)) }
    }
    private struct Dice { var s: UInt64; mutating func next() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double(s % 2_000_001) / 1_000_000 - 1 } }
    private func noise(_ seconds: Double, seed: UInt64 = 7) -> [Float] { var d = Dice(s: seed &* 0x9E3779B97F4A7C15 | 1); return (0..<Int(seconds * 48000)).map { _ in Float(d.next() * 0.2) } }
    /// Paul Kellet's filter: white to pink within 0.05 dB.
    private func pink(_ x: [Float]) -> [Float] {
        var b = [Double](repeating: 0, count: 7)
        return x.map { v in
            let w = Double(v)
            b[0] = 0.99886 * b[0] + w * 0.0555179; b[1] = 0.99332 * b[1] + w * 0.0750759; b[2] = 0.96900 * b[2] + w * 0.1538520; b[3] = 0.86650 * b[3] + w * 0.3104856; b[4] = 0.55000 * b[4] + w * 0.5329522; b[5] = -0.7616 * b[5] - w * 0.0168980
            let o = b.reduce(0, +) + w * 0.5362; b[6] = w * 0.115926
            return Float(o * 0.2)
        }
    }
    private func at(_ curve: [Double], _ hz: Double) -> Double { let c = Int(log2(hz / 20) * 12); return curve[(c - 2)...(c + 2)].reduce(0, +) / 5 }

    /// EBU Tech 3341, case 1 and 2: a 1 kHz tone at −23 dBFS on both channels reads −23 LUFS, at −33 dBFS −33 LUFS.
    func testLoudnessAndPeak() {
        for (db, rate) in [(-23.0, 48000.0), (-33.0, 44100.0), (-23.0, 96000.0)] {
            let m = Measure(rate: rate), x = sine(1000, pow(10, db / 20), 6, rate: rate)
            // odd block sizes, as a sound card may deliver them
            var i = 0; while i < x.count { let e = min(x.count, i + 1237); m.feed(Array(x[i..<e]), Array(x[i..<e])); i = e }
            XCTAssertEqual(m.integrated, db, accuracy: 0.1); XCTAssertEqual(m.short, db, accuracy: 0.1)
            XCTAssertEqual(20 * log10(Double(m.peak)), db, accuracy: 0.05)
            XCTAssertEqual(m.shorts.count, 6); XCTAssertEqual(m.clips, 0)
        }
        // a quarter of the sample rate, 45° off: the samples miss the peak by 3 dB, the true peak does not
        let m = Measure(rate: 48000), x = (0..<48000).map { Float(0.5 * sin(.pi / 2 * Double($0) + .pi / 4)) }
        m.feed(x, x)
        XCTAssertEqual(20 * log10(Double(m.peak)), -6.02, accuracy: 0.2)      // EBU Tech 3341 allows +0.2
    }
    /// EBU Tech 3342, case 1: 20 s at −20 and 20 s at −30 LUFS give a range of 10 LU. The gate leaves silence out.
    func testRangeAndGate() {
        let m = Measure(rate: 48000), x = sine(1000, pow(10, -20 / 20), 20) + sine(1000, pow(10, -30 / 20), 20)
        m.feed(x, x)
        XCTAssertEqual(m.range!.high - m.range!.low, 10, accuracy: 1)
        let g = Measure(rate: 48000), y = sine(1000, 0.1, 5) + [Float](repeating: 0, count: 48000 * 10)
        g.feed(y, y)
        XCTAssertEqual(g.integrated, -20, accuracy: 0.2)
    }
    func testSlopes() {
        let w = Measure(rate: 48000), n = noise(20); w.feed(n, n)
        let p = Measure(rate: 48000), q = pink(n); p.feed(q, q)
        for (a, b) in [(60.0, 240.0), (240, 960), (960, 3840), (3840, 15360)] {
            XCTAssertEqual(at(w.average, b) - at(w.average, a), 0, accuracy: 1.2, "white \(a)")
            XCTAssertEqual(at(p.average, b) - at(p.average, a), -6.02, accuracy: 1.2, "pink \(a)")
        }
        XCTAssertTrue(w.resonances.isEmpty); XCTAssertTrue(p.resonances.isEmpty)
    }
    func testResonance() {
        let n = pink(noise(12)), ring = sine(437, 0.02, 12), m = Measure(rate: 48000)
        let x = zip(n, ring).map { $0 + $1 }
        m.feed(x, x)
        XCTAssertEqual(m.resonances.count, 1); XCTAssertEqual(m.resonances.first?.hz ?? 0, 437, accuracy: 6); XCTAssertGreaterThan(m.resonances.first?.share ?? 0, 0.9)
        // the same tone for a fifth of the time is a note, not a resonance
        let k = Measure(rate: 48000), y = n.enumerated().map { $0.offset / 48000 % 5 == 0 ? $0.element + ring[$0.offset] : $0.element }
        k.feed(y, y)
        XCTAssertTrue(k.resonances.isEmpty)
    }
    /// A melody has loud places too, but a place that is louder than all the notes around it is the resonance.
    func testResonanceBehindAMelody() {
        let notes: [Double] = [110, 123.5, 130.8, 146.8, 164.8, 174.6, 196, 220, 146.8, 123.5, 196, 164.8], rate = 48000.0
        func song(_ boost: Double) -> [Float] {
            var out = [Float]()
            for k in 0..<27 {
                let f = notes[(k * 5) % notes.count]
                let parts = (1...24).map { n -> (Double, Double) in let h = f * Double(n), o = log2(h / 1500); return (h, 0.12 / Double(n) * pow(10, boost * exp(-o * o / 0.0032) / 20)) }.filter { $0.0 < 12000 }
                for i in 0..<Int(rate / 3) { let t = Double(i) / rate; out.append(Float(parts.reduce(0) { $0 + $1.1 * sin(2 * .pi * $1.0 * t) })) }
            }
            return out
        }
        let plain = Measure(rate: rate), ringing = Measure(rate: rate), a = song(0), b = song(18)
        plain.feed(a, a); ringing.feed(b, b)
        XCTAssertEqual(ringing.resonances.first?.hz ?? 0, 1500, accuracy: 60)
        XCTAssertTrue(plain.resonances.allSatisfy { $0.db < 8 }, "\(plain.resonances)")
    }
    func testStage() {
        // 1 kHz in the middle, 100 Hz on the left, 5 kHz on the right
        let mid = sine(1000, 0.2, 3), low = sine(100, 0.2, 3), high = sine(5000, 0.2, 3), m = Measure(rate: 48000)
        m.feed(zip(mid, low).map(+), zip(mid, high).map(+))
        XCTAssertEqual(m.stage.seconds.count, 2, accuracy: 1)
        let f = Array(m.stage.seconds[1].utf8); XCTAssertEqual(f.count, Stage.bands * Stage.places)
        func loudest(_ hz: Double) -> (place: Int, db: Int) { let b = Int(log2(hz / 20) * 6), row = f[(b * 13)..<(b * 13 + 13)]; let t = row.max()!, at = row.firstIndex(of: t)! - b * 13
            // a tone at the border of two bands is in both
            let all = (b - 1...b + 1).reduce(0.0) { $0 + pow(10, Double(Int(f[$1 * 13 + at]) - 120) / 10) }; return (at, Int((10 * log10(all)).rounded())) }
        XCTAssertEqual(loudest(1000).place, 6); XCTAssertEqual(loudest(100).place, 0); XCTAssertEqual(loudest(5000).place, 12)
        // 0.2 is −17 dB on one channel, both together 3 dB more
        XCTAssertEqual(loudest(1000).db, -14, accuracy: 1); XCTAssertEqual(loudest(100).db, -17, accuracy: 1)
        XCTAssertEqual(m.stage.frames.last?.peak ?? 0, -8, accuracy: 1); XCTAssertLessThanOrEqual(m.stage.frames.count, 72)
        XCTAssertTrue(m.stage.since(0).allSatisfy { JSONSerialization.isValidJSONObject($0) })
    }
    func testStereoAndDirt() {
        let a = noise(3, seed: 3), b = noise(3, seed: 99), same = Measure(rate: 48000), apart = Measure(rate: 48000), anti = Measure(rate: 48000)
        same.feed(a, a); apart.feed(a, b); anti.feed(a, a.map { -$0 })
        XCTAssertEqual(same.result()["correlation"] as! Double, 1, accuracy: 0.01); XCTAssertEqual(apart.result()["correlation"] as! Double, 0, accuracy: 0.05); XCTAssertEqual(anti.result()["lowCorrelation"] as! Double, -1, accuracy: 0.01)
        // NaN, infinity, clipping, silence and nothing at all
        let d = Measure(rate: 44100); var x = [Float](repeating: 0, count: 44100 * 2); x[5] = .nan; x[9] = .infinity
        d.feed(x, x)
        XCTAssertEqual(d.integrated, -70); XCTAssertTrue(JSONSerialization.isValidJSONObject(d.result()))
        let c = Measure(rate: 48000), y = sine(200, 1.6, 2).map { max(-1, min(1, $0)) }; c.feed(y, y); XCTAssertGreaterThan(c.clips, 100)
        XCTAssertTrue(JSONSerialization.isValidJSONObject(Measure(rate: 48000).result()))
        d.feed([], [])
    }
    /// Four chords with bass and a kick: the key and the tempo, also when everything is tuned 30 cents too high.
    func testKeyAndTempo() {
        let rate = 44100.0
        func song(_ bpm: Double, _ up: Double, _ chords: [[Double]]) -> [Float] {
            let beat = 60 / bpm, n = Int(24 * beat * rate)
            var out = [Float](repeating: 0, count: n)
            for i in 0..<n {
                let t = Double(i) / rate, b = t / beat, chord = chords[Int(b / 4) % chords.count], here = b.truncatingRemainder(dividingBy: 1) * beat
                var v = 0.0
                for (k, m) in ([chord[0] - 24] + chord).enumerated() { let f = 440 * pow(2, (m + up - 69) / 12); for h in 1...3 { v += (k == 0 ? 0.12 : 0.05) / Double(h) * sin(2 * .pi * f * Double(h) * t) } }
                v += 0.5 * exp(-here * 18) * sin(2 * .pi * 55 * here)
                out[i] = Float(v)
            }
            return out
        }
        let am = [[57.0, 60, 64], [62, 65, 69], [64, 67, 71], [57, 60, 64]], g = [[67.0, 71, 74], [60, 64, 67], [62, 66, 69], [67, 71, 74]]
        for (bpm, up, chords, note, minor) in [(96.0, 0.0, am, 9, true), (124.0, 0.3, am, 9, true), (110.5, 0.0, g, 7, false)] {
            let m = Measure(rate: rate), x = song(bpm, up, chords)
            m.feed(x, x)
            XCTAssertEqual(m.tonal.key?.note, note); XCTAssertEqual(m.tonal.key?.minor, minor)
            XCTAssertEqual(m.tonal.tempo(true)?.bpm ?? 0, bpm, accuracy: 0.15)
            XCTAssertTrue(JSONSerialization.isValidJSONObject(m.result()))
        }
        let n = Measure(rate: rate), hiss = noise(12); n.feed(hiss, hiss)
        XCTAssertLessThan(n.tonal.key?.sure ?? 0, 0.5); XCTAssertLessThan(n.tonal.tempo(true)?.sure ?? 0, 0.5)
    }
    /// A tone that is 20 dB quieter half of the time has a spread of 20 dB, a steady one none.
    func testSpreadAndCorrelation() {
        let loud = sine(1000, 0.2, 2), soft = sine(1000, 0.02, 2), m = Measure(rate: 48000), x = (0..<5).flatMap { _ in loud + soft }, b = Int(log2(1000.0 / 20) * 12)
        m.feed(x, x.map { -$0 })
        XCTAssertEqual(m.spread.high[b] - m.spread.low[b], 20, accuracy: 1.5)
        XCTAssertEqual(m.correlations.last ?? 0, -1, accuracy: 0.01); XCTAssertEqual(m.stage.frames.last?.correlation ?? 0, -1, accuracy: 0.01)
        let s = Measure(rate: 48000), y = sine(1000, 0.2, 10); s.feed(y, y)
        XCTAssertLessThan(s.spread.high[b] - s.spread.low[b], 1.5)
    }
    func testSpeed() {
        let n = noise(30), m = Measure(rate: 48000), t = Date()
        m.feed(n, n)
        XCTAssertLessThan(Date().timeIntervalSince(t), 10)
    }
}
