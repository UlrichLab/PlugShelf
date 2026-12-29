import XCTest
@testable import PlugShelf

final class MaxDevicesTests: XCTestCase {
    private func device(_ type: String, _ boxes: [[String: Any]]) throws -> Data {
        let json = try JSONSerialization.data(withJSONObject: ["patcher": ["openinpresentation": 1, "devicewidth": 200, "boxes": boxes.map { ["box": $0] }]]) + [0]
        let n = UInt32(json.count)
        return Data("ampf".utf8) + [4, 0, 0, 0] + Data(type.utf8) + Data("meta".utf8) + [4, 0, 0, 0, 0, 0, 0, 0] + Data("ptch".utf8) + (0..<4).map { UInt8(n >> (8 * $0) & 255) } + json
    }

    func testFaceIsDrawnFromTheLayout() throws {
        let b = (0..<3).map { ["maxclass": "comment", "presentation": 1, "presentation_rect": [10 * $0, 5, 60, 18], "text": "A<\($0)"] as [String: Any] }
        let hidden: [String: Any] = ["maxclass": "comment", "presentation_rect": [0, 0, 60, 18], "text": "wiring"]
        let svg = String(decoding: try XCTUnwrap(MaxFace.svg(device("aaaa", b + [hidden]))), as: UTF8.self)
        XCTAssertNoThrow(try XMLDocument(xmlString: svg))
        XCTAssert(svg.contains("A&lt;1"))
        XCTAssertFalse(svg.contains("wiring"))
        XCTAssertNil(MaxFace.svg(try device("aaaa", [])))
        for n in [0, 20, 60] { XCTAssertNil(MaxFace.svg(try device("aaaa", b).prefix(n))) }
    }

    func testNewestVersionCountsAndIsFoundByAFolderOfItsOwn() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for (dir, type, age) in [("Set/1.0 Devices/Effects", "aaaa", 900.0), ("Set/2.0 Devices/Effects", "aaaa", 100), ("Tools", "natt", 0)] {
            let d = root.appendingPathComponent(dir), f = d.appendingPathComponent(type == "natt" ? "Tool.amxd" : "Blur.amxd")
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            try device(type, []).write(to: f)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: f.path)
        }
        let all = MaxDevices.list(library: root, packs: nil)
        XCTAssertEqual(all.map(\.name), ["Blur"])                  // a MIDI tool does not go onto a track
        XCTAssertEqual(all.first?.folder, "2.0 Devices")
        XCTAssertEqual(all.first?.vendor, "Set")
        XCTAssertEqual(all.first?.kind, "fx")
    }
}
