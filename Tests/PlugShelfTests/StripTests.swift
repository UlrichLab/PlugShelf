import AppKit
import Carbon.HIToolbox
import XCTest
@testable import PlugShelf

final class StripTests: XCTestCase {
    private let answers: [[String: Any]] = [["id": "f:a", "title": "FabFilter Pro-Q 4", "sub": "FabFilter · EQ", "tag": "VST3"], ["id": "f:b", "title": "Pro-C 3", "sub": "FabFilter · Compressor", "tag": "VST3"],
                                            ["id": "c:x", "title": "Vocal Layers – body, edge and air", "sub": "bx_digital V3 › Nectar 4 DeEsser › LA-2A › 1176 › a name that is much too long for one line of this list", "tag": "Chain"]]
    private func press(_ s: Strip, _ sel: Selector) { _ = s.control(s.field, textView: NSTextView(), doCommandBy: sel) }

    @MainActor func testTypingChoosingLoading() throws {
        _ = NSApplication.shared
        let s = Strip()
        var loaded: [String] = [], built = 0
        s.ask = { [answers] name, text, done in
            if name == "stripSearch" { return done(text == "none" ? [] : answers) }
            loaded.append(text)
            done(text == "c:x" ? ["ok": true, "rack": ["name": "R"]] : ["ok": true, "msg": "Loaded"])
        }
        s.build = { _, step, done in step("Building"); built += 1; done(true, "on the track") }
        s.open()
        XCTAssertTrue(s.isOpen)
        XCTAssertEqual(s.hits.count, 3); XCTAssertEqual(s.table.selectedRow, 0)
        press(s, #selector(NSResponder.moveUp(_:))); XCTAssertEqual(s.table.selectedRow, 0)
        for _ in 0..<5 { press(s, #selector(NSResponder.moveDown(_:))) }
        XCTAssertEqual(s.table.selectedRow, 2)
        if let out = ProcessInfo.processInfo.environment["PLUGSHELF_STRIP_SHOT"] {
            s.field.stringValue = "warm vocal"
            let v = s.content; v.layoutSubtreeIfNeeded()
            let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
        }
        s.go(keep: true)
        XCTAssertEqual(loaded, ["c:x"]); XCTAssertEqual(built, 1); XCTAssertFalse(s.busy)
        s.field.stringValue = "none"; s.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        XCTAssertTrue(s.hits.isEmpty)
        press(s, #selector(NSResponder.insertNewline(_:))); XCTAssertEqual(loaded.count, 1)
        // Return on "Nothing found" is over with that: the next text must not load by itself
        s.field.stringValue = "pro"; s.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        XCTAssertEqual(s.hits.count, 3); XCTAssertEqual(loaded.count, 1)
        press(s, #selector(NSResponder.cancelOperation(_:)))
        XCTAssertFalse(s.isOpen)
    }

    /// Return before the answer is there loads what was typed, not what stood in the list before; late answers to older texts are dropped.
    @MainActor func testReturnBeforeTheAnswer() {
        _ = NSApplication.shared
        let s = Strip()
        var pending: [(Any?) -> Void] = [], loaded: [String] = []
        s.ask = { name, text, done in if name == "stripSearch" { pending.append(done) } else { loaded.append(text); done(["ok": false, "msg": "Live is not running"]) } }
        s.open()
        s.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        press(s, #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(loaded, [])
        pending[0]([answers[0]]); XCTAssertEqual(loaded, [])
        pending[1]([answers[1]]); XCTAssertEqual(loaded, ["f:b"])
        XCTAssertTrue(!s.busy)
        s.close()
    }

    @MainActor func testShortcut() {
        XCTAssertTrue(HotKey.allowed(code: "KeyP", mods: ["ctrl", "alt"])); XCTAssertTrue(HotKey.allowed(code: "F13", mods: []))
        XCTAssertFalse(HotKey.allowed(code: "KeyP", mods: [])); XCTAssertFalse(HotKey.allowed(code: "KeyP", mods: ["shift"])); XCTAssertFalse(HotKey.allowed(code: "Nonsense", mods: ["cmd"]))
        XCTAssertEqual(HotKey.label(code: "KeyP", mods: ["alt", "ctrl"]), "⌃⌥P"); XCTAssertEqual(HotKey.label(code: "F13", mods: ["cmd"]), "⌘F13"); XCTAssertEqual(HotKey.label(code: "Space", mods: ["ctrl"]), "⌃Space")
        var fired = 0
        let k = HotKey { fired += 1 }
        XCTAssertTrue(k.set(code: "F19", mods: ["ctrl", "alt", "shift", "cmd"]))
        var e: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &e)
        var id = EventHotKeyID(signature: 0x504C5348, id: 1)
        SetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id)
        SendEventToEventTarget(e, GetEventDispatcherTarget())
        XCTAssertEqual(fired, 1)
        k.clear()
        XCTAssertFalse(k.set(code: "KeyA", mods: []))
    }
}
