import Foundation

/// Gets to know every plugin on this Mac, one after another in the background: its parameters, what they say about its job
/// (Knowledge.swift) and where they are in its picture (KnobMap.swift). Follows by itself when pictures are taken, and goes on
/// where it stopped, because what is known already is kept until the plugin changes.
final class Study {
    struct Progress { var running = false; var done = 0; var total = 0; var current = "" }
    private let lock = NSLock()
    private var _progress = Progress()
    private var stopped = false, _again = false
    private var queue: [Plugin] = [], workers = 0
    var progress: Progress { lock.lock(); defer { lock.unlock() }; return _progress }

    /// The VST3 plugins that can be studied, one per family.
    static func plugins(_ library: Library?) -> [Plugin] {
        Set((library?.plugins ?? []).filter { $0.format == "VST3" }.map(\.family)).sorted().compactMap { RackBuilder.plugin($0, in: library) }
    }
    private static func has(_ p: Plugin, _ dir: URL, _ end: String) -> Bool { FileManager.default.fileExists(atPath: dir.appendingPathComponent(RackBuilder.cacheKey(p) + end).path) }
    /// Did not open: it is left alone until it is updated (the key holds the file's date) or the user asks, because each try can bring up its error window.
    static func skipped(_ p: Plugin, params: URL = RackBuilder.cacheDir, knobs: URL = KnobMap.dir) -> Bool { has(p, params, ".failed") || has(p, knobs, ".json.failed") }
    static func known(_ p: Plugin, params: URL = RackBuilder.cacheDir, knobs: URL = KnobMap.dir) -> Bool {
        skipped(p, params: params, knobs: knobs) || has(p, params, ".json") && has(p, knobs, ".json")
    }
    /// What surely works comes first: Live has opened it, or there is a picture of it. Otherwise the order stays (most used first).
    static func surestFirst(_ l: [Plugin], pictured: (String) -> Bool) -> [Plugin] {
        let sure = l.map { $0.inLive == true && $0.liveFailed != true || pictured($0.family) }
        return zip(l, sure).filter(\.1).map(\.0) + zip(l, sure).filter { !$0.1 }.map(\.0)
    }

    /// `busy`: true while pictures are taken; two windows at once would only slow each other down.
    /// `again`: those that did not open, once more with the user there. `gentle`: one at a time, because Live is running.
    func start(_ plugins: [Plugin], racks: RackBuilder, again: Bool = false, gentle: Bool = false, busy: @escaping () -> Bool) {
        lock.lock(); defer { lock.unlock() }
        if again { for p in plugins { RackBuilder.forgetFailure(p); KnobMap.forgetFailure(p) } }
        let waiting = Set(queue.map(\.path))
        let new = plugins.filter { !waiting.contains($0.path) && !Study.known($0) && !UADCheck.asleep($0) }
        guard !new.isEmpty else { return }
        queue += new
        _progress.total += new.count
        stopped = false
        _again = again
        _progress.running = true
        // two at a time: most of it is waiting for a plugin to draw
        while workers < (again || gentle ? 1 : 2) { workers += 1; DispatchQueue.global(qos: .utility).async { [self] in
            while let p = next() {
                while busy() || !CaptureMode.screenReady, !isStopped { Thread.sleep(forTimeInterval: 1) }
                if isStopped { if again { KnobMap.giveUp(p) }; continue }
                if UADCheck.asleep(p) { continue }      // switched off in the meantime
                // one try only, so that an error window comes up once
                if again { if KnobMap.find(p, quiet: true, inFront: true) == nil || racks.readParamsOnce(p) == nil { KnobMap.giveUp(p) } }
                else if racks.readParamsOnce(p) == nil { if !isStopped { KnobMap.giveUp(p) } }
                else if !isStopped { _ = KnobMap.find(p, quiet: true) }
                lock.lock(); _progress.done += 1; lock.unlock()
            }
        } }
    }
    private var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    private func next() -> Plugin? {
        lock.lock(); defer { lock.unlock() }
        if queue.isEmpty { workers -= 1; if workers == 0 { _progress = Progress() }; return nil }
        let p = queue.removeFirst()
        _progress.current = p.display.isEmpty ? p.name : p.display
        return p
    }
    func stop() {
        lock.lock(); stopped = true; let left = queue; queue = []; let again = _again; lock.unlock()
        if again { left.forEach(KnobMap.giveUp) }       // they stay skipped
        KnobMap.stopQuiet()
    }
}
