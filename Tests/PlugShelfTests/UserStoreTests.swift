import XCTest
@testable import PlugShelf

/// The user's favourites, collections and racks must survive broken files, cut-off requests and many saves at once.
final class UserStoreTests: XCTestCase {
    private var dir: URL!
    private var file: URL { dir.appendingPathComponent("user.json") }
    private var backups: URL { dir.appendingPathComponent("backups", isDirectory: true) }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("plugshelf-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func whole(_ favs: [String]) -> [String: Any] {
        ["favs": favs, "collections": [[String: Any]](), "racks": [[String: Any]](), "settings": ["zoom": 200] as [String: Any]]
    }
    private func favs(_ s: UserStore) -> [String] {
        ((try? JSONSerialization.jsonObject(with: s.data())) as? [String: Any])?["favs"] as? [String] ?? []
    }

    func testBrokenFileTakesTheBackup() throws {
        let a = UserStore(file: file, backups: backups)
        XCTAssertTrue(a.replace(with: whole(["a", "b"])))
        try Data("{\"favs\": [\"a\"".utf8).write(to: file)
        XCTAssertEqual(favs(UserStore(file: file, backups: backups)), ["a", "b"])
        let kept = try FileManager.default.contentsOfDirectory(atPath: backups.path).filter { $0.hasPrefix("unreadable-") }
        XCTAssertEqual(kept.count, 1)
    }

    func testIncompleteDocumentIsRefused() {
        let s = UserStore(file: file, backups: backups)
        XCTAssertTrue(s.replace(with: whole(["a"])))
        XCTAssertFalse(s.replace(with: [:]))
        XCTAssertFalse(s.replace(with: ["favs": ["b"]]))
        XCTAssertEqual(favs(s), ["a"])
    }

    func testManySavesAtOnceEndWithTheNewestState() {
        let s = UserStore(file: file, backups: backups)
        s.replace(with: whole([]))
        DispatchQueue.concurrentPerform(iterations: 200) { i in _ = i % 2 == 0 ? s.setFav("p\(i)", true).count : s.recordUse("p\(i % 9)").0 }
        XCTAssertEqual(Set(favs(s)).count, 100)
        XCTAssertEqual(Set(favs(UserStore(file: file, backups: backups))), Set(favs(s)))
    }

    /// Versions before 0.8.0 did not note which one was used: the daily backups tell the last day.
    func testLastDayComesFromTheBackups() throws {
        let s = UserStore(file: file, backups: backups)
        XCTAssertNil(s.lastDay())
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        for n in ["user-2026-11-02.json", "user-2026-12-01.json", "user-2026-12-24.json", "unreadable-1766500000.json"] {
            try Data("{}".utf8).write(to: backups.appendingPathComponent(n))
        }
        let day = DateComponents(calendar: .current, year: 2026, month: 12, day: 24, hour: 12).date!
        XCTAssertEqual(s.lastDay(before: day), "2026-12-01")
    }

    /// A plugin without a licence is tried again after a few days, not left out for ever.
    func testFailedPluginGetsAnotherTry() throws {
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let mark = backups.appendingPathComponent("x.failed")
        XCTAssertFalse(RackBuilder.failedRecently(mark))
        try Data().write(to: mark)
        XCTAssertTrue(RackBuilder.failedRecently(mark))
        XCTAssertFalse(RackBuilder.failedRecently(mark, now: Date().addingTimeInterval(4 * 86400)))
    }

    /// macOS 13.0 to 13.2 cannot read a look-behind in a pattern: one of them stops the whole file, and with it the view.
    func testPageRunsOnOlderMacs() throws {
        let web = Paths.web
        let files = try FileManager.default.contentsOfDirectory(at: web, includingPropertiesForKeys: nil).filter { $0.pathExtension == "js" }
        XCTAssertGreaterThan(files.count, 10)
        for f in files {
            let text = try String(contentsOf: f, encoding: .utf8)
            XCTAssertNil(text.range(of: #"\(\?<[=!]"#, options: .regularExpression), f.lastPathComponent)
        }
    }
}
