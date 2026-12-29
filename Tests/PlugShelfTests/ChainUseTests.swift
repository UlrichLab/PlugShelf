import JavaScriptCore
import XCTest

/// The list by purpose is only worth something when every chain has been sorted by hand.
final class ChainUseTests: XCTestCase {
    func testEveryChainHasItsUse() throws {
        let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("web")
        let js = try XCTUnwrap(JSContext())
        var fault: String?
        js.exceptionHandler = { _, e in fault = e?.toString() }
        // the same files in the same order as the page
        let page = try String(contentsOf: web.appendingPathComponent("index.html"), encoding: .utf8)
        let names = page.components(separatedBy: "<script src=\"").dropFirst().compactMap { $0.components(separatedBy: "\"").first }
        let wanted = names.filter { $0.hasPrefix("chain-") && !["chain-list.js", "chain-paths.js", "chain-find.js", "chain-standins.js", "chain-icons.js", "chain-racks.js"].contains($0) }
        XCTAssert(wanted.contains("chain-uses.js"))
        for n in wanted {
            js.evaluateScript(try String(contentsOf: web.appendingPathComponent(n), encoding: .utf8))
            XCTAssertNil(fault, "\(n): \(fault ?? "")")
        }
        let count = js.evaluateScript("CHAIN_TEMPLATES.length")?.toInt32() ?? 0
        XCTAssertGreaterThan(count, 800)
        let missing = js.evaluateScript("CHAIN_TEMPLATES.filter(t => !chainUse(t)).map(t => chainSource(t) + '|' + t.name).join('\\n')")?.toString()
        XCTAssertEqual(missing, "", "without a use")
        let stale = js.evaluateScript("(() => { const k = new Set(CHAIN_TEMPLATES.map(t => chainSource(t) + '|' + t.name)); return [...CHAIN_USE_MAP.keys()].filter(x => !k.has(x)).join('\\n'); })()")?.toString()
        XCTAssertEqual(stale, "", "no such chain")
        XCTAssertEqual(js.evaluateScript("Object.values(CHAIN_USE_OF).flat().length - CHAIN_USE_MAP.size")?.toInt32(), 0, "sorted twice")
        XCTAssertEqual(js.evaluateScript("CHAIN_TEMPLATES.filter(t => !chainAim(t) || /→/.test(chainAim(t))).length")?.toInt32(), 0, "says nothing about the sound")
        XCTAssertNil(fault)
    }
}
