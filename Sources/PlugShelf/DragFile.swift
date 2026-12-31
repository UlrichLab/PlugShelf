import Foundation

/// A plugin as a file Live takes when it is dropped on a track: a .vstpreset with the state the plugin starts with.
enum DragFile {
    static let folder = Paths.support.appendingPathComponent("drag", isDirectory: true)

    /// `state`: what the plugin host noted about the plugin (see ParamsMode). Without a state there is no file:
    /// Live is never handed a preset with nothing in it.
    static func write(name: String, vendor: String, state: [String: Any]?, to folder: URL = folder) -> URL? {
        guard let cid = state?["cid"] as? String, cid.count == 32, cid.allSatisfy(\.isHexDigit),
              let comp = bytes(state?["proc"] as? String ?? ""), !comp.isEmpty, let cont = bytes(state?["ctrl"] as? String ?? "") else { return nil }
        let a = { (id: String, v: String) in "<Attribute id='\(id)' value='\(RackWriter.esc(v).replacingOccurrences(of: "'", with: "&apos;"))' type='string' flags='writeProtected'></Attribute>" }
        let info = "<?xml version='1.0' encoding='utf-8'?><MetaInfo>\(a("MediaType", "VstPreset"))\(a("PlugInName", name))\(a("PlugInVendor", vendor))</MetaInfo>"
        let file = folder.appendingPathComponent(RackBuilder.fileName(name) + ".vstpreset")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? KontaktBuilder.vstpreset(comp, cont: cont, classId: cid.uppercased(), info: info).write(to: file, options: .atomic)) != nil ? file : nil
    }

    static func bytes(_ hex: String) -> Data? {
        let h = Array(hex.utf8)
        guard h.count % 2 == 0 else { return nil }
        func n(_ c: UInt8) -> UInt8? { Character(UnicodeScalar(c)).hexDigitValue.map(UInt8.init) }
        var d = Data(capacity: h.count / 2)
        for i in stride(from: 0, to: h.count, by: 2) { guard let a = n(h[i]), let b = n(h[i + 1]) else { return nil }; d.append(a << 4 | b) }
        return d
    }
}
