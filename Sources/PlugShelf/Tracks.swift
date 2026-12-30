import CTracks
import Foundation

/// The tracks of Live next to its master. macOS hands out only the sum of what Live plays, so a small plugin at the end of a track,
/// "PlugShelf Track", writes a copy of its sound into shared memory (Sources/CTracks) and changes nothing. The script in Live puts it there.
final class Tracks {
    static let plugin = OwnPlugin(name: "PlugShelf Track", title: "PlugShelf Track", effects: 1)
    static let most = 8                                                 // so many are calculated at once
    /// `above`: the groups it is in.
    struct Info: Equatable { var id: String, name: String, color: Int, number: Int, above: [String] = [] }

    final class Track {
        let number: Int, strand = Strand()
        fileprivate(set) var info: Info
        /// Fader, mute and the groups above it, as Live has them now; and where the change has got to. The plugin hears the track before them.
        fileprivate var gain: Float = 1, at: Float = 1
        /// Nothing of it is heard: switched off in Live, itself or a group it is in, or turned all the way down.
        fileprivate(set) var silent: String?                                                                   // why; under the lock
        fileprivate var place = -1, read: UInt64 = 0, idle = 0.0, searched = Date.distantPast
        init(_ i: Info) { number = i.number; info = i }
    }
    private let work = DispatchQueue(label: "plugshelf.tracks", qos: .utility), care = DispatchQueue(label: "plugshelf.tracks.care", qos: .utility), lock = NSLock()
    private var _all: [Track] = [], _on: Set<Int> = [], _playing = false
    private var beat: DispatchSourceTimer?, last = DispatchTime.now(), detail = FilterBank.Detail.high      // on `work`
    private var turn = 0, pulse = 0                                                                                     // on `care`
    private var tidy: DispatchSourceTimer?                                                                    // on `care`
    private var watch: DispatchSourceTimer?                                                                  // on `care`
    /// The list is another one, or sound starts or ends. On any thread.
    var changed: (() -> Void)?

    var all: [Track] { lock.lock(); defer { lock.unlock() }; return _all }
    var playing: Bool { lock.lock(); defer { lock.unlock() }; return _playing }
    /// Only what is shown is calculated.
    var on: Set<Int> { get { lock.lock(); defer { lock.unlock() }; return _on } set { lock.lock(); _on = newValue; lock.unlock() } }

    func start() {
        care.async { [self] in
            tidy?.cancel(); tidy = nil
            guard watch == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: care)
            t.schedule(deadline: .now(), repeating: 0.5, leeway: .milliseconds(100)); t.setEventHandler { [weak self] in guard let self else { return }; if self.pulse % 6 == 0 { self.now() } else if self.playing { self.faders() }; self.pulse += 1 }; t.resume(); watch = t
        }
    }
    /// The app switches it on; tests do not touch the Live that is running.
    var tidies = false, rest = (first: 60.0, again: 60.0, busy: 15.0)
    /// The plugins are not to stay in the user's project. A minute after nobody looks any more they come off the tracks, and later as well
    /// whenever a set is opened that was saved with them. While Live plays it waits. On `care`.
    private func tidyUp(_ after: Double, deep: Bool) {
        guard tidies else { return }
        let t = DispatchSource.makeTimerSource(queue: care); t.schedule(deadline: .now() + after, leeway: .milliseconds(100))
        t.setEventHandler { [weak self] in
            guard let self, self.tidy != nil else { return }
            let off = self.clean(false, deep)
            self.tidyUp(off == false ? self.rest.busy : self.rest.again, deep: deep && off != true)
        }
        t.resume(); tidy?.cancel(); tidy = t
    }
    func begin() { care.async { [self] in tidies = true; if watch == nil { tidyUp(rest.first, deep: true) } } }
    func stop() { care.async { [self] in
        if watch != nil { tidyUp(rest.first, deep: true) }
        watch?.cancel(); watch = nil; work.async { [self] in beat?.cancel(); beat = nil; lock.lock(); _playing = false; lock.unlock() } } }
    func clear() { work.async { [self] in for t in all { t.strand.clear() } } }
    func use(_ d: FilterBank.Detail) { work.async { [self] in guard d != detail else { return }; detail = d; for t in all where t.strand.rate > 0 { t.strand.begin(t.strand.rate, d) } } }

    // MARK: which tracks

    private static func infos(_ r: [String: Any]) -> [Info]? {
        guard r["ok"] as? Bool == true, let l = r["tracks"] as? [[Any]] else { return nil }
        return l.compactMap { x in
            guard x.count >= 4, let id = x[0] as? String, let n = x[1] as? String, let c = x[2] as? Int, let k = x[3] as? Int else { return nil }
            return Info(id: id, name: n, color: c, number: k, above: x.count > 4 ? x[4] as? [String] ?? [] : [])
        }
    }
    /// Live has to look through all its tracks to answer. With none of ours among them, every twelve seconds is enough: + Track asks by itself.
    private func now() { turn += 1; if turn % 4 == 1 || !all.isEmpty { ask() } }
    /// On `care`. No answer (Live is loading something) changes nothing.
    @discardableResult
    private func ask() -> [Info]? {
        guard let l = Tracks.infos(Ableton.send(["op": "track_senders"], timeout: 1)) else { return nil }
        set(l); if !l.isEmpty { faders() }; return l
    }
    /// What is shown is what is heard. On `care`.
    private func faders() {
        // shortcut: panning, the crossfader and effects on a group are left out, when a track is compared that needs them
        guard let g = Ableton.send(["op": "track_gains"], timeout: 0.4)["gains"] as? [[Any]] else { return }
        level(Dictionary(g.compactMap { x in x.count >= 2 ? (x[0] as? String).flatMap { id in (x[1] as? Double).map { (id, Float($0)) } } : nil }) { a, _ in a },
              Dictionary(g.compactMap { x in x.count > 2 ? (x[0] as? String).flatMap { id in (x[2] as? String).map { (id, $0) } } : nil }) { a, _ in a })
    }
    func level(_ gains: [String: Float], _ why: [String: String] = [:]) {
        work.async { [self] in
            var new = false
            for t in all { if let g = gains[t.info.id], g.isFinite { t.gain = max(0, g); let s = g > 0 ? nil : why[t.info.id] ?? "muted in Live"; lock.lock(); if t.silent != s { t.silent = s; new = true }; lock.unlock() } }
            if new { changed?() }
        }
    }
    /// The tracks that are not heard at the moment, and why.
    var silent: [Int: String] { lock.lock(); defer { lock.unlock() }; return Dictionary(_all.compactMap { t in t.silent.map { (t.number, $0) } }) { a, _ in a } }
    func set(_ l: [Info]) {
        lock.lock()
        let old = _all
        _all = l.map { i in if let t = old.first(where: { $0.number == i.number }) { t.info = i; return t }; return Track(i) }
        let new = old.map(\.number) != _all.map(\.number) || zip(old, l).contains { $0.info != $1 }, any = !_all.isEmpty
        lock.unlock()
        work.async { [self] in
            if any, beat == nil {
                let t = DispatchSource.makeTimerSource(queue: work); last = .now()
                t.schedule(deadline: .now(), repeating: .milliseconds(11), leeway: .milliseconds(2)); t.setEventHandler { [weak self] in self?.tick() }; t.resume(); beat = t
            } else if !any { beat?.cancel(); beat = nil; lock.lock(); _playing = false; lock.unlock() }
        }
        if new { changed?() }
    }
    /// Every track of the set that has sound, for the menu; nil when Live does not answer.
    func list(_ done: @escaping ([Info]?, String) -> Void) {
        care.async {
            var out: [Info] = [], from = 0
            while true {
                var r = Ableton.send(["op": "track_list", "from": from], timeout: 1.5)
                if from == 0, r["ok"] as? Bool != true, (r["msg"] as? String ?? "").hasPrefix("Unknown command") {      // the script in Live is an older one
                    _ = Ableton.installScript(); r = Ableton.send(["op": "track_list", "from": from], timeout: 1.5)
                }
                guard let l = Tracks.infos(r) else { return done(nil, r["msg"] as? String ?? "Live does not answer") }
                out += l
                guard let more = r["more"] as? Int, more > from else { break }
                from = more
            }
            done(out, "")
        }
    }
    /// Puts the plugin at the end of a track; `done` gets nothing, or what went wrong.
    func add(_ id: String, _ done: @escaping (String?) -> Void) {
        care.async { [self] in
            let r = Ableton.send(["op": "track_add", "id": id], timeout: 3), until = Date() + 20
            // no answer is not a no: Live stands still while it loads, and does it afterwards
            guard r["ok"] as? Bool == true || r["offline"] as? Bool == true else { return done(r["msg"] as? String ?? "Live does not answer") }
            var heard = r["ok"] as? Bool == true
            while Date() < until {
                usleep(200_000)
                let s = Ableton.send(["op": "track_settle", "id": id, "last": false], timeout: 1.5)
                if s["ok"] as? Bool == true { heard = true }
                if s["there"] as? Bool == true { ask(); return done(nil) }
            }
            _ = Ableton.send(["op": "track_settle", "id": id], timeout: 1.5)
            done(heard ? "Live did not load PlugShelf Track. Restart Live once so it finds it." : r["msg"] as? String ?? "Live does not answer")
        }
    }
    /// Takes the plugin off all tracks. `now`: also while Live plays; `deep`: in racks as well, which is more work for Live. On `care`; false: not yet, nil: no answer.
    private func clean(_ now: Bool, _ deep: Bool) -> Bool? {
        let r = Ableton.send(["op": "track_clear", "now": now, "deep": deep], timeout: 2)
        guard r["ok"] as? Bool == true else { return r["busy"] as? Bool == true ? false : nil }
        if r["off"] as? Int != 0 || !all.isEmpty { ask() }; return true
    }
    func takeOff(_ done: @escaping (Bool) -> Void) { care.async { [self] in done(clean(true, true) == true) } }
    /// When PlugShelf ends. Without waiting for long: Live may be ending as well.
    func leave() { if !all.isEmpty { _ = Ableton.send(["op": "track_clear"], timeout: 0.8) } }
    func remove(_ id: String, _ done: @escaping (String?) -> Void) {
        care.async { [self] in
            let r = Ableton.send(["op": "track_remove", "id": id], timeout: 2)
            ask(); done(r["ok"] as? Bool == true ? nil : r["msg"] as? String ?? "Live does not answer")
        }
    }

    // MARK: sound, on `work`

    private func tick() {
        let now = DispatchTime.now(), dt = min(0.25, Double(now.uptimeNanoseconds - last.uptimeNanoseconds) / 1e9); last = now
        guard tracks_open() == 1 else { return }
        let use = on; var loud = false
        for t in all where use.contains(t.number) { if step(t, dt) { loud = true } }
        lock.lock(); let new = loud != _playing; _playing = loud; lock.unlock()
        if new { changed?() }
    }
    /// Reads what has arrived since the last time. True while there is something to see.
    private func step(_ t: Track, _ dt: Double) -> Bool {
        var number: UInt32 = 0, rate: UInt32 = 0, written: UInt64 = 0
        if t.place < 0 || tracks_at(Int32(t.place), &number, &rate, &written) == 0 || Int(number) != t.number {
            t.place = -1
            if t.searched.timeIntervalSinceNow < -0.3 {
                t.searched = Date()
                // the same number twice (a copied track, until the script has given it a new one): the one that plays
                var best: UInt64 = 0
                for i in 0..<tracks_places() where tracks_at(i, &number, &rate, &written) == 1 && Int(number) == t.number && (t.place < 0 || written > best) { t.place = Int(i); best = written }
                if t.place >= 0 { t.read = best }
            }
            if t.place < 0 { rate = 0 } else { _ = tracks_at(Int32(t.place), &number, &rate, &written) }
        }
        if rate > 0, Double(rate) != t.strand.rate { t.strand.begin(Double(rate), detail) }
        guard t.strand.rate > 0 else { return false }
        var heard = Strand.Heard.asleep
        if t.place >= 0, written > t.read || written < t.read {
            if written < t.read || written - t.read > 8192 { t.read = written - min(written, 1024) }      // too late: go on from now
            t.idle = 0
            while written > t.read {
                let n = Int(min(1024, written - t.read))
                var x = [Float](repeating: 0, count: 2 * n)
                guard tracks_read(Int32(t.place), t.read, &x, Int32(n)) == 1 else { t.read = written; break }
                t.read += UInt64(n)
                for i in 0..<n { t.at += (t.gain - t.at) * 0.002; x[2 * i] *= t.at; x[2 * i + 1] *= t.at }      // about 10 ms, without a click
                heard = t.strand.take(stride(from: 0, to: 2 * n, by: 2).map { x[$0] }, stride(from: 1, to: 2 * n, by: 2).map { x[$0] }, fresh: false)
            }
            return heard == .sound || heard == .quiet
        }
        // Live stops a plugin that has nothing to do: that is silence as well
        t.idle += dt
        // nothing new since the last look, 11 ms ago: it is as it was. In a pause that must not count as sound, or everything would start anew again and again
        guard t.idle > 0.1 else { return !t.strand.asleep }
        let n = min(2048, max(1, Int(dt * t.strand.rate))), none = [Float](repeating: 0, count: n)
        heard = t.strand.take(none, none, fresh: false)
        return heard == .quiet
    }
}
