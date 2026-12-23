import Foundation

enum Paths {
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let u = base.appendingPathComponent("PlugShelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static var library: URL { support.appendingPathComponent("library.json") }
    static var user: URL { support.appendingPathComponent("user.json") }
    static var sizes: URL { support.appendingPathComponent("sizes-cache.json") }
    static var backups: URL { support.appendingPathComponent("backups", isDirectory: true) }

    /// The folder with index.html: inside the .app, or the project's web/ folder during development.
    static let web: URL = {
        if let r = Bundle.main.resourceURL?.appendingPathComponent("web"),
           FileManager.default.fileExists(atPath: r.appendingPathComponent("index.html").path) {
            return r
        }
        return findUp("web")
    }()

    /// CHANGELOG.md, shown in the app after an update.
    static let changes: URL = {
        if let r = Bundle.main.resourceURL?.appendingPathComponent("CHANGELOG.md"), FileManager.default.fileExists(atPath: r.path) { return r }
        return findUp("CHANGELOG.md")
    }()

    static let abletonScript: URL = {
        if let r = Bundle.main.resourceURL?.appendingPathComponent("ableton/PlugShelf"),
           FileManager.default.fileExists(atPath: r.appendingPathComponent("__init__.py").path) {
            return r
        }
        return findUp("ableton/PlugShelf")
    }()

    private static func findUp(_ rel: String) -> URL {
        var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<8 {
            let c = dir.appendingPathComponent(rel)
            if FileManager.default.fileExists(atPath: c.path) { return c }
            dir.deleteLastPathComponent()
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(rel)
    }
}

func writeAtomically(_ data: Data, to url: URL) {
    try? data.write(to: url, options: .atomic)
}

/// The user's own data (favourites, collections, racks, usage, settings).
/// Kept as plain JSON: the page owns its shape, the app only touches usage.
final class UserStore {
    private let lock = NSLock()
    /// Held while a state is taken and written, so an older state never lands on top of a newer one.
    private let writing = NSLock()
    private var doc: [String: Any]
    private let file: URL
    private let backups: URL

    static let defaults: [String: Any] = [
        "favs": [String](),
        "hidden": [String](),
        "collections": [[String: Any]](),
        "racks": [[String: Any]](),
        "usage": [String: Int](),
        "lastUsed": [String: Double](),
        "notes": [String: String](),
        "settings": [
            "prefer": ["VST3", "AU", "VST", "CLAP"],
            "zoom": 190,
            "showAAX": false,
        ] as [String: Any],
    ]

    init(file: URL = Paths.user, backups: URL = Paths.backups) {
        self.file = file
        self.backups = backups
        if let o = UserStore.read(file) {
            doc = UserStore.defaults.merging(o) { _, new in new }
            return
        }
        // The file is there but cannot be read (disk full, sudden power loss): keep it aside and take the newest good backup.
        let fm = FileManager.default
        guard fm.fileExists(atPath: file.path) else { doc = UserStore.defaults; return }
        try? fm.createDirectory(at: backups, withIntermediateDirectories: true)
        try? fm.copyItem(at: file, to: backups.appendingPathComponent("unreadable-\(Int(Date().timeIntervalSince1970)).json"))
        let saved = ((try? fm.contentsOfDirectory(atPath: backups.path)) ?? []).filter { $0.hasPrefix("user-") && $0.hasSuffix(".json") }.sorted(by: >)
        let good = saved.lazy.compactMap { UserStore.read(backups.appendingPathComponent($0)) }.first
        doc = UserStore.defaults.merging(good ?? [:]) { _, new in new }
    }

    private static func read(_ url: URL) -> [String: Any]? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    /// A whole user document as the page sends it; anything else (a request cut short, an empty object) must not replace the data.
    static func isWhole(_ o: [String: Any]) -> Bool {
        o["favs"] is [String] && o["collections"] is [[String: Any]] && o["racks"] is [[String: Any]] && o["settings"] is [String: Any]
    }

    func data() -> Data {
        lock.lock(); defer { lock.unlock() }
        return (try? JSONSerialization.data(withJSONObject: doc, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    /// False when the document is incomplete or could not be written; the page then tries again.
    @discardableResult
    func replace(with incoming: [String: Any]) -> Bool {
        guard UserStore.isWhole(incoming) else { return false }
        lock.lock()
        doc = UserStore.defaults.merging(incoming) { _, new in new }
        lock.unlock()
        return save()
    }

    /// Adds or removes one favourite (used by the iPad remote, which never writes the whole document).
    func setFav(_ key: String, _ on: Bool) -> [String] {
        lock.lock()
        var favs = doc["favs"] as? [String] ?? []
        favs.removeAll { $0 == key }
        if on { favs.append(key) }
        doc["favs"] = favs
        lock.unlock()
        save()
        return favs
    }

    /// Counts one load of a plugin family. Returns the new count and timestamp.
    func recordUse(_ family: String) -> (Int, Double) {
        lock.lock()
        var usage = doc["usage"] as? [String: Int] ?? [:]
        var last = doc["lastUsed"] as? [String: Double] ?? [:]
        let n = (usage[family] ?? 0) + 1
        let t = Date().timeIntervalSince1970 * 1000
        usage[family] = n
        last[family] = t
        doc["usage"] = usage
        doc["lastUsed"] = last
        lock.unlock()
        save()
        return (n, t)
    }

    /// The last day before today on which something was saved ("2026-12-23"), told by the daily backups.
    func lastDay(before today: Date = Date()) -> String? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let now = f.string(from: today)
        return ((try? FileManager.default.contentsOfDirectory(atPath: backups.path)) ?? [])
            .filter { $0.hasPrefix("user-") && $0.hasSuffix(".json") }
            .map { String($0.dropFirst(5).dropLast(5)) }
            .filter { $0.count == 10 && $0 < now }.max()
    }

    @discardableResult
    private func save() -> Bool {
        writing.lock(); defer { writing.unlock() }
        let d = data()
        guard (try? d.write(to: file, options: .atomic)) != nil else { return false }
        // One backup per day, the first save of that day.
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let b = backups.appendingPathComponent("user-\(f.string(from: Date())).json")
        if !FileManager.default.fileExists(atPath: b.path) {
            try? FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
            writeAtomically(d, to: b)
        }
        return true
    }
}
