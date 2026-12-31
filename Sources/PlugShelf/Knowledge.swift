import Foundation

/// What PlugShelf learns on this Mac over time: how often each plugin is used, and what a plugin does, read from its knobs.
/// Its own file next to user.json, so neither an update of PlugShelf nor a new version of Live (which starts to count anew) loses it.
/// Nothing of it leaves the Mac.
final class Knowledge {
    private let lock = NSLock()
    private let file: URL
    private var used: [String: Int]             // family -> uses, the highest count ever seen
    private var knobs: [String: [String]]       // the plugin's file and date -> jobs

    init(file: URL = Paths.support.appendingPathComponent("knowledge.json")) {
        self.file = file
        let o = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] ?? [:]
        used = o["used"] as? [String: Int] ?? [:]
        knobs = o["knobs"] as? [String: [String]] ?? [:]
    }

    /// Takes over new counts and the knobs read since, and answers with what the page needs.
    func update(_ library: [Plugin], live: [String: (name: String, n: Int)], cache: URL = RackBuilder.cacheDir) -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        let before = (used, knobs.count)
        // The formats of one plugin are counted apart. One that is gone (the Audio Unit, say) counts for the plugin of that name, if there is only one.
        var now: [String: Int] = [:]
        let byKey = Dictionary(library.map { (LiveFiles.key($0), $0.family) }, uniquingKeysWith: { a, _ in a })
        let byName = Dictionary(library.map { (Classify.key($0.name), Set([$0.family])) }, uniquingKeysWith: { $0.union($1) })
        for (k, u) in live {
            let same = byName[Classify.key(u.name)] ?? []
            if let f = byKey[k] ?? (same.count == 1 ? same.first : nil) { now[f, default: 0] += u.n }
        }
        for (f, n) in now where n > used[f] ?? 0 { used[f] = n }
        var jobs: [String: [String]] = [:]
        for p in library where p.format == "VST3" && p.kind == "fx" {
            let k = RackBuilder.cacheKey(p)
            if knobs[k] == nil, let d = try? Data(contentsOf: cache.appendingPathComponent(k + ".json")), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                knobs[k] = Knowledge.jobs((o["params"] as? [[String: Any]] ?? []).compactMap { $0["title"] as? String })
            }
            if let j = knobs[k], !j.isEmpty { jobs[p.family] = j }
        }
        if before.0 != used || before.1 != knobs.count, let d = try? JSONSerialization.data(withJSONObject: ["used": used, "knobs": knobs], options: [.sortedKeys]) { writeAtomically(d, to: file) }
        return ["used": used, "knobs": jobs]
    }

    /// What an effect does, told by its knobs alone. Says nothing rather than something wrong: checked against 400 plugins
    /// whose job is known, it speaks up for about one in five. The names are those in web/plugin-jobs.js.
    static func jobs(_ titles: [String]) -> [String] {
        let t = titles.map { $0.lowercased() }.filter { $0.range(of: #"^midi cc|^cc ?\d"#, options: .regularExpression) == nil }
        func n(_ re: String) -> Int { t.filter { $0.range(of: re, options: .regularExpression) != nil }.count }
        func has(_ re: String) -> Bool { t.contains { $0.range(of: re, options: .regularExpression) != nil } }
        let thr = n("thresh"), ratio = n(#"\bratio\b"#), freq = n(#"freq|\bhz\b"#), gain = n("gain|boost"), q = n(#"\bq\b|quality|band ?width"#)
        let back = has("feedback|regen|repeats"), mix = has("mix|wet|dry"), decay = has(#"decay|(rev(erb)?|room) ?(time|size)|\brt60"#)
        if has("retune") { return ["tune"] }
        if has("sibil|de-?ess"), freq < 6, ratio < 2, t.count < 60, !has(#"limit|enhanc|\beq\b"#) { return ["deess"] }
        if has("grain ?(size|density|rate)"), t.count < 200 { return ["grain"] }
        if thr >= 3, ratio >= 3, q < 3 { return ["multiband"] }
        if thr > 0, ratio > 0, has("attack"), !decay, !back, freq < 4, !has(#"\bpan\b|\brange\b|spread|ceiling|\beq\b"#) { return ["comp"] }
        if has("ceiling|out(put)? ceil|true ?peak"), ratio == 0, freq < 3, !has(#"drive|clip|satur|eq\b|tone|knee"#) { return ["limiter"] }
        if decay, mix, has(#"pre-?delay|diffus|early ?ref|reverb|\bsize\b"#), !(back && has(#"\btap\b|delay ?time"#)) { return ["reverb"] }
        if back, mix, !decay, has(#"delay|\btime\b|\btap\b|echo"#), !has("rate|stage|treble|presence|cab") { return ["delay"] }
        if freq >= 3, gain >= 3, q >= 2, thr == 0, !back, !decay, !has(#"comp|gate|ess\b|width|limit|mono"#) { return ["eq"] }
        if has("cut ?off"), has("reson"), t.count < 45, !back, !has(#"\bosc"#) { return ["filter"] }
        return []
    }
}
