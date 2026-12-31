import XCTest
@testable import PlugShelf

final class DragFileTests: XCTestCase {
    /// The file Live takes on a track: header, class, both states and where they lie.
    func testAPluginAsAPreset() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("drag-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cid = "abcdef019182faeb4578633156697334"
        let f = try XCTUnwrap(DragFile.write(name: "A/B 'One' & Two", vendor: "V", state: ["cid": cid, "proc": "01FF10", "ctrl": "0a0b"], to: dir))
        XCTAssertEqual(f.deletingLastPathComponent().path, dir.path)
        let d = [UInt8](try Data(contentsOf: f))
        XCTAssertEqual(String(decoding: d[0..<4], as: UTF8.self), "VST3"); XCTAssertEqual(String(decoding: d[8..<40], as: UTF8.self), cid.uppercased())
        let n = { (at: Int) in (0..<8).reduce(0) { $0 | Int(d[at + $1]) << (8 * $1) } }
        let list = n(40)
        XCTAssertEqual(String(decoding: d[list..<list + 4], as: UTF8.self), "List")
        var parts: [String: [UInt8]] = [:]
        for i in 0..<3 { let at = list + 8 + i * 20; parts[String(decoding: d[at..<at + 4], as: UTF8.self)] = Array(d[n(at + 4)..<n(at + 4) + n(at + 12)]) }
        XCTAssertEqual(parts["Comp"], [1, 255, 16]); XCTAssertEqual(parts["Cont"], [10, 11])
        XCTAssertNoThrow(try XMLDocument(data: Data(parts["Info"]!), options: []))
        XCTAssertNil(DragFile.write(name: "X", vendor: "V", state: ["cid": cid, "proc": ""], to: dir), "never a preset without a state")
        XCTAssertNil(DragFile.write(name: "X", vendor: "V", state: nil, to: dir)); XCTAssertNil(DragFile.bytes("0")); XCTAssertNil(DragFile.bytes("zz"))
    }
    /// What the page wrote is gone, Live finds the file and nothing else.
    func testOnlyTheFileIsDragged() {
        let b = NSPasteboard.withUniqueName(); defer { b.releaseGlobally() }
        b.clearContents(); b.setString("Name", forType: .string)
        let f = URL(fileURLWithPath: "/tmp/A b.vstpreset"); PageView.put(f, on: b)
        XCTAssertEqual(b.pasteboardItems?.count, 1); XCTAssertEqual((b.readObjects(forClasses: [NSURL.self]) as? [URL])?.first?.path, f.path); XCTAssertNotEqual(b.string(forType: .string), "Name")
    }
}
