import XCTest
@testable import PlugShelf

final class AutoGainTests: XCTestCase {
    private func device(_ inst: Bool = false) -> RackWriter.Device { RackWriter.Device(cid: [UInt8](repeating: 7, count: 16), processorState: "", controllerState: "", params: [], instrument: inst) }

    func testPairSitsAroundTheEffects() {
        let fx = AutoGain.wrap([device(), device()], macro: 8, on: true, link: 5)
        XCTAssertEqual(fx.map(\.cid), [AutoGain.cidIn, [UInt8](repeating: 7, count: 16), [UInt8](repeating: 7, count: 16), AutoGain.cidOut])
        XCTAssertEqual(fx.last?.params.first?.macro, 8)
        // the instrument stays first; Auto Gain compares what comes out of it
        let inst = AutoGain.wrap([device(true), device()], macro: 3, on: false, link: 5)
        XCTAssertTrue(inst[0].instrument)
        XCTAssertEqual(inst[1].cid, AutoGain.cidIn)
    }

    func testStateIsWhatThePluginReads() {
        XCTAssertEqual(AutoGain.state(link: 0x0102, on: true), "50534C56" + "01000000" + "02010000" + "0000803F" + "00000000" + "00000000")
        XCTAssertEqual(AutoGain.cidIn.count, 16)
    }

    func testOnlyWhereItMakesSense() {
        XCTAssertTrue(AutoGain.fits(roles: ["eq", "comp"], returns: false))
        XCTAssertFalse(AutoGain.fits(roles: ["reverb", "eq"], returns: true))
        XCTAssertFalse(AutoGain.fits(roles: ["inst"], returns: false))
        XCTAssertFalse(AutoGain.fits(roles: ["tune", "meter"], returns: false))
    }

    func testRackFileHoldsThePairAndItsSwitch() throws {
        let xml = RackWriter.xml(name: "T", annotation: "", devices: AutoGain.wrap([device()], macro: 0, on: false, link: 9), macros: [.init(name: AutoGain.macro, value: 0)])
        let doc = try XMLDocument(xmlString: xml)
        XCTAssertEqual(try doc.nodes(forXPath: "//DevicePresets/Vst3Preset").count, 3)
        XCTAssertEqual(try doc.nodes(forXPath: "//Vst3Preset[@Id='2']//ParameterId/@Value").first?.stringValue, "1")
        XCTAssertEqual(try doc.nodes(forXPath: "//Vst3Preset[@Id='2']/Uid/Fields.0/@Value").first?.stringValue, String(0x504C5547))
        XCTAssertEqual(try doc.nodes(forXPath: "//MacroDisplayNames.0/@Value").first?.stringValue, "Auto Gain")
    }

    /// Live 12 and 13 side by side: the one used last counts, also while it runs and only its "-wal" file is new.
    func testDatabaseOfTheLiveInUse() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("plugshelf-db-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func put(_ name: String, _ age: TimeInterval) throws {
            let u = dir.appendingPathComponent(name)
            try Data().write(to: u)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: u.path)
        }
        try put("Live-plugins-1.db", 5000); try put("Live-plugins-2.db", 1000)
        XCTAssertEqual(LiveDB.newestDatabase(in: dir)?.lastPathComponent, "Live-plugins-2.db")
        try put("Live-plugins-1.db-wal", 10)
        XCTAssertEqual(LiveDB.newestDatabase(in: dir)?.lastPathComponent, "Live-plugins-1.db")
    }
}
