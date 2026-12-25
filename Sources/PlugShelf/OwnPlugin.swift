import Foundation

/// A small plugin of PlugShelf's own that comes with the app and is copied to where Live looks.
struct OwnPlugin {
    let name: String                     // of the file and of the program in it
    let title: String                    // what the user knows it as
    let effects: Int                     // so many Live has to have found
    var file: String { name + ".vst3" }

    /// As it comes with the app (during development: where scripts/build.sh leaves it).
    var source: URL? {
        [Bundle.main.resourceURL?.appendingPathComponent(file), Paths.web.deletingLastPathComponent().appendingPathComponent("build/" + file)]
            .compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
    var target: URL { URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Audio/Plug-Ins/VST3").appendingPathComponent(file) }
    private func binary(_ bundle: URL) -> Data? { try? Data(contentsOf: bundle.appendingPathComponent("Contents/MacOS/" + name)) }

    /// The same without asking what Live has found, which takes longer.
    var here: (installed: Bool, current: Bool) { binary(target).map { (true, source.flatMap(binary) == $0 && !OwnPlugin.marked(target)) } ?? (false, false) }
    /// installed: the file is there; ready: Live has found it.
    func status() -> (installed: Bool, current: Bool, ready: Bool) {
        guard let have = binary(target) else { return (false, false, false) }
        let known = LiveDB.load()?[LiveDB.standard(target.path)]
        return (true, source.flatMap(binary) == have && !OwnPlugin.marked(target), (known?.entries.count ?? 0) >= effects)
    }

    /// A downloaded app carries macOS's "from the internet" mark on every file, and a copy keeps it. The user has allowed the app,
    /// but Live would be stopped from opening the plugin that came with it: so this one plugin, and nothing else, loses the mark.
    private static let mark = "com.apple.quarantine"
    private static func files(_ bundle: URL) -> [String] {
        [bundle.path] + (FileManager.default.enumerator(atPath: bundle.path)?.compactMap { ($0 as? String).map { bundle.path + "/" + $0 } } ?? [])
    }
    static func marked(_ bundle: URL) -> Bool { files(bundle).contains { getxattr($0, mark, nil, 0, 0, XATTR_NOFOLLOW) >= 0 } }
    static func unmark(_ bundle: URL) { for f in files(bundle) { removexattr(f, mark, XATTR_NOFOLLOW) } }

    func install() -> [String: Any] {
        guard let source else { return ["ok": false, "msg": "\(title) is missing in this copy of PlugShelf"] }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            // next to it first, then swapped: never half a plugin where Live looks
            let new = target.deletingLastPathComponent().appendingPathComponent("." + name.lowercased().replacingOccurrences(of: " ", with: "-") + "-new")
            try? fm.removeItem(at: new)
            try fm.copyItem(at: source, to: new)
            OwnPlugin.unmark(new)
            // a new date, so that Live looks at it again even if it could not open it before
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: new.appendingPathComponent("Contents/MacOS/" + name).path)
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: new.path)
            if fm.fileExists(atPath: target.path) { _ = try fm.replaceItemAt(target, withItemAt: new) } else { try fm.moveItem(at: new, to: target) }
            return ["ok": true, "msg": "\(title) is installed. Restart Live once so it finds it."]
        } catch {
            return ["ok": false, "msg": "Could not install \(title): \(error.localizedDescription)"]
        }
    }
    func remove(_ after: String) -> [String: Any] {
        guard FileManager.default.fileExists(atPath: target.path) else { return ["ok": true, "msg": "\(title) is not installed"] }
        do { try FileManager.default.trashItem(at: target, resultingItemURL: nil); return ["ok": true, "msg": "\(title) is in the Trash. \(after)"] }
        catch { return ["ok": false, "msg": "Could not remove \(title): \(error.localizedDescription)"] }
    }
}
