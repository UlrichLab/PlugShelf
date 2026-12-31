import CryptoKit
import Foundation

/// Puts something into one of Live's seven Collections or takes it out. Live keeps them in small files ("Ableton Folder Info" in the
/// User Library) and takes a change over by itself within seconds. Its index is never written to.
enum LiveTags {
    /// One file per plugin, named after its device id the way Live does it (UUID version 5), so Live goes on with the same file.
    static func fileName(device: String) -> String { uuid5(uuid5([UInt8](repeating: 0, count: 16), "plugin"), device).name + ".xmp" }
    /// The file that describes the entries of a folder has the same name everywhere.
    static let folderFile = "dc66a3fa-0fe1-5352-91cf-3ec237e9ee90.xmp"

    private static func uuid5(_ space: [UInt8], _ text: String) -> [UInt8] {
        var b = Array(Insecure.SHA1.hash(data: Data(space) + Data(text.utf8)).prefix(16))
        b[6] = b[6] & 0x0f | 0x50; b[8] = b[8] & 0x3f | 0x80
        return b
    }

    /// Where the tags of plugins lie: newer versions of Live have a folder of their own.
    static func pluginFolder(_ lib: URL, version: String) -> URL {
        let info = lib.appendingPathComponent("Ableton Folder Info"), own = info.appendingPathComponent(version)
        return !version.isEmpty && FileManager.default.fileExists(atPath: own.path) ? own : info
    }

    /// A plugin: `mask` is what the index knows, for plugins without a file yet. Nil when it worked, else what to tell the user.
    static func set(device: String, mask: Int, n: Int, on: Bool, folder: URL, backup: URL) -> String? {
        change(folder.appendingPathComponent(fileName(device: device)), backup, format: "plugin-device", resource: "plugin") { d in
            let id = child(d, "deviceId") ?? add(d, "ablFR:deviceId")
            if id.stringValue != device { id.stringValue = device }
            colour(d, mask, n, on)
        }
    }
    /// A file in the User Library, a Max device for example.
    static func set(file: URL, mask: Int, n: Int, on: Bool, backup: URL) -> String? {
        change(file.deletingLastPathComponent().appendingPathComponent("Ableton Folder Info/" + folderFile), backup, format: "folder", resource: "folder") { d in
            let items = child(d, "items") ?? add(d, "ablFR:items"), bag = child(items, "Bag") ?? add(items, "rdf:Bag")
            let want = file.lastPathComponent.precomposedStringWithCanonicalMapping
            let known = kids(bag).first { child($0, "filePath")?.stringValue?.precomposedStringWithCanonicalMapping == want }
            let li = known ?? add(bag, "rdf:li")
            if known == nil {
                li.addAttribute(XMLNode.attribute(withName: "rdf:parseType", stringValue: "Resource") as! XMLNode)
                // composed: Live compares letter by letter, and a URL takes an "ä" apart
                add(li, "ablFR:filePath").stringValue = want
            }
            colour(li, mask, n, on)
        }
    }

    private static let empty = """
    <x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="XMP Core 6.0.0"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:ablFR="https://ns.ableton.com/xmp/fs-resources/1.0/" xmlns:xmp="http://ns.adobe.com/xap/1.0/"><dc:format>application/vnd.ableton.KIND</dc:format><ablFR:resource>RES</ablFR:resource><ablFR:platform>mac</ablFR:platform></rdf:Description></rdf:RDF></x:xmpmeta>
    """
    private static let lock = NSLock()

    /// Everything else in the file stays; the first version of each file is kept as a copy. A file that cannot be read is left alone.
    private static func change(_ at: URL, _ backup: URL, format: String, resource: String, _ edit: (XMLElement) -> Void) -> String? {
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default, there = fm.fileExists(atPath: at.path)
        let text = there ? try? String(contentsOf: at, encoding: .utf8) : empty.replacingOccurrences(of: "KIND", with: format).replacingOccurrences(of: "RES", with: resource)
        guard let text, let doc = try? XMLDocument(xmlString: text, options: []), let d = (try? doc.nodes(forXPath: "//*[local-name()='Description']"))?.first as? XMLElement else {
            return "Live's own file for this could not be read, so nothing was changed"
        }
        edit(d)
        do {
            if there {
                let copy = backup.appendingPathComponent(String(at.path.map { $0 == "/" ? "_" : $0 }.suffix(200)))
                try fm.createDirectory(at: backup, withIntermediateDirectories: true)
                if !fm.fileExists(atPath: copy.path) { try fm.copyItem(at: at, to: copy) }
            }
            try fm.createDirectory(at: at.deletingLastPathComponent(), withIntermediateDirectories: true)
            // without the "<?xml …" line, like Live's own
            try Data((doc.rootElement() ?? d).xmlString(options: .nodePrettyPrint).utf8).write(to: at, options: .atomic)
        } catch { return "The User Library cannot be written to: \(error.localizedDescription)" }
        return nil
    }

    private static func kids(_ e: XMLElement) -> [XMLElement] { (e.children ?? []).compactMap { $0 as? XMLElement } }
    private static func child(_ e: XMLElement, _ name: String) -> XMLElement? { kids(e).first { $0.localName == name } }
    @discardableResult private static func add(_ e: XMLElement, _ name: String) -> XMLElement { let x = XMLElement(name: name); e.addChild(x); return x }

    private static func colour(_ e: XMLElement, _ mask: Int, _ n: Int, _ on: Bool) {
        let old = child(e, "colors")
        // the file is ahead of the index for some seconds after a change
        var now = old.map { Set((child($0, "Bag").map(kids) ?? []).compactMap { Int($0.stringValue ?? "") }) } ?? Set((1...7).filter { mask & (1 << $0) != 0 })
        if on { now.insert(n) } else { now.remove(n) }
        let colors = old ?? add(e, "ablFR:colors")
        colors.setChildren(nil)
        let bag = add(colors, "rdf:Bag")
        for c in now.sorted() { add(bag, "rdf:li").stringValue = String(c) }
    }
}

private extension [UInt8] {
    var name: String {
        let h = map { String(format: "%02x", $0) }.joined()
        return [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { r in String(h.dropFirst(r.lowerBound).prefix(r.count)) }.joined(separator: "-")
    }
}
