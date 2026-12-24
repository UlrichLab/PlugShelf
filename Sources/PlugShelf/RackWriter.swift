import Compression
import Foundation

/// Writes an Ableton Live Audio Effect Rack preset (.adg): one chain with VST3 plugins in order and
/// up to 16 named macros mapped to plugin parameters.
///
/// The format follows a rack Live 12.4 saved itself:
/// - the rack is a GroupDevicePreset; its chain lives in BranchPresets/AudioEffectBranchPreset/DevicePresets,
/// - each plugin there is a bare Vst3Preset (plugin id, processor/controller state, parameter list),
/// - a mapping is a PluginParameterSettings entry with MacroControlIndex and a MidiControllerRange
///   in the parameter's own units (e.g. -60…0 dB for a threshold),
/// - every automation/modulation id and LomId is 0; Live assigns real ones on load.
enum RackWriter {
    struct Mapping {
        var paramId: UInt32
        var macro: Int
        var min: Double            // plain value at the macro's 0
        var max: Double            // plain value at the macro's 127
    }

    struct Device {
        var cid: [UInt8]           // 16 bytes
        var processorState: String // hex
        var controllerState: String
        var params: [Mapping]
        var instrument = false     // the first device of an Instrument Rack
        var stock: StockDevices.Unit? = nil   // one of Live's own devices instead of a plugin; `paramId` is then the knob's index
        var path = ""              // "" before the parallel paths, ">" behind them, else the id of the path it is in
        var name = ""              // shown as the device's title in Live (e.g. "EchoBoy · 30 ips Tape Echo")
    }

    /// One of several chains side by side: every path gets the same signal, their outputs are added up.
    struct Path {
        var id: String
        var name: String
        var gain: Double           // dB
        var macro: Int? = nil      // its level on a macro
        static let lowest = 0.0003162277571, highest = 1.99526238      // -70 … +6 dB, a chain's fader
        var level: Double { min(Path.highest, max(Path.lowest, pow(10, gain / 20))) }
        /// Where a macro has to stand for this level.
        var position: Double {
            let c = StockDevices.Curve.fader
            return min(127, max(0, (c.norm(level) - c.norm(Path.lowest)) / (c.norm(Path.highest) - c.norm(Path.lowest)) * 127))
        }
    }

    struct Macro {
        var name: String
        var value: Double          // 0...127
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func num(_ d: Double) -> String {
        if d == d.rounded() && abs(d) < 1e9 { return String(Int(d)) }
        return String(format: "%.10g", d)
    }

    private static func uidFields(_ cid: [UInt8]) -> String {
        (0..<4).map { i -> String in
            let b = cid.count == 16 ? Array(cid[i * 4..<i * 4 + 4]) : [0, 0, 0, 0]
            let u = UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3])
            return "<Fields.\(i) Value=\"\(Int32(bitPattern: u))\" />"
        }.joined()
    }

    /// Live wraps long hex blobs over lines; it reads them either way.
    private static func blob(_ hex: String) -> String {
        guard !hex.isEmpty else { return "" }
        var lines: [String] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 80, limitedBy: hex.endIndex) ?? hex.endIndex
            lines.append(String(hex[i..<j]))
            i = j
        }
        return "\n" + lines.joined(separator: "\n") + "\n"
    }

    private static func deviceXML(_ d: Device, index: Int) -> String {
        if let unit = d.stock { return unit.xml(index: index, macros: Dictionary(d.params.map { (Int($0.paramId), $0.macro) }, uniquingKeysWith: { a, _ in a })) }
        let params = d.params.enumerated().map { k, p in
            "<PluginParameterSettings Id=\"\(k)\"><Index Value=\"\(k)\" /><VisualIndex Value=\"\(k)\" /><ParameterId Value=\"\(p.paramId)\" />"
                + "<Type Value=\"PluginFloatParameter\" /><MacroControlIndex Value=\"\(p.macro)\" />"
                + "<MidiControllerRange><MidiControllerRange Id=\"0\"><Min Value=\"\(num(p.min))\" /><Max Value=\"\(num(p.max))\" /></MidiControllerRange></MidiControllerRange>"
                + "<LomId Value=\"0\" /></PluginParameterSettings>"
        }.joined()
        let uid = uidFields(d.cid)
        return "<Vst3Preset Id=\"\(index)\"><OverwriteProtectionNumber Value=\"3076\" /><MpeEnabled Value=\"2\" />"
            + "<MpeSettings><ZoneType Value=\"0\" /><FirstNoteChannel Value=\"1\" /><LastNoteChannel Value=\"15\" /></MpeSettings>"
            + "<ParameterSettings>\(params)</ParameterSettings>"
            + "<IsOn Value=\"true\" /><PowerMacroControlIndex Value=\"-1\" /><PowerMacroMappingRange><Min Value=\"64\" /><Max Value=\"127\" /></PowerMacroMappingRange>"
            + "<IsFolded Value=\"false\" /><StoredAllParameters Value=\"true\" /><DeviceLomId Value=\"0\" /><DeviceViewLomId Value=\"0\" />"
            + "<IsOnLomId Value=\"0\" /><ParametersListWrapperLomId Value=\"0\" /><Uid>\(uid)</Uid><DeviceType Value=\"\(d.instrument ? 1 : 2)\" />"
            + "<ProcessorState>\(blob(d.processorState))</ProcessorState><ControllerState>\(blob(d.controllerState))</ControllerState>"
            + "<Name Value=\"\(esc(d.name))\" /><PresetRef /></Vst3Preset>"
    }

    private static func keyMidi(_ macro: Int) -> String {
        "<KeyMidi><PersistentKeyString Value=\"\" /><IsNote Value=\"false\" /><Channel Value=\"16\" /><NoteOrController Value=\"\(macro)\" /><LowerRangeNote Value=\"-1\" /><UpperRangeNote Value=\"-1\" /><ControllerMapMode Value=\"0\" /></KeyMidi>"
    }

    /// `paths`: with two or more, the devices that name one stand side by side. What comes before or behind them stays in line;
    /// the paths then are a rack inside the rack, whose macros follow the outer ones, as Live does it itself.
    static func xml(name: String, annotation: String, devices: [Device], macros: [Macro], instrument: Bool = false, chainName: String = "", paths: [Path] = []) -> String {
        let one = Path(id: "", name: chainName, gain: 0)
        let body: String
        let before = devices.filter { $0.path.isEmpty }, behind = devices.filter { $0.path == ">" }
        if paths.count < 2 {
            body = group(annotation: annotation, macros: macros, branches: [(one, devices.enumerated().map { deviceXML($0.element, index: $0.offset) })], instrument: instrument)
        } else {
            let branches = paths.map { p in (p, devices.filter { $0.path == p.id }.enumerated().map { deviceXML($0.element, index: $0.offset) }) }
            if before.isEmpty && behind.isEmpty {
                body = group(annotation: annotation, macros: macros, branches: branches, instrument: false)
            } else {
                let inside = Set(devices.filter { d in paths.contains { $0.id == d.path } }.flatMap { d in d.params.map(\.macro) } + paths.compactMap(\.macro))
                let inner = group(annotation: "", macros: macros, branches: branches, instrument: false, index: before.count, follows: inside)
                body = group(annotation: annotation, macros: macros, branches: [(one, before.enumerated().map { deviceXML($0.element, index: $0.offset) } + [inner]
                    + behind.enumerated().map { deviceXML($0.element, index: before.count + 1 + $0.offset) })], instrument: instrument)
            }
        }
        // Live's own devices are written in the format of the Live they come from
        let header = devices.compactMap { $0.stock?.header }.first
            ?? "<Ableton MajorVersion=\"5\" MinorVersion=\"12.0_12402\" SchemaChangeCount=\"5\" Creator=\"Ableton Live 12.4.16\" Revision=\"e33287a1c79501580a1e0f9f907e320757d3be44\">"
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        \(header)
        \(body)
        </Ableton>

        """
    }

    /// One rack. `index`: its place in the chain of an outer rack; `follows`: the macros that move with the outer rack's.
    private static func group(annotation: String, macros: [Macro], branches: [(path: Path, devices: [String])], instrument: Bool, index: Int? = nil, follows: Set<Int> = []) -> String {
        let m = (0..<16).map { i in i < macros.count ? macros[i] : Macro(name: "Macro \(i + 1)", value: 0) }
        let target = "<AutomationTarget Id=\"0\"><LockEnvelope Value=\"0\" /></AutomationTarget><ModulationTarget Id=\"0\"><LockEnvelope Value=\"0\" /></ModulationTarget>"
        var r = "<LomId Value=\"0\" /><LomIdView Value=\"0\" /><IsExpanded Value=\"true\" /><BreakoutIsExpanded Value=\"false\" />"
        r += "<On><LomId Value=\"0\" /><Manual Value=\"true\" /><AutomationTarget Id=\"0\"><LockEnvelope Value=\"0\" /></AutomationTarget><MidiCCOnOffThresholds><Min Value=\"64\" /><Max Value=\"127\" /></MidiCCOnOffThresholds></On>"
        r += "<ModulationSourceCount Value=\"0\" /><ParametersListWrapper LomId=\"0\" /><Pointee Id=\"0\" /><LastSelectedTimeableIndex Value=\"0\" /><LastSelectedClipEnvelopeIndex Value=\"0\" />"
        r += "<LastPresetRef><Value /></LastPresetRef><LockedScripts /><IsFolded Value=\"false\" /><ShouldShowPresetName Value=\"true\" /><UserName Value=\"\" />"
        r += "<Annotation Value=\"\(esc(annotation))\" /><SourceContext><Value /></SourceContext><MpePitchBendUsesTuning Value=\"true\" /><ViewData Value=\"{}\" />"
        r += "<OverwriteProtectionNumber Value=\"3076\" /><Branches /><IsBranchesListVisible Value=\"\(branches.count == 1 && branches[0].path.name.isEmpty ? "false" : "true")\" /><IsReturnBranchesListVisible Value=\"false\" />"
        r += "<IsRangesEditorVisible Value=\"false\" /><AreDevicesVisible Value=\"true\" /><NumVisibleMacroControls Value=\"\(macros.count <= 8 ? 8 : 16)\" />"
        for (i, x) in m.enumerated() {
            r += "<MacroControls.\(i)><LomId Value=\"0\" />\(follows.contains(i) ? keyMidi(i) : "")<Manual Value=\"\(num(x.value))\" /><MidiControllerRange><Min Value=\"0\" /><Max Value=\"127\" /></MidiControllerRange>\(target)</MacroControls.\(i)>"
        }
        for (i, x) in m.enumerated() { r += "<MacroDisplayNames.\(i) Value=\"\(esc(x.name))\" />" }
        for i in 0..<16 { r += "<MacroDefaults.\(i) Value=\"-1\" />" }
        for i in 0..<16 { r += "<MacroAnnotations.\(i) Value=\"\" />" }
        for i in 0..<16 { r += "<ForceDisplayGenericValue.\(i) Value=\"false\" />" }
        r += "<AreMacroControlsVisible Value=\"true\" /><IsAutoSelectEnabled Value=\"false\" />"
        r += "<ChainSelector><LomId Value=\"0\" /><Manual Value=\"0\" /><MidiControllerRange><Min Value=\"0\" /><Max Value=\"127\" /></MidiControllerRange>\(target)</ChainSelector>"
        r += "<ChainSelectorRelativePosition Value=\"-1073741824\" /><ViewsToRestoreWhenUnfolding Value=\"0\" /><ReturnBranches /><BranchesSplitterProportion Value=\"0.5\" /><ShowBranchesInSessionMixer Value=\"false\" />"
        for i in 0..<16 { r += "<MacroColor.\(i) Value=\"-1\" />" }
        r += "<LockId Value=\"0\" /><LockSeal Value=\"0\" /><ChainsListWrapper LomId=\"0\" /><ReturnChainsListWrapper LomId=\"0\" /><MacroVariations><MacroSnapshots /></MacroVariations>"
        for i in 0..<16 { r += "<ExcludeMacroFromRandomization.\(i) Value=\"false\" />" }
        for i in 0..<16 { r += "<ExcludeMacroFromSnapshots.\(i) Value=\"false\" />" }
        r += "<AreMacroVariationsControlsVisible Value=\"false\" />"
        // An Instrument Rack (Live 12 saved one): three more settings, key/velocity zones on the chain.
        if instrument { r += "<ChainSelectorFilterMidiCtrl Value=\"false\" /><RangeTypeIndex Value=\"1\" /><ShowsZonesInsteadOfNoteNames Value=\"false\" />" }

        let branchTag = instrument ? "InstrumentBranchPreset" : "AudioEffectBranchPreset"
        let zones = instrument ? "<ZoneSettings><KeyRange><Min Value=\"0\" /><Max Value=\"127\" /><CrossfadeMin Value=\"0\" /><CrossfadeMax Value=\"127\" /></KeyRange>"
            + "<VelocityRange><Min Value=\"1\" /><Max Value=\"127\" /><CrossfadeMin Value=\"1\" /><CrossfadeMax Value=\"127\" /></VelocityRange></ZoneSettings>" : ""
        let branch = branches.enumerated().map { i, b in "<\(branchTag) Id=\"\(i)\"><Name Value=\"\(esc(b.path.name))\" /><IsSoloed Value=\"false\" /><DevicePresets>\(b.devices.joined())</DevicePresets>"
            + "<MixerPreset>\(mixer(b.path))</MixerPreset>"
            + "<BranchSelectorRange><Min Value=\"0\" /><Max Value=\"0\" /><CrossfadeMin Value=\"0\" /><CrossfadeMax Value=\"0\" /></BranchSelectorRange>"
            + "<SessionViewBranchWidth Value=\"55\" /><DocumentColorIndex Value=\"67\" /><AutoColored Value=\"true\" /><AutoColorScheme Value=\"0\" /><SourceContext />\(zones)</\(branchTag)>" }.joined()

        let groupTag = instrument ? "InstrumentGroupDevice" : "AudioEffectGroupDevice"
        return "<GroupDevicePreset\(index.map { " Id=\"\($0)\"" } ?? "")><OverwriteProtectionNumber Value=\"3076\" /><Device><\(groupTag) Id=\"0\">\(r)</\(groupTag)></Device>"
            + "<PresetRef /><BranchPresets>\(branch)</BranchPresets><ReturnBranchPresets /></GroupDevicePreset>"
    }

    /// A chain's mixer with the path's level, on a macro if it has one.
    private static func mixer(_ p: Path) -> String {
        guard p.gain != 0 || p.macro != nil else { return RackTemplates.chainMixer }
        return RackTemplates.chainMixer.replacingOccurrences(of: "<Volume><LomId Value=\"0\" /><Manual Value=\"1\" />",
            with: "<Volume><LomId Value=\"0\" />\(p.macro.map(keyMidi) ?? "")<Manual Value=\"\(num(p.level))\" />")
    }

    // MARK: gzip

    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    private static func crc32(_ d: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in d { c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }

    /// Live's presets are gzip files. NSData's "zlib" is a raw DEFLATE stream; wrap it.
    static func gzip(_ d: Data) -> Data? {
        guard let deflated = try? (d as NSData).compressed(using: .zlib) as Data else { return nil }
        var out = Data([0x1F, 0x8B, 0x08, 0x00, 0, 0, 0, 0, 0x00, 0x03])
        out.append(deflated)
        var crc = crc32(d).littleEndian, size = UInt32(truncatingIfNeeded: d.count).littleEndian
        out.append(Data(bytes: &crc, count: 4))
        out.append(Data(bytes: &size, count: 4))
        return out
    }
}
