import XCTest
@testable import PlugShelf

final class DockTests: XCTestCase {
    private let live = CGRect(x: 0, y: 39, width: 1800, height: 1050)

    func testPlaceFollowsTheWindow() {
        let browser = CGRect(x: 12, y: 142, width: 572, height: 634)
        let p = Dock.Place(browser, in: live)
        XCTAssertEqual(p.frame(in: live), browser)
        XCTAssertEqual(p.frame(in: live.offsetBy(dx: 200, dy: 60)), browser.offsetBy(dx: 200, dy: 60))
        let taller = CGRect(x: 0, y: 39, width: 1900, height: 1150)
        XCTAssertEqual(p.frame(in: taller), CGRect(x: 12, y: 142, width: 572, height: 734))
    }
    func testPlaceNeverGetsTooSmallOrTooWide() {
        var p = Dock.Place(); p.width = 5000
        XCTAssertLessThanOrEqual(p.frame(in: live).maxX, live.maxX)
        p.width = 10
        XCTAssertEqual(p.frame(in: live).width, Dock.least.width)
        XCTAssertGreaterThanOrEqual(p.frame(in: CGRect(x: 0, y: 0, width: 600, height: 300)).height, Dock.least.height)
    }
    func testDraggingTheWindow() {
        let r = CGRect(x: 12, y: 142, width: 572, height: 634)
        XCTAssertEqual(Dock.moved(r, from: live, to: live.offsetBy(dx: 90, dy: -20)), r.offsetBy(dx: 90, dy: -20))
        XCTAssertEqual(Dock.moved(r, from: live, to: CGRect(x: 0, y: 39, width: 1700, height: 950)).height, 534)
        XCTAssertTrue(Dock.grabs(CGPoint(x: 700, y: 50), live))
        XCTAssertTrue(Dock.grabs(CGPoint(x: 1799, y: 600), live))
        XCTAssertFalse(Dock.grabs(CGPoint(x: 700, y: 600), live))
    }
    /// Live's window hangs on the mouse and is read one or two pictures late: the panel still has to be where the mouse has it now.
    func testLeadsWithTheMouse() {
        for late in 1...2 {
            let start = CGPoint(x: 700, y: 50)
            var l = Lead(window: live, mouse: start), way = [start], worst = CGFloat(0), plain = CGFloat(0)
            for i in 1...200 {
                let m = CGPoint(x: 700 + 300 * sin(Double(i) / 15), y: 50 + Double(i))
                way.append(m)
                let old = way[max(0, way.count - 1 - late)], w = live.offsetBy(dx: old.x - start.x, dy: old.y - start.y), true_ = live.offsetBy(dx: m.x - start.x, dy: m.y - start.y)
                let r = l.now(window: w, mouse: m)
                if i > late { worst = max(worst, abs(r.minX - true_.minX), abs(r.minY - true_.minY)); plain = max(plain, abs(w.minX - true_.minX)) }
            }
            XCTAssertLessThan(worst, 0.51); XCTAssertGreaterThan(plain, 15)      // whole points: half a point at most
        }
    }
    func testLeadGivesWayToTheRealPlace() {
        // stopped by the menu bar: only the height stays
        var l = Lead(window: live, mouse: CGPoint(x: 700, y: 50)), r = live
        for i in 1...40 { r = l.now(window: live.offsetBy(dx: CGFloat(i - 1) * 5, dy: 0), mouse: CGPoint(x: 700 + CGFloat(i) * 5, y: 50 - CGFloat(i))) }
        XCTAssertEqual(r.minX, live.minX + 200, accuracy: 0.01); XCTAssertEqual(r.minY, live.minY, accuracy: 10)
        // a click without a drag, and dragging an edge, take the place as read
        l = Lead(window: live, mouse: CGPoint(x: 700, y: 50))
        XCTAssertEqual(l.now(window: live, mouse: CGPoint(x: 703, y: 50)), live)
        let wide = CGRect(x: 0, y: 39, width: 1700, height: 1050)
        XCTAssertEqual(l.now(window: wide, mouse: CGPoint(x: 600, y: 50)), wide)
    }
    func testLeadStaysUnderTheMenuBarAndOnWholePoints() {
        let home = CGRect(x: 60, y: 39, width: 1700, height: 1000), start = CGPoint(x: 700.3, y: 51.4)
        var l = Lead(window: home, mouse: start), real = [home]
        for i in 1...400 {
            // up beyond the menu bar, a rest there, and down again
            let s = i > 60 && i < 80 ? 160 * sin(1.5) : 160 * sin(Double(i) / 40), m = CGPoint(x: start.x + s / 3, y: start.y - s)
            real.append(CGRect(origin: CGPoint(x: (home.minX + s / 3).rounded(), y: max(39, (home.minY - s).rounded())), size: home.size))
            let r = l.now(window: real[i - 1], mouse: m, top: 39)
            XCTAssertEqual(r.minX, r.minX.rounded()); XCTAssertEqual(r.minY, r.minY.rounded())
            if i > 2 { XCTAssertEqual(r.minY, real[i].minY, accuracy: 1.01, "picture \(i)") }
        }
    }
    func testAClickSaysWhichAppComesToTheFront() {
        let s = CGSize(width: 1800, height: 1169), chat = Dock.Pane(pid: 2, layer: 0, frame: CGRect(x: 600, y: 60, width: 1100, height: 800)), l = Dock.Pane(pid: 1, layer: 0, frame: live)
        let veil = Dock.Pane(pid: 9, layer: 25, frame: CGRect(origin: .zero, size: s)), bar = Dock.Pane(pid: 8, layer: 20, frame: CGRect(x: 300, y: 700, width: 900, height: 80)), me = Dock.Pane(pid: 5, layer: 3, frame: live)
        func at(_ x: CGFloat, _ y: CGFloat, _ p: [Dock.Pane]) -> pid_t? { Dock.hit(CGPoint(x: x, y: y), p, me: 5, screen: s) }
        XCTAssertEqual(at(700, 400, [me, veil, chat, l]), 2)
        XCTAssertEqual(at(100, 400, [me, veil, chat, l]), 1)
        XCTAssertNil(at(700, 720, [bar, chat, l]))
        XCTAssertNil(at(1790, 5, [chat]))
    }
    func testFindsTheKeyForOneAppOnly() {
        if ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)) { XCTAssertEqual(Dock.target?.isEmpty, false) }
    }
    func testAsksForThePermissionAtTheStart() {
        XCTAssertTrue(TrustGuide.due(trusted: false, version: "0.11.0", waved: nil))
        XCTAssertFalse(TrustGuide.due(trusted: false, version: "0.11.0", waved: "0.11.0"))
        XCTAssertTrue(TrustGuide.due(trusted: false, version: "0.12.0", waved: "0.11.0"))
        XCTAssertFalse(TrustGuide.due(trusted: true, version: "0.12.0", waved: nil))
    }
    func testOnlyTheLiveThatLoads() {
        XCTAssertEqual(Dock.pick([10], answering: nil), 10)
        XCTAssertEqual(Dock.pick([10, 20], answering: 20), 20)
        XCTAssertNil(Dock.pick([10, 20], answering: nil))
        XCTAssertNil(Dock.pick([], answering: 20))
    }
    func testANarrowBrowserShowsThePageSmaller() {
        XCTAssertEqual(Dock.zoom(420), 1)
        XCTAssertEqual(Dock.zoom(Dock.least.width), 1)
        XCTAssertEqual(Dock.zoom(130), 0.5)                     // 130 points hold the 260 the page needs
        XCTAssertGreaterThan(Dock.zoom(0), 0)
    }
    func testScreenCoordinates() {
        let r = CGRect(x: 12, y: 142, width: 572, height: 634)
        XCTAssertEqual(Dock.flip(r, height: 1125), CGRect(x: 12, y: 349, width: 572, height: 634))
        XCTAssertEqual(Dock.flip(Dock.flip(r, height: 1125), height: 1125), r)
    }
    func testMakesWayForLivesOwnWindows() {
        let r = CGRect(x: 12, y: 142, width: 572, height: 634)
        XCTAssertFalse(Dock.covered(r, by: []))
        XCTAssertTrue(Dock.covered(r, by: [CGRect(x: 400, y: 300, width: 700, height: 500)]))
        XCTAssertFalse(Dock.covered(r, by: [CGRect(x: 580, y: 300, width: 700, height: 500)]))
    }
    /// While the browser is open only something closing can matter, and the other way round: a click in Live must not cost anything.
    func testWhatLiveSaysIsOnlyLookedAtWhenItCanMatter() {
        let open = Dock.Seen.at(CGRect(x: 0, y: 0, width: 300, height: 600))
        XCTAssertTrue(Dock.matters(true, open)); XCTAssertFalse(Dock.matters(false, open))
        XCTAssertTrue(Dock.matters(false, .closed)); XCTAssertFalse(Dock.matters(true, .closed)); XCTAssertTrue(Dock.matters(false, .away))
    }
}
