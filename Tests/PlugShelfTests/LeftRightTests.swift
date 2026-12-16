import XCTest
@testable import PlugShelf

final class LeftRightTests: XCTestCase {
    private func p(_ id: Int, _ t: String, _ cur: Double = 0.5) -> [String: Any] {
        ["id": NSNumber(value: id), "title": t, "cur": NSNumber(value: cur), "pmin": NSNumber(value: 0), "pmax": NSNumber(value: 1), "steps": NSNumber(value: 0)]
    }
    private func twin(_ a: String, _ b: String, _ curB: Double = 0.5) -> Bool {
        let x = p(1, a), y = p(2, b, curB)
        return RackBuilder.twin(of: x, in: [x, y]) != nil
    }

    func testPairs() {
        XCTAssertTrue(twin("Left Lat Threshold", "Right Vert Threshold"))
        XCTAssertTrue(twin("L Thresh", "R Thresh"))
        XCTAssertTrue(twin("Bias L", "Bias R"))
    }
    func testNoPairs() {
        XCTAssertFalse(twin("Left Delay Time", "Right Delay Time", 0.7))      // set differently on purpose
        XCTAssertFalse(twin("L Thresh", "R Input"))
        XCTAssertFalse(twin("Pan L", "Pan R"))
        XCTAssertFalse(twin("Threshold", "R Threshold"))
        XCTAssertFalse(twin("L", "R"))
    }
}
