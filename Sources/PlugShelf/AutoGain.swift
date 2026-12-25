import Foundation

/// Auto Gain: two small effects of PlugShelf's own (Sources/Level) around a rack's effects. The first measures what
/// comes in, the second what comes out, and turns the difference back – while playing, without adding delay.
/// None of Live's own devices compares the level before and after a rack, so it takes a plugin.
enum AutoGain {
    static let file = "PlugShelf Level.vst3"
    static let cidIn = RackBuilder.bytes("504C554753484C464C45564C00000001")
    static let cidOut = RackBuilder.bytes("504C554753484C464C45564C00000002")
    static let macro = "Auto Gain"

    /// The plugin as it comes with the app (during development: where scripts/build.sh leaves it).
    static let source: URL? = {
        let inApp = Bundle.main.resourceURL?.appendingPathComponent(file)
        return [inApp, Paths.web.deletingLastPathComponent().appendingPathComponent("build/" + file)]
            .compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }()
    static var target: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Audio/Plug-Ins/VST3").appendingPathComponent(file)
    }
    private static func binary(_ bundle: URL) -> Data? { try? Data(contentsOf: bundle.appendingPathComponent("Contents/MacOS/PlugShelf Level")) }

    /// installed: the file is there; ready: Live has found it, so racks may use it.
    static func status() -> (installed: Bool, current: Bool, ready: Bool) {
        guard let have = binary(target) else { return (false, false, false) }
        let known = LiveDB.load()?[LiveDB.standard(target.path)]
        return (true, source.flatMap(binary) == have && !marked(target), (known?.entries.count ?? 0) >= 2)
    }

    /// A downloaded app carries macOS's "from the internet" mark on every file, and a copy keeps it. The user has allowed the app,
    /// but Live would be stopped from opening the plugin that came with it: so this one plugin, and nothing else, loses the mark.
    private static let mark = "com.apple.quarantine"
    private static func files(_ bundle: URL) -> [String] {
        [bundle.path] + (FileManager.default.enumerator(atPath: bundle.path)?.compactMap { ($0 as? String).map { bundle.path + "/" + $0 } } ?? [])
    }
    static func marked(_ bundle: URL) -> Bool { files(bundle).contains { getxattr($0, mark, nil, 0, 0, XATTR_NOFOLLOW) >= 0 } }
    static func unmark(_ bundle: URL) { for f in files(bundle) { removexattr(f, mark, XATTR_NOFOLLOW) } }

    static func install() -> [String: Any] {
        guard let source else { return ["ok": false, "msg": "Auto Gain is missing in this copy of PlugShelf"] }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            // next to it first, then swapped: never half a plugin where Live looks
            let new = target.deletingLastPathComponent().appendingPathComponent(".plugshelf-level-new")
            try? fm.removeItem(at: new)
            try fm.copyItem(at: source, to: new)
            unmark(new)
            // a new date, so that Live looks at it again even if it could not open it before
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: new.appendingPathComponent("Contents/MacOS/PlugShelf Level").path)
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: new.path)
            if fm.fileExists(atPath: target.path) { _ = try fm.replaceItemAt(target, withItemAt: new) } else { try fm.moveItem(at: new, to: target) }
            return ["ok": true, "msg": "Auto Gain is installed. Restart Live once so it finds it."]
        } catch {
            return ["ok": false, "msg": "Could not install Auto Gain: \(error.localizedDescription)"]
        }
    }

    static func remove() -> [String: Any] {
        guard FileManager.default.fileExists(atPath: target.path) else { return ["ok": true, "msg": "Auto Gain is not installed"] }
        do { try FileManager.default.trashItem(at: target, resultingItemURL: nil); return ["ok": true, "msg": "Auto Gain is in the Trash. Racks that have it still play, without levelling."] }
        catch { return ["ok": false, "msg": "Could not remove Auto Gain: \(error.localizedDescription)"] }
    }

    /// Worth it only where something can change the level – and not on a return, where the send sets the amount.
    static func fits(roles: [String], returns: Bool) -> Bool {
        !returns && roles.contains { !["inst", "meter", "tune", "width"].contains($0) }
    }

    /// The state the plugin reads: tag, version, the rack's number, on, trim, gain (little endian).
    static func state(link: UInt32, on: Bool) -> String {
        var d = Data("PSLV".utf8)
        for v in [1, link, Float(on ? 1 : 0).bitPattern, Float(0).bitPattern, Float(0).bitPattern] as [UInt32] { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        return d.map { String(format: "%02X", $0) }.joined()
    }

    /// Puts the pair around the effects (behind an instrument) and its switch on macro number `macro` (from 0).
    static func wrap(_ devices: [RackWriter.Device], macro: Int, on: Bool, link: UInt32 = .random(in: 1...0xFF_FFFF)) -> [RackWriter.Device] {
        var out = devices
        let s = state(link: link, on: on)
        out.insert(RackWriter.Device(cid: cidIn, processorState: s, controllerState: "", params: []), at: devices.first?.instrument == true ? 1 : 0)
        // behind parallel paths, if there are any
        out.append(RackWriter.Device(cid: cidOut, processorState: s, controllerState: "", params: [RackWriter.Mapping(paramId: 1, macro: macro, min: 0, max: 1)], path: ">"))
        return out
    }
}
