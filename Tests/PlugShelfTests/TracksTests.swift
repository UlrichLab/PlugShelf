import CTracks
import Metal
import TrackProbe
import XCTest
@testable import PlugShelf

/// The way of a track from Live to the picture, with the real plugin code but without Live.
final class TracksTests: XCTestCase {
    private static let ring = "plugshelf.test.\(getpid())"
    override class func setUp() { setenv("PLUGSHELF_RING", ring, 1) }
    override class func tearDown() { shm_unlink("/" + ring) }
    private func tone(_ hz: Double, _ gain: Double, _ from: Int, _ n: Int) -> [Float] { (0..<n).map { Float(gain * sin(2 * .pi * hz * Double(from + $0) / 48000)) } }
    @discardableResult
    private func play(_ p: UnsafeMutableRawPointer, _ l: [Float], _ r: [Float]) -> ([Float], [Float]) {
        var a = [Float](repeating: 9, count: l.count), b = a
        probe_play(p, l, r, &a, &b, Int32(l.count)); return (a, b)
    }

    func testSoundGoesThroughUnchangedAndArrives() throws {
        let p = try XCTUnwrap(probe_new(48000)); defer { probe_free(p) }
        probe_number_set(p, 4242); XCTAssertEqual(probe_number(p), 4242)
        let l = (0..<700).map { _ in Float.random(in: -1...1) }, r = (0..<700).map { _ in Float.random(in: -1...1) }
        let out = play(p, l, r); XCTAssertEqual(out.0, l); XCTAssertEqual(out.1, r)
        XCTAssertEqual(tracks_open(), 1)
        var n: UInt32 = 0, rate: UInt32 = 0, w: UInt64 = 0
        let at = try XCTUnwrap((0..<tracks_places()).first { tracks_at($0, &n, &rate, &w) == 1 && n == 4242 })
        XCTAssertEqual(tracks_at(at, &n, &rate, &w), 1); XCTAssertEqual(rate, 48000); XCTAssertEqual(w, 700)
        var x = [Float](repeating: 0, count: 1400); XCTAssertEqual(tracks_read(at, 0, &x, 700), 1)
        XCTAssertEqual(stride(from: 0, to: 1400, by: 2).map { x[$0] }, l); XCTAssertEqual(stride(from: 1, to: 1400, by: 2).map { x[$0] }, r)
        // over the end of the memory, and what is gone is said to be gone
        for _ in 0..<30 { play(p, l, r) }
        XCTAssertEqual(tracks_read(at, 30 * 700, &x, 700), 1); XCTAssertEqual(stride(from: 0, to: 1400, by: 2).map { x[$0] }, l)
        XCTAssertEqual(tracks_read(at, 0, &x, 700), 0)
    }
    func testTheNumberIsSavedWithTheSet() throws {
        let a = try XCTUnwrap(probe_new(48000)), b = try XCTUnwrap(probe_new(44100)); defer { probe_free(a); probe_free(b) }
        XCTAssertGreaterThan(probe_number(a), 0); XCTAssertNotEqual(probe_number(a), probe_number(b), "every new one has a number of its own")
        XCTAssertEqual(probe_copy(a, b), 1); XCTAssertEqual(probe_number(a), probe_number(b))
    }
    func testAPlaceIsFreeAgain() throws {
        for _ in 0..<200 { let p = try XCTUnwrap(probe_new(48000)); probe_free(p) }
        let p = try XCTUnwrap(probe_new(48000)); defer { probe_free(p) }; probe_number_set(p, 77); play(p, [0.5], [0.5])
        var n: UInt32 = 0, r: UInt32 = 0, w: UInt64 = 0; _ = tracks_open()
        XCTAssertTrue((0..<tracks_places()).contains { tracks_at($0, &n, &r, &w) == 1 && n == 77 && w == 1 })
    }
    /// Two tracks played in real time end up in their own curves; one that is switched off is not calculated.
    /// Live is stopped, but goes on calling its plugins with silence: after three seconds everything stands still, and nothing starts anew.
    func testAPauseStandsStill() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No graphics chip here") }
        let p = try XCTUnwrap(probe_new(48000)); defer { probe_free(p) }; probe_number_set(p, 21)
        let t = Tracks(), lock = NSLock(); var calls: [Bool] = []; t.on = [21]
        t.set([.init(id: "a", name: "Kick", color: 0, number: 21)]); usleep(50_000)
        t.changed = { lock.lock(); calls.append(t.playing); lock.unlock() }
        let begin = Date(), none = [Float](repeating: 0, count: 512); var at = 0
        while at < Int(48000 * 5) {
            if at < 48000 { let x = tone(100, 0.5, at, 512); play(p, x, x) } else { play(p, none, none) }
            at += 512; let wait = Double(at) / 48000 - Date().timeIntervalSince(begin); if wait > 0 { usleep(UInt32(wait * 1e6)) }
        }
        lock.lock(); let c = calls; lock.unlock()
        XCTAssertEqual(c, [true, false], "once when it starts, once when it ends")
        let s = t.all[0].strand, l = s.levels
        XCTAssertEqual(l.rms, [0, 0]); XCTAssertEqual(l.held, [0, 0]); XCTAssertEqual(l.momentary, -70); XCTAssertEqual(s.curves.live(.all).max(), 0); XCTAssertEqual(s.trace.map(\.x).max(), 0)
        XCTAssertGreaterThan(l.truePeak, 0.49, "what was measured stays"); XCTAssertNotNil(l.integrated); XCTAssertGreaterThan(s.curves.energy(.all).max()!, 0.05)
        t.set([])
    }
    func testTwoTracksInTheAnalyzer() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No graphics chip here") }
        let kick = try XCTUnwrap(probe_new(48000)), bass = try XCTUnwrap(probe_new(48000)), off = try XCTUnwrap(probe_new(48000)); defer { probe_free(kick); probe_free(bass); probe_free(off) }
        for (p, n) in [(kick, 11.0), (bass, 12), (off, 13)] { probe_number_set(p, n) }
        let t = Tracks(); t.on = [11, 12]
        t.set([.init(id: "a", name: "Kick", color: 0, number: 11), .init(id: "b", name: "Bass", color: 0, number: 12), .init(id: "c", name: "Off", color: 0, number: 13)])
        let begin = Date(); var at = 0
        while at < 48000 * 2 {
            for (p, hz, g) in [(kick, 50.0, 0.5), (bass, 400, 0.25), (off, 1000, 0.5)] { let x = tone(hz, g, at, 512); play(p, x, x) }
            at += 512; let wait = Double(at) / 48000 - Date().timeIntervalSince(begin); if wait > 0 { usleep(UInt32(wait * 1e6)) }
        }
        usleep(60_000)
        XCTAssertTrue(t.playing)
        let a = t.all; XCTAssertEqual(a.map(\.info.name), ["Kick", "Bass", "Off"])
        let e = a.map { Curves.db($0.strand.curves.energy(.all)) }, i = { (hz: Double) in Int(FilterBank.band(hz).rounded()) }
        XCTAssertEqual(e[0][i(50)], -6.02, accuracy: 1.2); XCTAssertLessThan(e[0][i(400)], -60)
        XCTAssertEqual(e[1][i(400)], -12.04, accuracy: 1.2); XCTAssertLessThan(e[1][i(50)], -60)
        XCTAssertEqual(a[2].strand.curves.seconds, 0)
        XCTAssertGreaterThan(a[0].strand.curves.seconds, 1.6, "hardly a moment is lost")
        // the fader pulled down by 20 dB: what is shown follows, and the other track stays
        let before = Curves.db(a[0].strand.curves.recent(.all))[i(50)]; t.level(["a": 0.1]); let more = Date(); var on = 0
        while on < 96000 { for (p, hz, g) in [(kick, 50.0, 0.5), (bass, 400, 0.25)] { let x = tone(hz, g, at + on, 512); play(p, x, x) }; on += 512; let wait = Double(on) / 48000 - Date().timeIntervalSince(more); if wait > 0 { usleep(UInt32(wait * 1e6)) } }
        usleep(60_000); XCTAssertEqual(Curves.db(a[0].strand.curves.recent(.all))[i(50)], before - 20, accuracy: 0.5); XCTAssertEqual(Curves.db(a[1].strand.curves.recent(.all))[i(400)], -12.04, accuracy: 1.5)
        // Live stops calling a plugin: the curves fall, then it sleeps
        usleep(1_500_000); XCTAssertLessThan(Curves.db(a[0].strand.curves.live(.all))[i(50)], -40)
        t.set([]); XCTAssertTrue(t.all.isEmpty); usleep(100_000); XCTAssertFalse(t.playing)
    }

    /// Another program shows one track alone; afterwards Solo is as the user had it.
    @MainActor func testOneTrackAlone() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No graphics chip here") }
        let store = try XCTUnwrap(UserDefaults(suiteName: "plugshelf.test.alone")); store.removePersistentDomain(forName: "plugshelf.test.alone"); defer { store.removePersistentDomain(forName: "plugshelf.test.alone") }
        let e = Analyzer(), w = AnalyzerWindow(store: store, engine: e, folder: FileManager.default.temporaryDirectory.appendingPathComponent("plugshelf-alone-\(UUID().uuidString)"))
        e.tracks.set([.init(id: "a", name: "Kick", color: 0, number: 21), .init(id: "b", name: "Bass", color: 0, number: 22)])
        XCTAssertTrue(w.alone("bass")); XCTAssertEqual(w.soloed, [22])
        XCTAssertFalse(w.alone("Snare"), "no ear on it"); XCTAssertEqual(w.soloed, [0])
        XCTAssertTrue(w.alone(nil)); XCTAssertEqual(w.soloed, [])
        XCTAssertNil(w.values("Bass"), "nothing measured")
    }

    /// Live stands still while it loads: no answer is not a no. And the plugins come off again once Live stops.
    func testASlowLive() throws {
        final class Live { var said: [String] = [], there = false, gain = 1.0, playing = true, slow = 3; let lock = NSLock()
            func count(_ op: String) -> Int { lock.lock(); defer { lock.unlock() }; return said.filter { $0 == op }.count } }
        let live = Live(), s = socket(AF_INET, SOCK_DGRAM, 0), old = Ableton.port
        var a = sockaddr_in(), n = socklen_t(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
        withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { p in XCTAssertEqual(Darwin.bind(s, p, n), 0); getsockname(s, p, &n) } }
        Ableton.port = UInt16(bigEndian: a.sin_port); defer { Ableton.port = old; shutdown(s, SHUT_RDWR); close(s) }
        Thread.detachNewThread {
            var buf = [UInt8](repeating: 0, count: 4096), from = sockaddr_in(), k = socklen_t(MemoryLayout<sockaddr_in>.size)
            while true {
                let got = withUnsafeMutablePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(s, &buf, buf.count, 0, $0, &k) } }
                guard got > 0, let q = try? JSONSerialization.jsonObject(with: Data(buf[0..<got])) as? [String: Any], let op = q["op"] as? String else { return }
                live.lock.lock(); live.said.append(op); var r: [String: Any]? = ["ok": true]
                switch op {
                case "track_add": r = nil                                               // busy loading
                case "track_settle": live.slow -= 1; if live.slow == 0 { live.there = true }; r = ["ok": true, "there": live.there]
                case "track_senders": r = ["ok": true, "tracks": live.there ? [["7", "Bass", 255, 12, [String]()]] : []]
                case "track_gains": r = ["ok": true, "gains": [["7", live.gain, live.gain > 0 ? "" : "group “Stems” is muted in Live"]]]
                case "track_clear": if live.playing { r = ["ok": false, "busy": true] } else { r = ["ok": true, "off": live.there ? 1 : 0]; live.there = false }
                default: break
                }
                live.lock.unlock()
                if let r, let d = try? JSONSerialization.data(withJSONObject: r) { _ = d.withUnsafeBytes { b in withUnsafePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(s, b.baseAddress, b.count, 0, $0, k) } } } }
            }
        }
        func soon(_ s: Double, _ f: () -> Bool) -> Bool { let end = Date() + s; while Date() < end { if f() { return true }; usleep(20_000) }; return f() }
        let t = Tracks(); t.tidies = true; t.rest = (0.4, 0.6, 0.2); t.start()
        let e = expectation(description: "added"); t.add("7") { XCTAssertNil($0); e.fulfill() }; wait(for: [e], timeout: 15)
        XCTAssertEqual(live.count("track_add"), 1); XCTAssertEqual(t.all.map(\.info.name), ["Bass"])
        live.lock.lock(); live.gain = 0; live.lock.unlock(); XCTAssertTrue(soon(5) { t.silent == [12: "group “Stems” is muted in Live"] }, "muted in Live")
        live.lock.lock(); live.gain = 1; live.lock.unlock(); XCTAssertTrue(soon(5) { t.silent.isEmpty })
        t.stop(); XCTAssertTrue(soon(5) { live.count("track_clear") >= 3 }); XCTAssertEqual(t.all.count, 1, "Live plays: it waits")
        t.start(); usleep(300_000); let so = live.count("track_clear"); usleep(700_000); XCTAssertEqual(live.count("track_clear"), so, "looked at again: they stay")
        t.stop(); live.lock.lock(); live.playing = false; live.lock.unlock()
        XCTAssertTrue(soon(5) { t.all.isEmpty })
        live.lock.lock(); live.there = true; live.lock.unlock(); XCTAssertTrue(soon(5) { !{ live.lock.lock(); defer { live.lock.unlock() }; return live.there }() }, "a set saved with them is opened"); t.start()
    }
}
