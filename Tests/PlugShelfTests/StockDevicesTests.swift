import XCTest
@testable import PlugShelf

final class StockDevicesTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipIf(StockDevices.coreLibrary() == nil, "Ableton Live is not installed")
    }

    /// Every device in the table loads from the installed Live, and every path in the table exists in it.
    func testEveryDeviceAndKnobExists() throws {
        for (name, spec) in StockDevices.specs {
            let u = try XCTUnwrap(StockDevices.Unit(name: name, set: [:], raw: [:], base: nil, title: "", wet: false), name)
            for k in spec.knobs { XCTAssertNotNil(u.value(k.path), "\(name): \(k.path)") }
            for (p, _) in spec.neutral { XCTAssertNotNil(u.value(p), "\(name): \(p)") }
            XCTAssertGreaterThanOrEqual(u.knobs.count, 2, name)
            for i in u.knobs.indices { XCTAssert((0...1).contains(u.position(i)), "\(name) \(u.knobs[i].label)") }
        }
    }

    func testMacroMappingIsWrittenBeforeTheValue() throws {
        let u = try XCTUnwrap(StockDevices.Unit(name: "Compressor", set: ["Thresh": (-20, "dB"), "Ratio": (4, "")], raw: [:], base: nil, title: "Test", wet: false))
        XCTAssertEqual(Double(u.value("Threshold")!)!, 0.1, accuracy: 1e-6)
        let xml = u.xml(index: 0, macros: [0: 5])
        let doc = try XMLDocument(xmlString: xml)
        let th = try XCTUnwrap(doc.nodes(forXPath: "//Compressor2/Threshold").first as? XMLElement)
        XCTAssertEqual(th.children?.compactMap(\.name).prefix(4), ["LomId", "KeyMidi", "Manual", "MidiControllerRange"])
        XCTAssertEqual(try th.nodes(forXPath: "KeyMidi/NoteOrController/@Value").first?.stringValue, "5")
        XCTAssertEqual(try doc.nodes(forXPath: "//KeyMidi").count, 1)
    }

    /// Macro positions Live itself saved (measured in its Core Library): value ↔ position.
    func testCurvesMatchLive() {
        func pos(_ c: StockDevices.Curve, _ lo: Double, _ hi: Double, _ v: Double) -> Double { (c.norm(v) - c.norm(lo)) / (c.norm(hi) - c.norm(lo)) * 127 }
        XCTAssertEqual(pos(.inverse, 2, 12, 3.00591755), 51, accuracy: 0.5)
        XCTAssertEqual(pos(.pow(3.33, 0.1, 15), 0.1, 15, 1.13414907), 57, accuracy: 0.5)
        XCTAssertEqual(pos(.pow(2, 0, 4), 0, 1.75, 1.26999998), 108.19, accuracy: 0.5)
        XCTAssertEqual(pos(.pow(3.33, 20, 40000), 20, 40000, 20030.457), 103.19, accuracy: 0.5)
        XCTAssertEqual(pos(.fader, 1, 0.04341599718, 0.3394485712), 51, accuracy: 1.5)
        XCTAssertEqual(pos(.fader, 1, 0.1, 0.1), 127, accuracy: 0.1)
        // -50…0 dB at -15 dB, and 0…-40 dB at -13.53 dB
        XCTAssertEqual(pos(.fader, 0.0031622777, 1, 0.1778279), 0.5056 * 127, accuracy: 0.5)
        XCTAssertEqual(pos(.fader, 1, 0.01, 0.21061), 0.4882 * 127, accuracy: 0.5)
    }
}
