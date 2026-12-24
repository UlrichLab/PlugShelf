import XCTest
@testable import PlugShelf

final class ParallelTests: XCTestCase {
    private func dev(_ path: String, _ macro: Int, _ n: UInt8) -> RackWriter.Device {
        RackWriter.Device(cid: [UInt8](repeating: n, count: 16), processorState: "", controllerState: "", params: [.init(paramId: 1, macro: macro, min: 0, max: 1)], path: path)
    }
    private let macros = (0..<6).map { RackWriter.Macro(name: "M\($0)", value: Double($0)) }

    func testOnlyPathsMakeOneRackWithSeveralChains() throws {
        let doc = try XMLDocument(xmlString: RackWriter.xml(name: "T", annotation: "", devices: [dev("a", 0, 1), dev("a", 1, 2), dev("b", 2, 3)], macros: macros,
                                                            paths: [.init(id: "dry", name: "Dry", gain: 0, macro: 3), .init(id: "a", name: "A", gain: -10, macro: 4), .init(id: "b", name: "B", gain: 0, macro: 5)]))
        let b = "/Ableton/GroupDevicePreset/BranchPresets/AudioEffectBranchPreset"
        XCTAssertEqual(try doc.nodes(forXPath: "//GroupDevicePreset").count, 1)
        XCTAssertEqual(try doc.nodes(forXPath: "\(b)/Name/@Value").map(\.stringValue), ["Dry", "A", "B"])
        XCTAssertEqual(try (1...3).map { try doc.nodes(forXPath: "\(b)[\($0)]/DevicePresets/Vst3Preset").count }, [0, 2, 1])
        XCTAssertEqual(try doc.nodes(forXPath: "\(b)//Volume/KeyMidi/NoteOrController/@Value").map(\.stringValue), ["3", "4", "5"])
        XCTAssertEqual(Double(try doc.nodes(forXPath: "\(b)[2]//Volume/Manual/@Value").first!.stringValue!)!, 0.3162, accuracy: 0.001)
    }

    func testWhatStandsBeforeAndBehindStaysInLine() throws {
        let devices = AutoGain.wrap([dev("", 0, 1), dev("a", 1, 2), dev("b", 2, 3), dev(">", 3, 4)], macro: 5, on: true, link: 1)
        let doc = try XMLDocument(xmlString: RackWriter.xml(name: "T", annotation: "", devices: devices, macros: macros, paths: [.init(id: "a", name: "A", gain: 0, macro: 4), .init(id: "b", name: "B", gain: 0)]))
        let line = "/Ableton/GroupDevicePreset/BranchPresets/AudioEffectBranchPreset/DevicePresets/*"
        XCTAssertEqual(try doc.nodes(forXPath: line).map(\.name), ["Vst3Preset", "Vst3Preset", "GroupDevicePreset", "Vst3Preset", "Vst3Preset"])
        XCTAssertEqual(try doc.nodes(forXPath: "\(line)/@Id").map(\.stringValue), ["0", "1", "2", "3", "4"])
        // the inner rack's macros follow the outer ones, but only those it uses
        for i in 0..<16 { XCTAssertEqual(try doc.nodes(forXPath: "\(line)/Device/AudioEffectGroupDevice/MacroControls.\(i)/KeyMidi").count, [1, 2, 4].contains(i) ? 1 : 0, "\(i)") }
        XCTAssertEqual(try doc.nodes(forXPath: "/Ableton/GroupDevicePreset/Device/AudioEffectGroupDevice/*/KeyMidi").count, 0)
    }

    func testLevels() {
        XCTAssertEqual(RackWriter.Path(id: "a", name: "", gain: 6).position, 127, accuracy: 0.1)
        XCTAssertEqual(RackWriter.Path(id: "a", name: "", gain: -200).position, 0, accuracy: 0.1)
        XCTAssertEqual(RackWriter.Path(id: "a", name: "", gain: 0).level, 1, accuracy: 1e-9)
    }
}
