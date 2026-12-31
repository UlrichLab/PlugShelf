import Foundation
import SQLite3

/// Live's own index of its browser (~/Library/Application Support/Ableton/Live Database/Live-files-*.db): how often each plugin
/// was used, and what lies in the seven Collections. Only ever read – Live owns it, and it stays the original.
enum LiveFiles {
    struct Entry { var name: String, kind: Int, device: String, mask: Int, path: String }

    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Ableton/Live Database")
    static let prefs = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/Ableton")

    private static func changed(_ u: URL) -> Double {
        [u.path, u.path + "-wal"].compactMap { (try? FileManager.default.attributesOfItem(atPath: $0)[.modificationDate] as? Date)?.timeIntervalSince1970 }.max() ?? 0
    }

    /// The indexes of all installed versions of Live, the one used last first.
    static func databases(_ dir: URL = folder) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("Live-files-") && $0.pathExtension == "db" }
            .map { ($0, changed($0)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// Runs a query without ever writing. False when the index cannot be read (busy, or another layout).
    @discardableResult
    private static func read(_ db: URL, _ sql: String, _ row: (OpaquePointer) -> Void) -> Bool {
        // an index no Live has open has no "-wal" next to it; SQLite can then only read it as a file that does not change
        let still = !FileManager.default.fileExists(atPath: db.path + "-wal")
        guard var c = URLComponents(url: db, resolvingAgainstBaseURL: false) else { return false }
        c.queryItems = [URLQueryItem(name: "mode", value: "ro")] + (still ? [URLQueryItem(name: "immutable", value: "1")] : [])
        var h: OpaquePointer?, st: OpaquePointer?
        defer { sqlite3_finalize(st); sqlite3_close(h) }
        guard let uri = c.string, sqlite3_open_v2(uri, &h, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { return false }
        sqlite3_busy_timeout(h, 500)
        guard sqlite3_prepare_v2(h, sql, -1, &st, nil) == SQLITE_OK else { return false }
        var rc = sqlite3_step(st)
        while rc == SQLITE_ROW { row(st!); rc = sqlite3_step(st) }
        return rc == SQLITE_DONE
    }
    private static func text(_ st: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(st, i).map { String(cString: $0) } ?? "" }

    // MARK: how often

    /// Device -> its name and how often Live counts it as used. Every version counts for itself: the highest count is taken, not the sum.
    static func use(_ dbs: [URL] = databases()) -> [String: (name: String, n: Int)] {
        var out: [String: (name: String, n: Int)] = [:]
        for db in dbs {
            read(db, "SELECT device_id, use_count, name FROM files WHERE file_kind = 32768 AND use_count > 0") { st in
                let k = deviceKey(text(st, 0))
                let n = Int(sqlite3_column_int64(st, 1))
                if !k.isEmpty, n > out[k]?.n ?? 0 { out[k] = (text(st, 2), n) }
            }
        }
        return out
    }

    /// "device:vst3:audiofx:5653544b-6662-…" -> "vst35653544b6662…"; Audio Units carry three numbers instead of an id.
    static func deviceKey(_ id: String) -> String {
        let p = id.components(separatedBy: "?")[0].split(separator: ":").map(String.init)
        guard p.count >= 4, p[0] == "device" else { return "" }
        return key(format: p[1], uid: p[3...].joined(separator: ":"))
    }
    static func key(format: String, uid: String) -> String {
        guard !uid.isEmpty else { return "" }
        if format.lowercased() == "au" {
            // 1635085670 and "aufx" are the same four letters; the two sources name them in another order
            let four = uid.split(separator: ":").map { part -> String in
                guard let n = UInt32(part) else { return String(part) }
                return String(decoding: [24, 16, 8, 0].map { UInt8(n >> $0 & 255) }, as: UTF8.self)
            }
            return "au" + four.sorted().joined(separator: ":")
        }
        return format.lowercased() + uid.lowercased().filter { $0.isLetter || $0.isNumber }
    }
    static func key(_ p: Plugin) -> String { key(format: p.format, uid: p.uid) }

    // MARK: collections

    /// What lies in Live's Collections: bit k of `colors` stands for Collection k.
    static func entries(_ db: URL) -> [Entry]? {
        var out: [Entry] = [], parents: [Int64: (Int64, String)] = [:], own: [Int64] = []
        guard read(db, "SELECT parent_id, name, file_kind, device_id, colors FROM files WHERE colors > 1", { st in
            own.append(sqlite3_column_int64(st, 0))
            out.append(Entry(name: text(st, 1), kind: Int(sqlite3_column_int(st, 2)), device: text(st, 3), mask: Int(sqlite3_column_int(st, 4)), path: ""))
        }) else { return nil }
        // the folders above them, level by level
        var ask = Set(own)
        for _ in 0..<30 where !ask.isEmpty {
            var next = Set<Int64>()
            read(db, "SELECT file_id, parent_id, name FROM files WHERE file_id IN (\(ask.map(String.init).joined(separator: ",")))") { st in
                let up = sqlite3_column_int64(st, 1)
                parents[sqlite3_column_int64(st, 0)] = (up, text(st, 2))
                if up > 0 { next.insert(up) }
            }
            ask = next.subtracting(parents.keys)
        }
        for i in out.indices {
            var at = own[i], parts = [out[i].name], n = 0
            while let p = parents[at], n < 40 { parts.insert(p.1, at: 0); at = p.0; n += 1 }
            out[i].path = parts[0] == "/" ? "/" + parts.dropFirst().joined(separator: "/") : parts.joined(separator: "/")
        }
        return out
    }

    /// The names the user gave the seven Collections, from the settings of the version used last.
    static func names(_ dir: URL = prefs) -> [Int: String] {
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).map { $0.appendingPathComponent("Library.cfg") }
        guard let f = files.filter({ FileManager.default.fileExists(atPath: $0.path) }).max(by: { changed($0) < changed($1) }), let doc = try? XMLDocument(contentsOf: f, options: []) else { return [:] }
        var out: [Int: String] = [:]
        for case let e as XMLElement in (try? doc.nodes(forXPath: "//LabelInfo")) ?? [] {
            guard let uri = e.attribute(forName: "Uri")?.stringValue, uri.hasPrefix("color:colors="), let n = Int(uri.dropFirst(13)), (1...7).contains(n) else { continue }
            out[n] = e.attribute(forName: "DisplayName")?.stringValue ?? ""
        }
        return out
    }

    private static let lock = NSLock()
    private static var kept: (stamp: String, data: [[String: Any]])?

    /// The Collections with what PlugShelf can do with each entry: a plugin of the library, a device or rack Live loads, or only a name.
    static func collections(_ library: [Plugin], scanned: String) -> [[String: Any]] {
        guard let db = databases().first else { return [] }
        lock.lock(); defer { lock.unlock() }
        let stamp = "\(db.path) \(changed(db)) \(scanned)"
        if let kept, kept.stamp == stamp { return kept.data }
        // Live is writing just now: what was read last stays
        guard let all = entries(db) else { return kept?.data ?? [] }
        let out = sort(all, names: names(), library: library)
        kept = (stamp, out)
        return out
    }

    /// Puts a plugin (or a Max device by its path) into Collection `n` or takes it out. Nil when it worked, else what to tell the user.
    static func tag(_ plugins: [Plugin], family: String, load: String, path: String, n: Int, on: Bool, lib: URL?, db: URL?, version: String, backup: URL) -> String? {
        guard (1...7).contains(n), let lib, let db else { return "Live's User Library was not found" }
        if !path.isEmpty {
            let file = URL(fileURLWithPath: path).standardizedFileURL
            guard file.path.hasPrefix(lib.standardizedFileURL.path + "/"), FileManager.default.fileExists(atPath: file.path) else { return "Only devices in the User Library can go into a Collection from here" }
            let norm = file.path.precomposedStringWithCanonicalMapping
            return LiveTags.set(file: file, mask: entries(db)?.first { $0.path.precomposedStringWithCanonicalMapping == norm }?.mask ?? 0, n: n, on: on, backup: backup)
        }
        var rows: [Entry] = []
        guard read(db, "SELECT name, device_id, colors FROM files WHERE file_kind = 32768", { rows.append(Entry(name: text($0, 0), kind: 32768, device: text($0, 1), mask: Int(sqlite3_column_int($0, 2)), path: "")) }) else { return "Live's index cannot be read right now" }
        let (byId, byName) = families(plugins), want = plugins.first { $0.id == load }.map(key) ?? ""
        // in: the format PlugShelf loads; out: every format that lies in it
        let hit = on ? Array(rows.filter { !want.isEmpty && deviceKey($0.device) == want }.prefix(1))
            : rows.filter { $0.mask & (1 << n) != 0 && (byId[deviceKey($0.device)] ?? byName[Classify.key($0.name)]) == family } + rows.filter { !want.isEmpty && deviceKey($0.device) == want }
        guard !hit.isEmpty else { return "Live does not know this plugin yet" }
        let folder = LiveTags.pluginFolder(lib, version: version)
        for d in Dictionary(hit.map { ($0.device.components(separatedBy: "?")[0], $0.mask) }, uniquingKeysWith: { $0 | $1 }) {
            if let bad = LiveTags.set(device: d.key, mask: d.value, n: n, on: on, folder: folder, backup: backup) { return bad }
        }
        return nil
    }
    /// "13" for the version of Live used last.
    static func version(_ dir: URL = prefs) -> String {
        let all = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix("Live ") && FileManager.default.fileExists(atPath: $0.appendingPathComponent("Library.cfg").path) }
        guard let d = all.max(by: { changed($0.appendingPathComponent("Library.cfg")) < changed($1.appendingPathComponent("Library.cfg")) }) else { return "" }
        return String(d.lastPathComponent.dropFirst(5).prefix { $0.isNumber })
    }

    private static func families(_ library: [Plugin]) -> (byId: [String: String], byName: [String: String]) {
        var byId: [String: String] = [:], byName: [String: String] = [:]
        for p in library {
            let k = key(p)
            if !k.isEmpty { byId[k] = p.family }
            byName[Classify.key(p.name)] = p.family
        }
        return (byId, byName)
    }

    static func sort(_ all: [Entry], names: [Int: String], library: [Plugin]) -> [[String: Any]] {
        let (byId, byName) = families(library)
        return (1...7).compactMap { n -> [String: Any]? in
            var fams: [String] = [], items: [[String: Any]] = []
            for e in all where e.mask & (1 << n) != 0 {
                if e.kind == 32768 {
                    if let f = byId[deviceKey(e.device)] ?? byName[Classify.key(e.name)] { if !fams.contains(f) { fams.append(f) } } else { items.append(["name": e.name, "type": "plugin", "path": ""]) }
                    continue
                }
                let ext = (e.name as NSString).pathExtension.lowercased()
                let type = ["adg": "rack", "adv": "preset", "vstpreset": "preset", "aupreset": "preset", "amxd": "max", "als": "project"][ext] ?? (e.device.isEmpty ? "folder" : "device")
                // Live shows files in a Pack without their ending; the script tries both
                items.append(["name": type == "folder" || type == "device" ? e.name : (e.name as NSString).deletingPathExtension, "file": e.name, "type": type, "path": e.path, "instrument": e.device.contains(":instr:")])
            }
            let title = names[n] ?? ""
            if fams.isEmpty && items.isEmpty && title.isEmpty { return nil }
            items.sort { ($0["name"] as! String).localizedCaseInsensitiveCompare($1["name"] as! String) == .orderedAscending }
            return ["n": n, "name": title.isEmpty ? "Collection \(n)" : title, "families": fams, "items": items]
        }
    }
}
