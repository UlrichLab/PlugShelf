import XCTest
@testable import PlugShelf

final class StandaloneTests: XCTestCase {
    func testOnlyAppsOfAPluginAreFound() {
        let p = ["kontakt8": ["Native Instruments"], "obxd": ["discoDSP"], "soundidreferenceplugin": ["Sonarworks"], "m1": ["KORG"], "turnado": ["Sugar Bytes"], "delay": ["One", "Two"], "transfer": ["Other"]]
        func maker(_ a: String, _ id: String) -> String? { Standalone.maker(of: a, id: id, in: p) }
        XCTAssertEqual(maker("Kontakt 8", "com.native-instruments.kontakt-8"), "Native Instruments")
        XCTAssertEqual(maker("OB-Xd 3", "com.discoDSP.Obxd"), "discoDSP", "a version only the app has")
        XCTAssertNil(maker("Delay 4", "org.somebody.else"), "a number, and another maker"); XCTAssertNil(maker("Kontakt 7", "com.native-instruments.Kontakt 7"), "another version")
        XCTAssertEqual(maker("SoundID Reference", "com.sonarworks.soundid"), "Sonarworks"); XCTAssertEqual(maker("KORG M1", ""), "KORG")
        XCTAssertEqual(maker("Delay", "com.two.delay"), "Two")
        for (a, id) in [("Controller Editor", "com.native-instruments.ControllerEditor"), ("Uninstall Turnado", "com.sugar-bytes.x"), ("Transfer", "com.apple.transfer"), ("", "")] { XCTAssertNil(maker(a, id), a) }
    }
    func testAnAudioUnitInsideAnAppIsSeen() throws {
        let app = FileManager.default.temporaryDirectory.appendingPathComponent("plugshelf-\(UUID().uuidString)/A.app"), x = app.appendingPathComponent("Contents/PlugIns/A.appex/Contents")
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: x, withIntermediateDirectories: true); XCTAssertFalse(Standalone.holdsUnit(app))
        func point(_ s: String) { NSDictionary(dictionary: ["NSExtension": ["NSExtensionPointIdentifier": s]]).write(to: x.appendingPathComponent("Info.plist"), atomically: true) }
        point("com.apple.widgetkit-extension"); XCTAssertFalse(Standalone.holdsUnit(app)); point("com.apple.AudioUnit-UI"); XCTAssertTrue(Standalone.holdsUnit(app))
    }
}
