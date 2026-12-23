import XCTest
@testable import PlugShelf

/// Knobs of bands that are switched off get no macro.
final class AwakeBandsTests: XCTestCase {
    private func p(_ t: String, _ cur: Double = 0.5, steps: Int = 0, text: String = "") -> [String: Any] {
        ["title": t, "cur": NSNumber(value: cur), "steps": NSNumber(value: steps), "text": text]
    }
    private func left(_ ps: [[String: Any]]) -> [String] { RackBuilder.awake(ps).compactMap { $0["title"] as? String } }

    func testBandNamedFirst() {
        XCTAssertEqual(left([p("Band 1 Used", 0, steps: 1), p("Band 1 Gain"), p("Band 2 Used", 1, steps: 1), p("Band 2 Gain"), p("Band 10 Gain"), p("Output Level")]),
                       ["Band 2 Used", "Band 2 Gain", "Band 10 Gain", "Output Level"])
    }
    func testBandNamedLast() {
        XCTAssertEqual(left([p("EQ: Main Enable 1", 0, steps: 1), p("EQ: Main Gain 1"), p("EQ: Main Gain 2"), p("EQ: Global Amount")]), ["EQ: Main Gain 2", "EQ: Global Amount"])
    }
    func testStateText() {
        XCTAssertEqual(left([p("Band 1 State", 1, steps: 2, text: "Unused"), p("Band 1 Range"), p("Mix")]), ["Mix"])
        XCTAssertEqual(left([p("Band 1 State", 1, steps: 2, text: "Enabled"), p("Band 1 Range")]).count, 2)
    }
    func testOtherSwitchesStay() {
        let ps = [p("Limiter Active", 0, steps: 1), p("Limiter Threshold"), p("Band 1 Dynamics Enabled", 0, steps: 1), p("Band 1 Gain")]
        XCTAssertEqual(left(ps).count, 4)
    }

    func testSwitchedOutEQ() {
        func q(_ id: Int, _ t: String, _ cur: Double, _ steps: Int, _ text: String) -> [String: Any] {
            var x = p(t, cur, steps: steps, text: text); x["id"] = NSNumber(value: id); return x
        }
        let out = [q(1, "HF Gain", 0.5, 0, "0 dB"), q(2, "Line Gain", 0.5, 7, "0 dB"), q(3, "EQL", 0, 1, "Out")]
        let m = { (id: UInt32) in [RackWriter.Mapping(paramId: id, macro: 4, min: 0, max: 1)] }
        XCTAssertEqual(RackBuilder.sleeping(out, mapped: m(1)).map(\.macro), [4])
        XCTAssertTrue(RackBuilder.sleeping(out, mapped: m(2)).isEmpty)          // no EQ knob on a macro
        XCTAssertTrue(RackBuilder.sleeping([out[0], q(3, "EQL", 1, 1, "In")], mapped: m(1)).isEmpty)
    }

    func testBorrowedScale() {
        func k(_ cur: Double, _ labels: [String]) -> [String: Any] {
            ["title": "Mix", "cur": NSNumber(value: cur), "text": "5 %", "samples": labels.enumerated().map { [Double($0.offset) / 2, $0.element, 0.0] as [Any] }]
        }
        let still = k(0.25, ["5 %", "5 %", "5 %"]), good = k(0.25, ["0 %", "15 %", "100 %"])
        let got = RackBuilder.borrowScales([still], from: [good])
        XCTAssertEqual(RackBuilder.solve(got[0], value: 15, unit: "%") ?? -1, 0.5, accuracy: 0.001)
        XCTAssertNil(RackBuilder.solve(RackBuilder.borrowScales([still], from: [k(0.6, ["0 %", "15 %", "100 %"])])[0], value: 15, unit: "%"))   // another default: not the same unit
    }

    /// An empty band equalizer: the chain's tone knobs get bands of their own.
    func testOpensBands() {
        func q(_ id: Int, _ t: String, _ lo: Double, _ hi: Double, _ cur: Double, _ text: String = "") -> [String: Any] {
            ["id": NSNumber(value: id), "title": t, "pmin": NSNumber(value: lo), "pmax": NSNumber(value: hi), "cur": NSNumber(value: cur), "text": text]
        }
        let eq = (1...3).flatMap { n in [q(n * 10, "Band \(n) Used", 0, 1, n == 1 ? 1 : 0, n == 1 ? "Used" : "Unused"), q(n * 10 + 1, "Band \(n) Shape", 0, 9, 0), q(n * 10 + 2, "Band \(n) Frequency", 3.3219, 14.8727, 0.57), q(n * 10 + 3, "Band \(n) Gain", -30, 30, 0.5)] }
        let got = RackBuilder.openBands(eq, role: "eq", macros: ["HPF", "Presence", "High"], set: ["HPF": (80, "Hz"), "Presence": (-2, "dB"), "PresFreq": (2000, "Hz")])
        XCTAssertEqual(got.map(\.label), ["HPF", "Presence"])                     // band 1 is in use, two are free
        XCTAssertEqual(RackBuilder.pid(got[0].param), 22)                         // the filter's macro turns its frequency
        XCTAssertEqual(got[0].target, (log2(80) - log2(20)) / (log2(1000) - log2(20)), accuracy: 0.001)
        XCTAssertEqual(got[0].fixed.map(\.value), [1, 2])
        XCTAssertEqual(RackBuilder.pid(got[1].param), 33)
        XCTAssertEqual(got[1].target, 10.0 / 24, accuracy: 0.001)                 // −2 dB between −12 and +12
        XCTAssertEqual(got[1].fixed.last!.value, log2(2000), accuracy: 0.001)
        // Pro-MB: 0 Disabled, 1 Enabled, 2 Unused – the band has to be switched on
        let mb = [q(1, "Band 1 State", 0, 2, 1, "Unused"), q(2, "Band 1 Low Crossover", 4.9069, 14.8727, 0), q(3, "Band 1 High Crossover", 4.9069, 14.8727, 1), q(4, "Band 1 Range", -30, 30, 0.5)]
        let band = RackBuilder.openBands(mb, role: "multiband", macros: ["Depth"], set: ["Depth": (-3, "dB"), "BandLow": (200, "Hz"), "BandHigh": (500, "Hz")])
        XCTAssertEqual(band.first?.fixed.map(\.id), [1, 2, 3]); XCTAssertEqual(band.first?.fixed.first?.value, 1)
        XCTAssertEqual(band.first?.fixed.last?.value ?? 0, log2(500), accuracy: 0.001); XCTAssertEqual(band.first?.target ?? 0, 0.75, accuracy: 0.001)
        XCTAssertTrue(RackBuilder.openBands([q(1, "Low Gain", 0, 1, 0)], role: "eq", macros: ["Low"], set: [:]).isEmpty)
        XCTAssertTrue(RackBuilder.openBands(eq, role: "comp", macros: ["Thresh"], set: [:]).isEmpty)
    }

    /// Reverbs with separate levels: the effect is turned down, the dry signal comes back.
    func testSeparateLevels() {
        func q(_ id: Int, _ t: String, _ cur: Double, _ text: String, _ s: [String]) -> [String: Any] {
            ["id": NSNumber(value: id), "title": t, "pmin": NSNumber(value: 0), "pmax": NSNumber(value: 1), "cur": NSNumber(value: cur), "text": text,
             "samples": s.enumerated().map { [Double($0.offset) / Double(s.count - 1), $0.element, Double($0.offset) / Double(s.count - 1)] as [Any] }]
        }
        let scale = ["-60.0 dB", "-20.0 dB", "-6.0 dB", "0.0 dB", "6.0 dB"]
        let dry = q(1, "Level Dry", 0, "-inf.", scale), wet = q(2, "Level Stereo", 0.5, "-6.0 dB", scale)
        XCTAssertTrue(RackBuilder.isWetLevel(wet)); XCTAssertFalse(RackBuilder.isWetLevel(dry))
        XCTAssertEqual(RackBuilder.solveWet(wet, percent: 10) ?? -1, 0.25, accuracy: 0.001)
        XCTAssertEqual(RackBuilder.dryLevel([dry, wet], returns: false)?.value ?? -1, 0.75, accuracy: 0.001)
        XCTAssertEqual(RackBuilder.dryLevel([dry, wet], returns: true)?.value ?? -1, 0, accuracy: 0.001)
        XCTAssertNil(RackBuilder.dryLevel([wet], returns: false))
        XCTAssertEqual(RackBuilder.solveWet(q(3, "Volume A", 0.5, "5.0", ["0.0", "5.0", "10.0"]), percent: 20) ?? -1, 0.2, accuracy: 0.001)
        XCTAssertNil(RackBuilder.solve(q(4, "Decay", 1, "100%", ["0%", "50%", "100%"]), value: 1, unit: "s"))
        XCTAssertEqual(RackBuilder.solve(q(4, "Decay", 1, "100%", ["0%", "50%", "100%"]), value: 50, unit: "%") ?? -1, 0.5, accuracy: 0.001)
        XCTAssertEqual(RackBuilder.side("Volume A")?.base, "Volume"); XCTAssertNil(RackBuilder.side("Compare A"))
    }
}
