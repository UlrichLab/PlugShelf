import SQLite3
import XCTest
@testable import PlugShelf

/// Live's index of its browser: use counts and Collections; and what PlugShelf remembers of them.
final class KnowledgeTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("knowledge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func index(_ name: String, _ rows: [String]) -> URL {
        let u = dir.appendingPathComponent(name)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(u.path, &db), SQLITE_OK)
        let all = ["CREATE TABLE files (file_id INTEGER PRIMARY KEY, parent_id INTEGER, name TEXT, file_kind INTEGER, device_id TEXT, colors INTEGER DEFAULT 1, use_count INTEGER DEFAULT 0)"] + rows.map { "INSERT INTO files VALUES (\($0))" }
        for q in all { XCTAssertEqual(sqlite3_exec(db, q, nil, nil, nil), SQLITE_OK, q) }
        sqlite3_close(db)
        return u
    }
    private func plugin(_ name: String, _ family: String, format: String = "VST3", uid: String = "") -> Plugin {
        var p = Plugin(id: name + format, name: name, display: name, vendor: "V", version: "", format: format, path: "/x/\(name).vst3", kind: "fx", category: "Other", subcats: [], uid: uid,
               bytes: 0, mtime: 1, archs: [], status: "ok", issue: "", shell: false, liveName: name, bundleId: "", source: "live")
        p.family = family
        return p
    }

    func testCollectionsAndUse() {
        let db = index("Live-files-13.db", [
            "1, 0, '/', 0, '', 1, 0", "2, 1, 'Sounds', 0, '', 1, 0",
            "10, 0, 'Odd Name', 32768, 'device:vst3:audiofx:ABCD0001-0000-0000-0000-000000000001?n=x', 5, 9",       // 1 | 4: the second Collection
            "11, 0, 'Odd Name', 32768, 'device:au:audiofx:1129271891:1819242611:1635083896', 1, 3",               // CORS:lops:aufx
            "12, 2, 'Glue.adg', 32, 'device:ableton:audiofx:AudioEffectGroupDevice', 12, 2",                        // the second and the third
            "13, 2, 'Song.als', 1, '', 4, 0", "14, 0, 'Gone', 32768, 'device:vst3:audiofx:FF', 4, 0", "15, 2, 'Keys.adg', 32, 'device:ableton:instr:InstrumentGroupDevice', 8, 0"])
        let lib = [plugin("Odd Name", "v:odd", uid: "ABCD0001000000000000000000000001"), plugin("Odd Name", "v:odd", format: "AU", uid: "aufx:lops:CORS")]
        let c = LiveFiles.sort(LiveFiles.entries(db)!, names: [2: "Mix", 7: "Empty"], library: lib)
        XCTAssertEqual(c.map { $0["n"] as! Int }, [2, 3, 7])
        XCTAssertEqual(c[0]["name"] as? String, "Mix"); XCTAssertEqual(c[1]["name"] as? String, "Collection 3")
        XCTAssertEqual(c[0]["families"] as? [String], ["v:odd"])
        let items = c[0]["items"] as! [[String: Any]]
        XCTAssertEqual(items.map { "\($0["name"]!) \($0["type"]!)" }, ["Glue rack", "Gone plugin", "Song project"])
        XCTAssertEqual(items[0]["path"] as? String, "/Sounds/Glue.adg")
        XCTAssertEqual((c[1]["items"] as! [[String: Any]]).map { $0["instrument"] as! Bool }, [false, true])

        // another version of Live counts for itself; one without the column is passed over
        let old = index("Live-files-12.db", ["1, 0, 'Odd Name', 32768, 'device:vst3:audiofx:ABCD0001-0000-0000-0000-000000000001', 1, 4"])
        let bad = dir.appendingPathComponent("Live-files-11.db"); FileManager.default.createFile(atPath: bad.path, contents: Data("nothing".utf8))
        let use = LiveFiles.use([db, old, bad])
        XCTAssertEqual(use.count, 2)

        // both formats together, and kept when Live starts to count anew or PlugShelf is updated
        let file = dir.appendingPathComponent("knowledge.json"), none = dir.appendingPathComponent("cache")
        XCTAssertEqual(Knowledge(file: file).update(lib, live: use, cache: none)["used"] as? [String: Int], ["v:odd": 12])
        XCTAssertEqual(Knowledge(file: none).update([lib[0]], live: use, cache: none)["used"] as? [String: Int], ["v:odd": 12], "the Audio Unit is gone, its count stays with the plugin")
        XCTAssertEqual(Knowledge(file: file).update(lib, live: [:], cache: none)["used"] as? [String: Int], ["v:odd": 12])
        XCTAssertNil(LiveFiles.entries(bad))
    }

    func testPuttingThingsIntoCollections() throws {
        // the name Live gives the file of this device (worked out from its own files, id invented)
        XCTAssertEqual(LiveTags.fileName(device: "device:vst3:audiofx:504c5547-5348-4c46-5452-414300000001"), "2a8a7051-3718-5967-aa82-e4addaadb768.xmp")
        let lib = dir.appendingPathComponent("User Library"), back = dir.appendingPathComponent("before"), info = lib.appendingPathComponent("Ableton Folder Info")
        try FileManager.default.createDirectory(at: info.appendingPathComponent("13"), withIntermediateDirectories: true)
        let one = "device:vst3:audiofx:abcd0001-0000-0000-0000-000000000001", au = "device:au:audiofx:1129271891:1819242611:1635083896"
        let db = index("Live-files-13.db", ["1, 0, 'Odd', 32768, '\(one)?n=Odd', 9, 0", "2, 0, 'Odd', 32768, '\(au)', 9, 0"])
        let all = [plugin("Odd", "v:odd", uid: "ABCD0001000000000000000000000001"), plugin("Odd", "v:odd", format: "AU", uid: "aufx:lops:CORS")]
        func tag(_ n: Int, _ on: Bool, path: String = "") -> String? { LiveFiles.tag(all, family: path.isEmpty ? "v:odd" : "", load: path.isEmpty ? "OddVST3" : "", path: path, n: n, on: on, lib: lib, db: db, version: "13", backup: back) }
        func colours(_ u: URL) throws -> String { try XMLDocument(contentsOf: u, options: []).nodes(forXPath: "//*[local-name()='colors']").map { $0.stringValue!.filter(\.isNumber) }.joined(separator: "|") }
        let vst = info.appendingPathComponent("13/" + LiveTags.fileName(device: one)), unit = info.appendingPathComponent("13/" + LiveTags.fileName(device: au))
        // in: one format, with what only the index knew (3); twice in a row, before Live has caught up
        XCTAssertNil(tag(5, true)); XCTAssertEqual(try colours(vst), "35"); XCTAssertFalse(FileManager.default.fileExists(atPath: unit.path))
        XCTAssertNil(tag(1, true)); XCTAssertEqual(try colours(vst), "135")
        // out: every format that lies in it
        XCTAssertNil(tag(3, false)); XCTAssertEqual(try colours(vst), "15"); XCTAssertEqual(try colours(unit), "")
        XCTAssertFalse(try String(contentsOf: vst, encoding: .utf8).hasPrefix("<?xml"))

        // a device in a folder others are tagged in: they stay, and so does what else is known of them
        let at = lib.appendingPathComponent("Mine/Ableton Folder Info/" + LiveTags.folderFile), dev = lib.appendingPathComponent("Mine/A & \u{e4}.amxd")
        try FileManager.default.createDirectory(at: at.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: dev.path, contents: Data())
        let li = { (n: String, x: String) in "<rdf:li rdf:parseType=\"Resource\"><ablFR:filePath>\(n)</ablFR:filePath>\(x)</rdf:li>" }
        let old = "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description rdf:about=\"\" xmlns:ablFR=\"https://ns.ableton.com/xmp/fs-resources/1.0/\"><ablFR:items><rdf:Bag>\(li("Other.adg", "<ablFR:keywords><rdf:Bag><rdf:li>Sounds|Pad</rdf:li></rdf:Bag></ablFR:keywords><ablFR:colors><rdf:Bag><rdf:li>2</rdf:li></rdf:Bag></ablFR:colors>"))</rdf:Bag></ablFR:items></rdf:Description></rdf:RDF></x:xmpmeta>"
        try Data(old.utf8).write(to: at)
        XCTAssertNil(tag(6, true, path: dev.path)); XCTAssertEqual(try colours(at), "2|6")
        XCTAssertNil(tag(6, false, path: dev.path)); XCTAssertEqual(try colours(at), "2|")
        let text = try String(contentsOf: at, encoding: .utf8)
        XCTAssertTrue(text.contains("Sounds|Pad") && text.utf8.count > 0 && text.unicodeScalars.contains("\u{e4}") && text.contains("A &amp; "), text)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: back.path).map { try String(contentsOf: back.appendingPathComponent($0), encoding: .utf8) }.filter { $0 == old }.count, 1, "the file as it was")

        // never outside the User Library, never over something unreadable
        XCTAssertNotNil(tag(6, true, path: "/etc/hosts")); XCTAssertNotNil(tag(8, true))
        XCTAssertNotNil(tag(6, true, path: lib.path + "/../secret.amxd"))
        try Data("half a fi".utf8).write(to: at)
        XCTAssertNotNil(tag(6, true, path: dev.path)); XCTAssertEqual(try String(contentsOf: at, encoding: .utf8), "half a fi")
    }

    func testKnobsTellTheJob() throws {
        XCTAssertEqual(Knowledge.jobs(["Input", "Output Ceiling", "Release", "Style"]), ["limiter"])
        XCTAssertEqual(Knowledge.jobs(["Threshold", "Ratio", "Attack", "Release", "Makeup"]), ["comp"])
        XCTAssertEqual(Knowledge.jobs(["Decay Time", "Pre-Delay", "Damping", "Mix"]), ["reverb"])
        XCTAssertEqual(Knowledge.jobs(["Delay Time", "Feedback", "Mix"]), ["delay"])
        XCTAssertEqual(Knowledge.jobs(["Ceiling", "Drive", "Clip"]), [], "a clipper has a ceiling too: rather nothing than something wrong")
        XCTAssertEqual(Knowledge.jobs(["MIDI CC 1", "Bypass"]), [])
        // read once from the cache the chains fill, then kept with the plugin
        let p = plugin("Strange", "v:strange"), cache = dir.appendingPathComponent("cache"), file = dir.appendingPathComponent("k.json")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let at = cache.appendingPathComponent(RackBuilder.cacheKey(p) + ".json")
        try JSONSerialization.data(withJSONObject: ["params": [["title": "Threshold"], ["title": "Ratio"], ["title": "Attack"]]]).write(to: at)
        _ = Knowledge(file: file).update([p], live: [:], cache: cache)
        try FileManager.default.removeItem(at: at)
        XCTAssertEqual(Knowledge(file: file).update([p], live: [:], cache: cache)["knobs"] as? [String: [String]], ["v:strange": ["comp"]])
    }

    func testTheMakerIsNoDescription() {
        XCTAssertEqual(Classify.categoryFromName("FabFilter One"), nil)
        XCTAssertEqual(Classify.category(subcats: ["Fx", "Channel Strip"], tags: [], name: "X 1", kind: "fx"), "Channel Strip")
        XCTAssertEqual(Classify.canonicalVendor("ADPTR AUDIO"), "Plugin Alliance")
        XCTAssertEqual(Classify.canonicalVendor("Roland Corporation"), "Roland")
    }
}
