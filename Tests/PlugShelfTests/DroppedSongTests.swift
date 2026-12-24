import AppKit
import XCTest
@testable import PlugShelf

final class DroppedSongTests: XCTestCase {
    private func dragged(_ names: [String]) -> URL? {
        let board = NSPasteboard(name: .init("plugshelf.test." + UUID().uuidString))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.writeObjects(names.map { URL(fileURLWithPath: "/tmp/" + $0) as NSURL })
        return PageView.song(in: board)
    }
    func testFindsTheSong() {
        for name in ["My Mix.wav", "a.aiff", "b.flac", "c.mp3", "d.m4a"] { XCTAssertEqual(dragged([name])?.lastPathComponent, name) }
        XCTAssertEqual(dragged(["cover.png", "song.wav"])?.lastPathComponent, "song.wav")
    }
    func testLeavesOtherFilesAlone() {
        XCTAssertNil(dragged(["set.als", "chain.plugshelf", "cover.png"]))
        XCTAssertNil(dragged([]))
    }
}
