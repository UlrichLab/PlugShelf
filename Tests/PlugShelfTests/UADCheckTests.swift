import XCTest
@testable import PlugShelf

/// Made-up products and licences – no data of a real account.
final class UADCheckTests: XCTestCase {
    typealias P = UADCheck.Product
    let vst3 = "/Library/Audio/Plug-Ins/VST3/"

    func dsp(_ name: String, _ code: String, licence: String? = nil, native: String = "") -> P {
        P(id: "uad_" + code, dsp: true, name: name, codes: [code], licenceName: licence ?? name, nativeId: native, state: "", needsLicence: false, collection: "", owned: false)
    }
    func native(_ id: String, _ state: String, needs: Bool = true, collection: String = "", owned: Bool = false) -> P {
        P(id: id, dsp: false, name: id, codes: [id.uppercased()], licenceName: "", nativeId: "", state: state, needsLicence: needs, collection: collection, owned: owned)
    }
    func file(_ name: String, _ code: String, signed: Bool = true) -> UADCheck.File {
        .init(path: vst3 + name, bundleId: "com.uaudio.effects." + code, signedByUA: signed)
    }
    func verdict(_ f: UADCheck.File, _ p: [P], _ a: [String: String] = [:]) -> UADCheck.Verdict { UADCheck.decide([f], products: p, authorisations: a)[0].verdict }

    func testOnlyHardwarePluginsWaitForIt() {
        func p(_ name: String, _ vendor: String = "Universal Audio") -> Plugin {
            Plugin(id: "t", name: name, display: name, vendor: vendor, version: "", format: "VST3", path: "/x/T.vst3", kind: "fx", category: "Other", subcats: [], uid: "",
                   bytes: 0, mtime: 1, archs: [], status: "ok", issue: "", shell: false, liveName: name, bundleId: "", source: "live")
        }
        XCTAssertTrue(UADCheck.asleep(p("UAD Unit"), hardware: false))
        XCTAssertFalse(UADCheck.asleep(p("UAD Unit"), hardware: true))
        XCTAssertFalse(UADCheck.asleep(p("UADx Unit"), hardware: false))
        XCTAssertFalse(UADCheck.asleep(p("UAD Unit", "Somebody"), hardware: false))
    }

    func testDSPLicenceDecides() {
        let p = [dsp("UAD Alpha", "AAAA", licence: "UAD Alpha Collection")]
        let f = file("UAD Alpha.vst3", "AAAA")
        XCTAssertEqual(verdict(f, p, ["UAD Alpha Collection": "Authorized for all devices"]), .keep)
        XCTAssertEqual(verdict(f, p, ["UAD Alpha Collection": "Demo not started"]), .demo)
        XCTAssertEqual(verdict(f, p, ["UAD Alpha Collection": "Demo expired"]), .demo)
        XCTAssertEqual(verdict(f, p, ["UAD Alpha Collection": "Demo active, 9 days left"]), .unsure, "a running demo stays")
        XCTAssertEqual(verdict(f, p, ["UAD Alpha Collection": "Auth update required"]), .unsure)
        XCTAssertEqual(verdict(f, p, ["UAD Alpha": "Demo not started"]), .unsure, "a similar licence name proves nothing")
        XCTAssertEqual(verdict(f, p), .unsure)
    }

    func testIdentityMustBeExact() {
        let p = [dsp("UAD Alpha", "AAAA"), dsp("UAD Alpha Legacy", "BBBB")]
        let a = ["UAD Alpha": "Demo not started", "UAD Alpha Legacy": "Authorized for all devices"]
        XCTAssertEqual(verdict(file("UAD Alpha Legacy.vst3", "BBBB"), p, a), .keep)
        XCTAssertEqual(verdict(file("UAD Alpha(m).vst", "AAAA"), p, a), .demo, "mono version")
        XCTAssertEqual(verdict(file("UAD Alpha.vst3", "BBBB"), p, a), .unsure, "name and id of different plugins")
        XCTAssertEqual(verdict(file("UAD Alpha 2.vst3", "ZZZZ"), p, a), .unsure, "unknown plugin")
        XCTAssertEqual(verdict(file("UAD Alpha.vst3", "AAAA", signed: false), p, a), .unsure, "not signed by UA")
    }

    func testNativeLicences() {
        let set = [native("uaudio_set", "full_active", owned: true), native("uaudio_child", "demo_expired", collection: "uaudio_set")]
        XCTAssertEqual(verdict(file("uaudio_child.vst3", "UAUDIO_CHILD"), set), .keep, "member of an owned collection")
        XCTAssertEqual(verdict(file("uaudio_x.vst3", "UAUDIO_X"), [native("uaudio_x", "demo_expired", collection: "uaudio_missing")]), .demo)
        XCTAssertEqual(verdict(file("uaudio_x.vst3", "UAUDIO_X"), [native("uaudio_x", "not_wrapped", needs: false)]), .keep, "free plugin")
        XCTAssertEqual(verdict(file("uaudio_x.vst3", "UAUDIO_X"), [native("uaudio_x", "not_wrapped")]), .unsure)
        XCTAssertEqual(verdict(file("uaudio_x.vst3", "UAUDIO_X"), [native("uaudio_x", "demo_active")]), .unsure)
        XCTAssertEqual(verdict(file("uaudio_x.vst3", "UAUDIO_X"), [native("uaudio_x", "not_licensed", owned: true)]), .keep, "a deposited licence wins")
        XCTAssertEqual(verdict(file("uaudio_x.vst3", "UAUDIO_X"), [native("uaudio_x", "")]), .unsure)
    }

    func testOwnedOnOneSideProtectsTheOther() {
        let p = [dsp("UAD Beta", "CCCC", native: "uaudio_beta"), native("uaudio_beta", "demo_expired")]
        XCTAssertEqual(verdict(file("uaudio_beta.vst3", "UAUDIO_BETA"), p, ["UAD Beta": "Authorized for all devices"]), .keep)
        let q = [dsp("UAD Beta", "CCCC", native: "uaudio_beta"), native("uaudio_beta", "full_active")]
        XCTAssertEqual(verdict(file("UAD Beta.vst3", "CCCC"), q, ["UAD Beta": "Demo not started"]), .keep)
    }

    func testAccountLicenceCompletesInstalledPlugin() {
        let m = UADCheck.merge(installed: [native("uaudio_x", "demo_expired")], account: [native("uaudio_x", "full_active", owned: true)])
        XCTAssertEqual(m.count, 1)
        XCTAssertEqual(verdict(file("uaudio_x.vst3", "UAUDIO_X"), m), .keep)
    }

    func testInternalFiles() {
        let dir = "/Library/Application Support/Universal Audio/UAD-2 Powered Plug-Ins/"
        func inner(_ n: String, _ k: UADCheck.Kind = .dsp) -> UADCheck.File { .init(path: dir + n, bundleId: "com.uaudio.effects." + n, signedByUA: true, kind: k) }
        func prod(_ n: String, daw: Bool = true) -> P { var p = dsp(n, "AAAA"); p.path = dir + n + ".vst"; p.forDAW = daw; return p }
        let demo = ["UAD Alpha": "Demo not started"], own = ["UAD Alpha": "Authorized for all devices"]
        XCTAssertEqual(verdict(inner("UAD Alpha.vst"), [prod("UAD Alpha")], demo), .demo)
        XCTAssertEqual(verdict(inner("UAD Alpha.vst"), [prod("UAD Alpha")], own), .keep)
        XCTAssertEqual(verdict(inner("UAD Internal.vst"), [prod("UAD Alpha")], demo), .system, "a part of the UAD software")
        XCTAssertEqual(verdict(inner("UAD Alpha.vst"), [dsp("UAD Alpha", "AAAA")], demo), .system, "the same name without UA's path is not enough")
        XCTAssertEqual(verdict(inner("UAD Alpha.vst"), [prod("UAD Alpha", daw: false)], demo), .unsure, "no DAW version")
        var n = native("uaudio_x", "not_licensed"); n.path = dir + "uaudio_x.lunacomponent"
        XCTAssertEqual(verdict(inner("uaudio_x.lunacomponent", .engine), [n]), .unsure, "native packages belong to UA Connect")
        n.state = "full_active"
        XCTAssertEqual(verdict(inner("uaudio_x.lunacomponent", .engine), [n]), .keep)
    }

    func testMayRemove() {
        func item(_ path: String, _ k: UADCheck.Kind, _ v: UADCheck.Verdict = .demo) -> UADCheck.Item {
            .init(path: path, name: ((path as NSString).lastPathComponent as NSString).deletingPathExtension, verdict: v, why: "", kind: k)
        }
        func may(_ i: UADCheck.Item, _ id: String, signed: Bool = true) -> Bool { UADCheck.mayRemove(i, bundleId: id, signedByUA: signed) }
        let inner = UADCheck.dspFolder + "/UAD Alpha.vst", daw = "/Library/Audio/Plug-Ins/VST3/UAD Alpha.vst3"
        XCTAssertTrue(may(item(inner, .dsp), "com.partner.Alpha"), "the Console's copy with the developer's identifier")
        XCTAssertTrue(may(item(daw, .daw), "com.uaudio.effects.AAAA"))
        XCTAssertFalse(may(item(daw, .daw), "com.partner.Alpha"), "another maker's plugin in the DAW folder")
        XCTAssertFalse(may(item(inner, .dsp), "com.partner.Alpha", signed: false))
        XCTAssertFalse(may(item("/Library/Audio/Plug-Ins/VST/UAD Alpha.vst", .dsp), "com.partner.Alpha"), "outside UA's folder")
        XCTAssertFalse(may(item(UADCheck.dspFolder + "/Other.vst", .dsp), "com.partner.Other"))
        XCTAssertFalse(may(item(inner, .engine), "com.uaudio.effects.AAAA"))
        for v in [UADCheck.Verdict.keep, .unsure, .system] { XCTAssertFalse(may(item(inner, .dsp, v), "com.uaudio.effects.AAAA")) }
    }

    func testProfile() throws {
        let head = "UAD System Info\tDate: today\n-----\n\t UAD-2 Plug-in Authorizations \t\n-----\n"
        let a = try UADCheck.authorisations(head + "UAD Alpha: \t Authorized for all devices\nUAD Beta: \t Demo not started\n-----\nOther: Demo expired\n")
        XCTAssertEqual(a, ["UAD Alpha": "Authorized for all devices", "UAD Beta": "Demo not started"])
        XCTAssertThrowsError(try UADCheck.authorisations("nothing here"))
        for none in ["UAD Alpha: No UAD-2 devices found\n", "\nNo devices found.\n"] {
            XCTAssertThrowsError(try UADCheck.authorisations(head + none), "no hardware") { XCTAssertEqual($0 as? UADCheck.Problem, UADCheck.noHardware) }
        }
        XCTAssertThrowsError(try UADCheck.authorisations(head + "UAD Alpha: Demo not started\n"), "a device without any licence")
    }
}
