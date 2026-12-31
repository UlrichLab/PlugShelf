import XCTest
@testable import PlugShelf

/// Racks built by hand: the picked parameters get the macros, in their order, and nothing else does.
final class BuilderTests: XCTestCase {
    private func p(_ id: Int, _ t: String, steps: Int = 0, cur: Double = 0.5, max: Double = 1, text: String = "", flags: Int = 1) -> [String: Any] {
        ["id": id, "title": t, "steps": steps, "cur": cur, "pmin": 0.0, "pmax": max, "text": text, "flags": flags]
    }
    /// A plugin whose parameters are in the cache already, so nothing is opened.
    private func library(_ params: [[String: Any]]) throws -> Library {
        let one = Plugin(id: "t", family: "t", name: "Test EQ", display: "Test EQ", vendor: "T", version: "1", format: "VST3", path: "/nowhere/\(UUID().uuidString).vst3", kind: "fx", category: "EQ",
                         subcats: [], uid: "", bytes: 0, mtime: 0, archs: [], status: "ok", issue: "", shell: false, liveName: "Test EQ", bundleId: "", source: "guess")
        let u = RackBuilder.cacheDir.appendingPathComponent(RackBuilder.cacheKey(one) + ".json")
        try JSONSerialization.data(withJSONObject: ["v": 9, "cid": String(repeating: "AB", count: 16), "proc": "01", "ctrl": "02", "params": params] as [String: Any]).write(to: u)
        addTeardownBlock { try? FileManager.default.removeItem(at: u) }
        return Library(scannedAt: 0, plugins: [one], proTools: false, liveDB: false, machine: Scanner.machine, roots: [])
    }

    func testOnlyWhatWasPicked() throws {
        let lib = try library([p(0, "Band 1 Used", steps: 1, cur: 0, text: "Unused"), p(1, "Band 1 Gain"), p(2, "Mix"), p(3, "Output Level"), p(4, "Threshold L"), p(5, "Threshold R"),
                               p(6, "Band 2 State", steps: 2, cur: 1, max: 2, text: "Unused"), p(7, "Band 2 Range"), p(8, "MIDI CC 0|7"), p(9, "Meter", flags: 3)])
        let b = RackBuilder()
        XCTAssertEqual(b.knobs("t", library: lib)?.compactMap { $0["title"] as? String }.suffix(2), ["Band 2 State", "Band 2 Range"])      // no MIDI controllers, nothing read-only
        let slot = RackBuilder.Slot(family: "t", role: "eq", label: "EQ", exact: true, own: [(3, "Output Level"), (1, "Band 1 Gain"), (4, "Threshold L"), (77, "Band 2 Range"), (9, "Gone")])
        let r = try XCTUnwrap(b.one(slot, library: lib))
        XCTAssertEqual(r.macros.map(\.name), ["EQ Output Level", "EQ Band 1 Gain", "EQ Threshold L", "EQ Band 2 Range"])      // found by name after a new numbering
        XCTAssertEqual(r.notes.count, 1)
        // the bands start switched off: their switch goes in with the knob, "on" at both ends; the right channel stays alone
        XCTAssertEqual(r.device.params.map { "\($0.paramId):\($0.macro):\($0.min)-\($0.max)" }, ["3:0:0.0-1.0", "1:1:0.0-1.0", "4:2:0.0-1.0", "7:3:0.0-1.0", "0:1:1.0-1.0", "6:3:1.0-1.0"])
        var none = slot; none.own = []
        XCTAssertEqual(try XCTUnwrap(b.one(none, library: lib)).macros.count, 0)
    }

    func testSixteenByHand() throws {
        let lib = try library((0..<20).map { p($0, "Knob \($0)") })
        let own = (0..<16).map { (id: UInt32($0), name: "Knob \($0)") }
        let r = RackBuilder().plan(slots: [RackBuilder.Slot(family: "t", role: "eq", label: "", exact: true, own: own)], returns: false, library: lib, autoGain: true)
        XCTAssertEqual((r["macros"] as? [String])?.count, 16)
        XCTAssertEqual(r["autoGain"] as? Int, 0)          // no room for it, and it takes none away
    }

    func testNamesByHand() throws {
        let lib = try library([p(1, "A rather long parameter name"), p(2, "Mix")])
        let b = RackBuilder(), slot = { (names: [String: String]) in RackBuilder.Slot(family: "t", role: "eq", label: "", exact: true, names: names, own: [(1, "A rather long parameter name"), (2, "Mix")]) }
        let r = b.plan(slots: [slot(["A rather long parameter name": "Body", "Mix": "Blend"])], returns: false, library: lib, autoGain: false)
        XCTAssertEqual((r["macros"] as? [String])?.prefix(2), ["Body", "Blend"])
        // the page goes on knowing the knob by its first name
        let first = b.plan(slots: [slot([:])], returns: false, library: lib, autoGain: false)
        XCTAssertEqual((r["slotMacros"] as? [String: [String]])?["0"], (first["slotMacros"] as? [String: [String]])?["0"])
    }

    /// 20 × 10 cells: every knob also moves the curve on the right, one moves nothing but the curve, one greys out everything.
    func testKnobsInThePicture() {
        let curve = Set((0..<10).flatMap { y in (12..<20).map { y * 20 + $0 } }), knob = { (x: Int, y: Int) in Set([y * 20 + x, y * 20 + x + 1, (y + 1) * 20 + x, (y + 1) * 20 + x + 1]) }
        let r = KnobMap.boxes([1: knob(1, 1).union(curve), 2: knob(5, 1).union(curve), 3: knob(1, 6).union(curve), 4: curve, 5: Set(0..<200)], cols: 20, rows: 10)
        XCTAssertEqual(r.mapValues { [$0.x, $0.y, $0.w, $0.h] }, [1: [1, 1, 2, 2], 2: [5, 1, 2, 2], 3: [1, 6, 2, 2]])
    }

    /// Gain, frequency and Q of a band all move its point and different parts of the curve: the point is their place.
    /// The pointer in seven positions, a value written below and a display far away: the outline is the knob's rim.
    func testOutlineIsTheKnob() throws {
        let w = 200, h = 120
        var mask = [Bool](repeating: false, count: w * h), luma = [Double](repeating: 40, count: w * h)
        for y in 0..<h { for x in 0..<w where hypot(Double(x) - 60, Double(y) - 50) < 24 { luma[y * w + x] = 160 } }
        for i in 0...6 { let a = (135 + 45 * Double(i)) * .pi / 180; for r in 8..<19 { for d in 0..<4 { mask[(50 + Int(Double(r) * sin(a)) + d / 2) * w + 60 + Int(Double(r) * cos(a)) + d % 2] = true } } }
        for x in 52..<68 { for y in 90..<96 where (x + y) % 2 == 0 { mask[y * w + x] = true } }
        for x in 150..<190 { mask[10 * w + x] = true }
        let r = try XCTUnwrap(KnobMap.control(mask, w: w, h: h).lazy.compactMap { KnobMap.rim($0, luma: luma, w: w, h: h) }.first)
        XCTAssertEqual(r.midX, 60, accuracy: 3); XCTAssertEqual(r.midY, 50, accuracy: 3); XCTAssertEqual(r.width, 48, accuracy: 5)
        XCTAssertTrue(KnobMap.control([Bool](repeating: false, count: w * h), w: w, h: h).isEmpty)
    }

    func testBandsShareTheirPoint() {
        let point: Set<Int> = [45, 46, 65, 66], row = { (y: Int, x: Range<Int>) in Set(x.map { y * 20 + $0 }) }
        let r = KnobMap.boxes([1: point.union(row(0, 0..<20)).union(row(1, 0..<20)), 2: point.union(row(3, 0..<20)).union(row(4, 0..<20)), 3: point.union(row(2, 0..<20)).union(row(1, 0..<20))],
                              titles: [1: "Band 1 Gain", 2: "Band 1 Frequency", 3: "Band 1 Q"], cols: 20, rows: 10)
        XCTAssertEqual(r.mapValues { [$0.x, $0.y, $0.w, $0.h] }, [1: [5, 2, 2, 2], 2: [5, 2, 2, 2], 3: [5, 2, 2, 2]])
        // a piece of the common curve that the other band moves as well is not the point
        let curve: Set<Int> = [101, 102], other: Set<Int> = [55, 56, 75, 76]
        let wide = { (y: Int) in row(y + 7, 0..<20).union(row(y + 8, 0..<20)) }
        let two = KnobMap.boxes([1: point.union(curve).union(wide(0)), 2: point.union(curve).union(wide(0)), 3: point.union(curve).union(wide(0)),
                                 4: other.union(curve).union(wide(0)), 5: other.union(curve).union(wide(0)), 6: other.union(curve).union(wide(0))],
                                titles: [1: "Band 1 Gain", 2: "Band 1 Frequency", 3: "Band 1 Used", 4: "Band 2 Gain", 5: "Band 2 Frequency", 6: "Band 2 Used"], cols: 20, rows: 10)
        XCTAssertEqual(two[1]?.x, 5); XCTAssertEqual(two[4]?.x, 15)
        // Punish moves the pointer of Drive too, and the bypass darkens both
        let drive: Set<Int> = [21, 22, 41, 42], punish: Set<Int> = [26, 27]
        let dark = KnobMap.boxes([1: drive, 2: drive.union(punish), 3: Set(20..<60)], titles: [1: "Drive", 2: "Punish", 3: "Bypass"], cols: 20, rows: 10)
        XCTAssertEqual(dark[1].map { [$0.x, $0.y, $0.w, $0.h] }, [1, 1, 2, 2])
        XCTAssertEqual(KnobMap.family("band3 freq"), "band3")
        XCTAssertNil(KnobMap.family("Threshold"))
    }

    /// A plugin that did not open is not opened again by itself, not even weeks later.
    func testFailedStaysSkipped() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var p = Plugin(id: "t", name: "T", display: "T", vendor: "V", version: "", format: "VST3", path: "/x/T.vst3", kind: "fx", category: "Other", subcats: [], uid: "",
                       bytes: 0, mtime: 1, archs: [], status: "ok", issue: "", shell: false, liveName: "T", bundleId: "", source: "live")
        XCTAssertFalse(Study.known(p, params: dir, knobs: dir))
        let mark = dir.appendingPathComponent(RackBuilder.cacheKey(p) + ".json.failed")
        try Data().write(to: mark)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -90 * 86400)], ofItemAtPath: mark.path)
        XCTAssertTrue(Study.known(p, params: dir, knobs: dir))
        XCTAssertTrue(Study.skipped(p, params: dir, knobs: dir))
        p.mtime += 60       // an update
        XCTAssertFalse(Study.known(p, params: dir, knobs: dir))
    }

    /// What Live has opened or has a picture comes first; within that the order stays.
    func testSurestFirst() {
        let l = ["a", "b", "c", "d"].map { n in
            var p = Plugin(id: n, name: n, display: n, vendor: "V", version: "", format: "VST3", path: "/x/\(n).vst3", kind: "fx", category: "Other", subcats: [], uid: "",
                           bytes: 0, mtime: 1, archs: [], status: "ok", issue: "", shell: false, liveName: n, bundleId: "", source: "live")
            p.family = n; p.inLive = n == "b"
            return p
        }
        XCTAssertEqual(Study.surestFirst(l) { $0 == "d" }.map(\.name), ["b", "d", "a", "c"])
    }
}
