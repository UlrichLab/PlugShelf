import XCTest
@testable import PlugShelf

/// Racks from the User Library: what is read, what is offered, and what a copy with another device holds.
final class RackFileTests: XCTestCase {
    private func write(_ devices: String, version: String = "12.0_12402", macros: [Double] = [127, 0]) throws -> URL {
        let knobs = (0..<16).map { "<MacroControls.\($0)><LomId Value=\"0\"/><Manual Value=\"\($0 < macros.count ? macros[$0] : 0)\"/></MacroControls.\($0)>" }.joined()
        let names = (0..<16).map { "<MacroDisplayNames.\($0) Value=\"\($0 == 0 ? "Depth" : "Macro \($0 + 1)")\"/>" }.joined()
        let xml = "<Ableton MinorVersion=\"\(version)\"><GroupDevicePreset><Device><AudioEffectGroupDevice>\(version.hasPrefix("13") ? "<MacroControls>\(knobs)</MacroControls>" : knobs)\(names)<NumVisibleMacroControls Value=\"8\"/></AudioEffectGroupDevice></Device>"
            + "<BranchPresets><AudioEffectBranchPreset><Name Value=\"A\"/><DevicePresets>\(devices)</DevicePresets></AudioEffectBranchPreset></BranchPresets></GroupDevicePreset></Ableton>"
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".adg")
        try XCTUnwrap(RackWriter.gzip(Data(xml.utf8))).write(to: u)
        addTeardownBlock { try? FileManager.default.removeItem(at: u) }
        return u
    }
    private func knob(_ id: Int, _ name: String, _ value: Double, usual: Double, macro: Int? = nil) -> String {
        let key = macro.map { "<KeyMidi><IsNote Value=\"false\"/><Channel Value=\"16\"/><NoteOrController Value=\"\($0)\"/></KeyMidi>" } ?? ""
        return "<MxDFloatParameter Id=\"\(id)\"><Name Value=\"\(name)\"/><MinValue Value=\"0\"/><MaxValue Value=\"200\"/><Default Value=\"\(usual)\"/><IsStored Value=\"true\"/><Timeable><LomId Value=\"0\"/>\(key)<Manual Value=\"\(value)\"/><MidiControllerRange><Min Value=\"0\"/><Max Value=\"100\"/></MidiControllerRange></Timeable></MxDFloatParameter>"
    }
    private func max(_ knobs: String) -> String { "<AbletonDevicePreset Id=\"0\"><Device><MxDeviceAudioEffect><UserName Value=\"Blur\"/><ParameterList><ParameterList>\(knobs)</ParameterList></ParameterList></MxDeviceAudioEffect></Device></AbletonDevicePreset>" }

    func testChangedSettingsAreOfferedAndKeepTheirValue() throws {
        let u = try write(max(knob(0, "Size", 100, usual: 10, macro: 0) + knob(1, "Tilt", 50, usual: 0) + knob(2, "Rest", 5, usual: 5)))
        let f = try XCTUnwrap(RackFile(u)), before = try Data(contentsOf: u)
        XCTAssertEqual(f.devices.map(\.name), ["Blur"])
        let r = f.read(0, role: "", builder: RackBuilder(), library: nil)
        XCTAssertEqual(r.maps.map(\.title), ["Size"])
        XCTAssertEqual(r.changed.map(\.title), ["Tilt"])                    // on a macro, or as it comes: not offered
        let l = f.offers([0: r])
        XCTAssertEqual(l.map(\.macro), [1])
        f.put(l, builder: RackBuilder(), library: nil)
        let copy = u.deletingPathExtension().appendingPathExtension("copy.adg")
        try XCTUnwrap(f.data()).write(to: copy); defer { try? FileManager.default.removeItem(at: copy) }
        let g = try XCTUnwrap(RackFile(copy))
        XCTAssertEqual(g.macros[1].name, "Tilt")
        XCTAssertEqual(g.macros[1].value, 50 / 200 * 127, accuracy: 0.01)   // the knob stands where it stood
        XCTAssertEqual(g.devices[0].maps.map(\.macro), [0, 1])
        XCTAssertEqual(try Data(contentsOf: u), before)
    }
    func testNewerFormat() throws {
        let f = try XCTUnwrap(RackFile(try write(max(knob(0, "Size", 100, usual: 10, macro: 0)), version: "13.0_13014")))
        XCTAssertTrue(f.newer)
        XCTAssertEqual(f.macros.count, 16)
        XCTAssertEqual(f.devices[0].maps.count, 1)
    }
    func testNotARack() { XCTAssertNil(RackFile(URL(fileURLWithPath: "/etc/hosts"))) }
    func testSwapKeepsTheMacro() throws {
        let u = try write(max(knob(0, "Size", 100, usual: 10, macro: 0)))
        let f = try XCTUnwrap(RackFile(u))
        let new = RackWriter.Device(cid: [UInt8](repeating: 1, count: 16), processorState: "", controllerState: "", params: [.init(paramId: 7, macro: 0, min: 0, max: 1), .init(paramId: 8, macro: 1, min: 0, max: 1)], instrument: false, name: "")
        XCTAssertTrue(f.swap(0, for: (new, [.init(name: "EQ Low", value: 64), .init(name: "EQ Depth", value: 32)], "EQ", [])))
        XCTAssertEqual(f.macros[0].name, "Depth")                           // the same knob stays on its macro
        XCTAssertEqual(f.macros[0].value, 32)
        XCTAssertEqual(f.macros[1].name, "EQ Low")
        XCTAssertEqual(f.devices[0].node.name, "Vst3Preset")
    }
}

final class EQBandsTests: XCTestCase {
    /// A knob with evenly spaced labels between two values.
    private func k(_ id: Int, _ title: String, _ lo: Double, _ hi: Double, _ unit: String = "", log l: Bool = false, steps: Int = 0, text: String = "0") -> [String: Any] {
        let s = (0...100).map { i -> [Any] in let x = Double(i) / 100, v = l ? lo * pow(hi / lo, x) : lo + x * (hi - lo); return [x, String(format: "%.2f\(unit)", v), x] }
        return ["id": NSNumber(value: id), "title": title, "cur": NSNumber(value: 0.5), "steps": NSNumber(value: steps), "text": text, "pmin": NSNumber(value: 0), "pmax": NSNumber(value: 1), "flags": NSNumber(value: 1), "samples": s]
    }
    private lazy var console: [[String: Any]] = [k(1, "LF Gain", -15, 15, " dB"), k(2, "LF Freq", 40, 400, " Hz", log: true), k(3, "HMF Gain", -15, 15, " dB"), k(4, "HMF Freq", 0.6, 7, "", log: true), k(5, "HMF Q", 0.5, 3),
                                                 k(6, "SC Filter Freq", 20, 500, " Hz")]

    func testBandsByName() {
        XCTAssertEqual(RackBuilder.eqKnobs(console).map(\.key), ["lf", "hmf"])
        XCTAssertEqual(RackBuilder.hertz("1.20 k"), 1200)
        XCTAssertEqual(RackBuilder.hertz("100 CPS"), 100)
        XCTAssertEqual(RackBuilder.scale(console[3]).last?.hz ?? 0, 7000, accuracy: 1)          // 7 without a unit is 7 kHz
    }
    func testGainFrequencyAndWidthLand() {
        let t = RackBuilder.tunedBands(console, set: ["Presence": (3, "dB"), "PresFreq": (3000, "Hz"), "PresQ": (1.5, "")])
        XCTAssertEqual(t.knobs.map { RackBuilder.pid($0.param) }, [3])
        XCTAssertEqual(t.knobs[0].target ?? 0, 0.6, accuracy: 0.01)
        let f = Dictionary(uniqueKeysWithValues: t.knobs[0].fixed.map { ($0.id, $0.value) })
        XCTAssertEqual(f[4] ?? 0, log(3000 / 600) / log(7000 / 600), accuracy: 0.01)
        XCTAssertEqual(f[5] ?? 0, 0.4, accuracy: 0.01)
        XCTAssertEqual(t.notes, [])
    }
    func testWhatDoesNotFitIsSaid() {
        let t = RackBuilder.tunedBands(console, set: ["High": (2, "dB"), "HighFreq": (14000, "Hz")])
        XCTAssertTrue(t.knobs.isEmpty)
        XCTAssertEqual(t.blocked, ["High"])                                                     // not on another frequency
        XCTAssertEqual(t.notes, ["No band at 14 kHz: +2.0 dB left out"])
    }
    func testStartValues() {
        let s = RackBuilder.startValues([.init(shape: .bell, hz: 300, gain: -4, q: 2), .init(shape: .lowCut, hz: 30), .init(shape: .highShelf, hz: 9000, gain: 2)]).set
        XCTAssertEqual(s["Mud"]?.0, -4); XCTAssertEqual(s["MudFreq"]?.0, 300); XCTAssertEqual(s["MudQ"]?.0, 2)
        XCTAssertEqual(s["HPF"]?.0, 30); XCTAssertEqual(s["High"]?.0, 2); XCTAssertNil(s["Low"])
    }
}
