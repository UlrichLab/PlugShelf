import Foundation

/// A program on this Mac that is also installed as a plugin.
struct Standalone: Codable {
    var name: String, path: String, vendor: String, bytes: Int64, bundleId: String
    /// The Audio Unit lies inside the app and goes with it.
    var holds: Bool

    /// The maker of the plugin an app belongs to, or nil. Its name has to be that of the plugin; a maker in front of it,
    /// "Plugin" behind the plugin's name, or a version number only the app has are no difference.
    static func maker(of app: String, id: String, in plugins: [String: [String]]) -> String? {
        let k = Classify.key(app), id = id.lowercased()
        guard !k.isEmpty, !id.hasPrefix("com.apple.") else { return nil }
        // several makers may have one of this name: the one the app says it is from
        if let l = plugins[k] ?? plugins[k + "plugin"] { return l.first { !$0.isEmpty && Classify.key(id).contains(Classify.key($0)) } ?? l.first }
        for (name, l) in plugins { if let v = l.first(where: { !$0.isEmpty && Classify.key($0) + name == k }) { return v } }
        let plain = String(k.reversed().drop { $0.isNumber }.reversed())
        return plain == k ? nil : plugins[plain]?.first { !$0.isEmpty && Classify.key(id).contains(Classify.key($0)) }
    }
    /// Every app in the folders for programs, not what lies inside of one.
    static func apps() -> [URL] {
        var out: [URL] = []
        func walk(_ dir: URL, _ depth: Int) {
            for u in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? [] {
                if u.pathExtension == "app" { out.append(u) }       // a link to an app is not a directory, but ends the same; it is left out below
                else if depth < 4, (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { walk(u, depth + 1) }
            }
        }
        for r in ["/Applications", NSHomeDirectory() + "/Applications"] { walk(URL(fileURLWithPath: r), 0) }
        return out.filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true }
    }
    static func holdsUnit(_ app: URL) -> Bool {
        let dir = app.appendingPathComponent("Contents/PlugIns")
        return ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).contains { x in
            guard x.pathExtension == "appex", let p = NSDictionary(contentsOf: x.appendingPathComponent("Contents/Info.plist")), let e = p["NSExtension"] as? [String: Any] else { return false }
            return (e["NSExtensionPointIdentifier"] as? String)?.hasPrefix("com.apple.AudioUnit") == true
        }
    }
}
