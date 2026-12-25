import Foundation

/// Auto Gain: two small effects of PlugShelf's own (Sources/Level) around a rack's effects. The first measures what
/// comes in, the second what comes out, and turns the difference back – while playing, without adding delay.
/// None of Live's own devices compares the level before and after a rack, so it takes a plugin.
enum AutoGain {
    static let plugin = OwnPlugin(name: "PlugShelf Level", title: "Auto Gain", effects: 2)
    static var file: String { plugin.file }
    static let cidIn = RackBuilder.bytes("504C554753484C464C45564C00000001")
    static let cidOut = RackBuilder.bytes("504C554753484C464C45564C00000002")
    static let macro = "Auto Gain"

    static func status() -> (installed: Bool, current: Bool, ready: Bool) { plugin.status() }
    static func install() -> [String: Any] { plugin.install() }
    static func remove() -> [String: Any] { plugin.remove("Racks that have it still play, without levelling.") }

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
