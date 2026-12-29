import CryptoKit
import Foundation

/// A rack from the User Library, no matter who built it: its devices, what lies on its macros, and which settings
/// were moved away from where a fresh device has them. A rack is only read; changes go into a new file.
final class RackFile {
    struct Knob { var id: String; var title: String; var text: String; var was: String; var norm: Double; var weight: Double }
    struct Device {
        var node: XMLElement                 // the Vst3Preset, AuPreset or AbletonDevicePreset
        var name: String, kind: String       // vst3 | au | live | max | plugin
        var file = ""                        // of a Max device: its file, also when the user has renamed the device
        var cid = ""
        var branch = ""
        var top = true                       // in the outer rack, whose macros a new mapping can use
        var maps: [(id: String, title: String, macro: Int, from: Double, to: Double)] = []
    }

    let doc: XMLDocument
    let outer: XMLElement                    // the outer rack's device element, with the macros
    let kind: String                         // fx | inst | drum | midi
    /// Saved by Live 13, which stores knobs differently: devices written for Live 12 are not put in there.
    let newer: Bool
    private(set) var devices: [Device] = []
    private(set) var macros: [(name: String, value: Double)] = []
    private(set) var branches = 1

    private static func child(_ e: XMLElement?, _ path: String) -> XMLElement? {
        var e = e
        for p in path.split(separator: "/") { e = e?.elements(forName: String(p)).first }
        return e
    }
    private static func value(_ e: XMLElement?, _ path: String = "") -> String? { child(e, path)?.attribute(forName: "Value")?.stringValue }
    private static func number(_ e: XMLElement?, _ path: String = "") -> Double? {
        value(e, path).flatMap { $0 == "true" ? 1 : $0 == "false" ? 0 : Double($0) }
    }
    private static func text(_ v: Double) -> String { abs(v) < 0.005 ? "0" : v == v.rounded() || abs(v) >= 100 ? String(format: "%.0f", v) : String(format: abs(v) < 1 ? "%.2f" : "%.1f", v) }

    init?(_ url: URL) {
        guard let raw = try? Data(contentsOf: url), let s = RackInfo.gunzipString(raw), let d = try? XMLDocument(xmlString: s, options: []),
              let preset = d.rootElement()?.elements(forName: "GroupDevicePreset").first, let dev = RackFile.group(preset) else { return nil }
        doc = d; outer = dev
        newer = !(d.rootElement()?.attribute(forName: "MinorVersion")?.stringValue ?? "12").hasPrefix("12")
        let n = dev.name ?? ""
        kind = n.hasPrefix("Drum") ? "drum" : n.hasPrefix("Instrument") ? "inst" : n.hasPrefix("Midi") ? "midi" : "fx"
        for i in 0..<64 {
            guard let v = RackFile.number(RackFile.knob(dev, i), "Manual") else { break }
            macros.append((RackFile.value(dev, "MacroDisplayNames.\(i)") ?? "Macro \(i + 1)", v))
        }
        branches = RackFile.child(preset, "BranchPresets")?.childCount ?? 1
        walk(preset, follows: Dictionary(uniqueKeysWithValues: macros.indices.map { ($0, $0) }), top: true, branch: "")
    }

    private static func group(_ preset: XMLElement) -> XMLElement? {
        child(preset, "Device")?.children?.compactMap { $0 as? XMLElement }.first { ($0.name ?? "").hasSuffix("GroupDevice") }
    }
    /// A macro knob; Live 13 keeps them in a list of their own.
    private static func knob(_ rack: XMLElement, _ i: Int) -> XMLElement? { child(rack, "MacroControls.\(i)") ?? child(rack, "MacroControls/MacroControls.\(i)") }
    /// The macro an element is mapped to by Live itself.
    private static func macro(_ e: XMLElement) -> Int? {
        guard let k = e.elements(forName: "KeyMidi").first, value(k, "Channel") == "16", value(k, "IsNote") == "false" else { return nil }
        return value(k, "NoteOrController").flatMap(Int.init)
    }

    private func walk(_ preset: XMLElement, follows: [Int: Int], top: Bool, branch: String) {
        for b in RackFile.child(preset, "BranchPresets")?.children?.compactMap({ $0 as? XMLElement }) ?? [] {
            let name = RackFile.value(b, "Name") ?? ""
            for p in RackFile.child(b, "DevicePresets")?.children?.compactMap({ $0 as? XMLElement }) ?? [] {
                if p.name == "GroupDevicePreset", let g = RackFile.group(p) {
                    // a rack in the rack: its macros count when the outer ones move them
                    var inner: [Int: Int] = [:]
                    for i in 0..<64 { if let m = RackFile.knob(g, i).flatMap(RackFile.macro), let o = follows[m] { inner[i] = o } }
                    walk(p, follows: inner, top: false, branch: branch.isEmpty ? name : branch)
                } else if let d = device(p, follows: follows, top: top, branch: branch.isEmpty ? name : branch) { devices.append(d) }
            }
        }
    }

    private func device(_ p: XMLElement, follows: [Int: Int], top: Bool, branch: String) -> Device? {
        if p.name == "AbletonDevicePreset" {
            guard let e = RackFile.child(p, "Device")?.children?.compactMap({ $0 as? XMLElement }).first, let tag = e.name else { return nil }
            let max = tag.hasPrefix("MxDevice")
            var d = Device(node: p, name: max ? RackFile.maxName(e) : RackInfo.nativeNames[tag] ?? tag, kind: max ? "max" : "live", branch: branch, top: top)
            if max { d.file = d.name }
            if let u = RackFile.value(e, "UserName"), !u.isEmpty, max { d.name = u }
            for (path, x) in RackFile.settings(e) {
                guard let m = RackFile.macro(x), let o = follows[m] else { continue }
                let r = RackFile.child(x, "MidiControllerRange")
                d.maps.append((path, RackFile.title(path, x, d.name), o, RackFile.number(r, "Min") ?? RackFile.number(x, "MappingCurve/OutMin") ?? 0, RackFile.number(r, "Max") ?? RackFile.number(x, "MappingCurve/OutMax") ?? 1))
            }
            return d
        }
        guard let tag = p.name, tag.hasSuffix("Preset") else { return nil }
        var d = Device(node: p, name: RackFile.value(p, "Name") ?? "", kind: tag == "Vst3Preset" ? "vst3" : tag == "AuPreset" ? "au" : "plugin", branch: branch, top: top)
        if d.kind == "vst3" {
            d.cid = (0..<4).map { String(format: "%08x", UInt32(truncatingIfNeeded: Int64(RackFile.value(p, "Uid/Fields.\($0)") ?? "") ?? 0)) }.joined()
        }
        for s in RackFile.child(p, "ParameterSettings")?.elements(forName: "PluginParameterSettings") ?? [] {
            guard let id = RackFile.value(s, "ParameterId"), let m = RackFile.value(s, "MacroControlIndex").flatMap(Int.init), let o = follows[m] else { continue }
            let r = RackFile.child(s, "MidiControllerRange/MidiControllerRange")
            d.maps.append((id, "", o, RackFile.number(r, "Min") ?? 0, RackFile.number(r, "Max") ?? 1))
        }
        return d
    }

    private static func maxName(_ e: XMLElement) -> String {
        let file = value(e, "SourceContext/Value/BranchSourceContext/OriginalFileRef/FileRef/RelativePath") ?? (try? e.nodes(forXPath: ".//FileRef/RelativePath/@Value").compactMap(\.stringValue).first { $0.hasSuffix(".amxd") }) ?? ""
        return file.isEmpty ? "Max for Live device" : ((file as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    /// Every element with a value of its own, by its path below the device.
    private static func settings(_ e: XMLElement) -> [(path: String, node: XMLElement)] {
        var out: [(String, XMLElement)] = []
        func go(_ x: XMLElement, _ path: String) {
            for c in x.children?.compactMap({ $0 as? XMLElement }) ?? [] {
                guard let n = c.name, !["AutomationTarget", "ModulationTarget", "KeyMidi", "SourceContext", "LastPresetRef", "MappingCurve"].contains(n) else { continue }
                let id = c.attribute(forName: "Id")?.stringValue
                let p = (path.isEmpty ? "" : path + "/") + n + (n.hasPrefix("MxD") ? "#\(id ?? "")" : "")
                if c.elements(forName: "Manual").first != nil { out.append((p, c)) }
                go(c, p)
            }
        }
        go(e, "")
        return out
    }
    private static func title(_ path: String, _ x: XMLElement, _ device: String) -> String {
        if path.contains("MxD") { return value(x.parent as? XMLElement, "Name") ?? path }
        if let k = StockDevices.specs[device]?.knobs.first(where: { $0.path == path }) { return names[k.label] ?? k.label }
        let parts = path.split(separator: "/").map(String.init).filter { $0 != "ParameterA" }
        return parts.map { part in
            if part == "ParameterB" { return "(R)" }
            if part.hasPrefix("Bands."), let n = Int(part.dropFirst(6)) { return "Band \(n + 1)" }
            return part.replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: #"(?<=[a-z])(?=[A-Z])"#, with: " ", options: .regularExpression)
        }.joined(separator: " ")
    }
    private static let names = ["Thresh": "Threshold", "PreDly": "Pre-delay", "Reso": "Resonance", "HPF": "Low cut", "Mud": "Low mids", "LowFreq": "Low freq", "HighFreq": "High freq", "PresFreq": "Presence freq", "MudFreq": "Low mids freq", "MudQ": "Low mids Q", "PresQ": "Presence Q"]

    // MARK: what was changed

    /// Where a device of Live's has its knobs when it is fresh; empty when Live does not say it (only some have a file for it).
    private static let lock = NSLock()
    private static var fresh: [String: [String: Double]] = [:]
    private static func defaults(_ name: String) -> [String: Double] {
        lock.lock(); defer { lock.unlock() }
        if let f = fresh[name] { return f }
        var out: [String: Double] = [:]
        if let f = StockDevices.coreLibrary()?.appendingPathComponent("Defaults/Audio Effects/\(name).adv"), let d = try? Data(contentsOf: f), let s = RackInfo.gunzipString(d),
           let e = (try? XMLDocument(xmlString: s, options: []))?.rootElement()?.children?.compactMap({ $0 as? XMLElement }).first {
            for (p, x) in settings(e) { out[p] = number(x, "Manual") }
        }
        fresh[name] = out
        return out
    }

    private static func shown(_ v: Double, _ path: String, _ device: String) -> String {
        let shapes = ["Low cut 48", "Low cut 12", "Low shelf", "Bell", "Notch", "High shelf", "High cut 12", "High cut 48"]
        if device == "EQ Eight", path.hasSuffix("ParameterA/Mode"), shapes.indices.contains(Int(v)) { return shapes[Int(v)] }
        guard let k = StockDevices.specs[device]?.knobs.first(where: { $0.path == path }) else {
            return path.hasSuffix("Freq") || path.contains("Frequency") ? RackBuilder.hzText(v) : text(v)
        }
        switch k.scale {
        case .gain: return String(format: "%+.1f dB", 20 * log10(max(v, 1e-5)))
        case .percent: return "\(text(v * 100)) %"
        case .ms: return "\(text(v)) ms"
        case .steps(let l): return l.indices.contains(Int(v)) ? text(l[Int(v)]) : text(v)
        case .negativeRatio: return "\(text(1 / max(0.001, 1 + v))):1"
        case .same:
            if k.label.hasSuffix("Freq") || ["HPF", "Tone", "Cutoff", "BassMono"].contains(k.label), v >= 20 { return RackBuilder.hzText(v) }
            return text(v) + (["Low", "High", "Mud", "Presence", "Output", "Thresh", "Gain", "Drive", "Ceiling"].contains(k.label) ? " dB" : "")
        }
    }

    struct Reading { var set: [String: (Double, String)] = [:]; var notes: [String] = []; var maps: [(title: String, text: String, macro: Int)] = []; var changed: [Knob] = []; var known = true }

    static func plugin(_ cid: String, _ lib: Library?) -> Plugin? {
        cid.isEmpty ? nil : lib?.plugins.first { $0.format == "VST3" && $0.uid.lowercased().filter(\.isHexDigit) == cid }
    }

    /// A device as it stands in this rack. `role` says which of its knobs count when another plugin takes its place.
    func read(_ i: Int, role: String, builder: RackBuilder, library: Library?) -> Reading {
        let d = devices[i]
        var out = Reading()
        func at(_ m: (id: String, title: String, macro: Int, from: Double, to: Double)) -> Double { m.from + (macros.indices.contains(m.macro) ? macros[m.macro].value / 127 : 0) * (m.to - m.from) }
        if d.kind == "live" || d.kind == "max" {
            guard let e = RackFile.child(d.node, "Device")?.children?.compactMap({ $0 as? XMLElement }).first else { return out }
            let base = d.kind == "live" ? RackFile.defaults(d.name) : [:], specs = StockDevices.specs[d.name]?.knobs ?? []
            out.known = d.kind == "max" || !base.isEmpty
            for (path, x) in RackFile.settings(e) {
                guard path != "On", let v = RackFile.number(x, "Manual") else { continue }
                let title = RackFile.title(path, x, d.name), par = x.parent as? XMLElement
                let label = { (v: Double) in d.kind == "max" ? RackFile.text(v) : RackFile.shown(v, path, d.name) }
                if let m = d.maps.first(where: { $0.id == path }) { out.maps.append((title, label(v), m.macro)); continue }
                let was = d.kind == "max" ? RackFile.number(par, "Default") : base[path], spec = specs.first { $0.path == path }
                if d.kind == "max", RackFile.value(par, "IsStored") == "false" { continue }
                // Live does not tell where this device starts: its main knobs are offered, nothing is called changed
                guard let was else { if d.kind == "live", let spec, spec.curve != nil, !spec.ask, spec.switchOn == nil { out.changed.append(Knob(id: path, title: title, text: label(v), was: "", norm: 0, weight: 0.5)) }; continue }
                let span = max(abs((RackFile.number(par, "MaxValue") ?? spec?.hi ?? was) - (RackFile.number(par, "MinValue") ?? spec?.lo ?? 0)), 1e-6)
                if abs(v - was) > max(1e-4 * span, 1e-6 * abs(was)) { out.changed.append(Knob(id: path, title: title, text: label(v), was: label(was), norm: 0, weight: (path.contains("MxDFloat") ? 1 : spec == nil ? 0 : 2) + min(1, abs(v - was) / span))) }
            }
            // a band that is off or flat changes nothing
            if d.name == "EQ Eight" {
                func on(_ p: String) -> Bool {
                    guard let r = p.range(of: #"^Bands\.\d"#, options: .regularExpression) else { return true }
                    let v = { (n: String) in RackFile.number(e, String(p[r]) + "/ParameterA/\(n)/Manual") ?? 0 }
                    return v("IsOn") == 1 && (v("Gain") != 0 || [0, 1, 6, 7].contains(v("Mode")))
                }
                out.changed.removeAll { !on($0.id) || $0.id.hasSuffix("IsOn") || $0.id.contains("ParameterB") && RackFile.number(e, "Mode") == 0 }
                let bands = (0..<8).compactMap { b -> RackBuilder.EQBand? in
                    let v = { (n: String) in RackFile.number(e, "Bands.\(b)/ParameterA/\(n)/Manual") ?? 0 }
                    guard v("IsOn") == 1 else { return nil }
                    let shape: RackBuilder.EQBand.Shape = [0, 1].contains(v("Mode")) ? .lowCut : v("Mode") == 2 ? .lowShelf : v("Mode") == 5 ? .highShelf : v("Mode") > 5 ? .highCut : .bell
                    if v("Gain") == 0, shape != .lowCut, shape != .highCut { return nil }
                    return RackBuilder.EQBand(shape: shape, hz: v("Freq"), gain: v("Gain"), q: shape == .bell ? v("Q") : nil)
                }
                (out.set, out.notes) = RackBuilder.startValues(bands)
            } else {
                for k in specs { if let v = RackFile.number(e, k.path + "/Manual"), let s = RackFile.unstore(k, v) { out.set[k.label] = s } }
            }
        } else if d.kind == "vst3", let p = RackFile.plugin(d.cid, library), !p.name.lowercased().contains("kontakt"), let new = builder.readParams(p) {
            // the plugin is opened with the rack's own state, away from Live, and compared with a fresh one
            let bands = ["eq", "dyneq", "preamp"].contains(role)
            var ps = (new["params"] as? [[String: Any]]) ?? []
            let start = Dictionary(ps.map { (RackBuilder.pid($0), $0) }, uniquingKeysWith: { a, _ in a })
            let hex = (RackFile.child(d.node, "ProcessorState")?.stringValue ?? "").filter(\.isHexDigit)
            if !hex.isEmpty {
                let bytes = Data(RackBuilder.bytes(hex)), name = SHA256.hash(data: bytes).prefix(12).map { String(format: "%02x", $0) }.joined()
                let f = RackBuilder.cacheDir.appendingPathComponent(name + ".plugshelfstate")
                if !FileManager.default.fileExists(atPath: f.path) { try? bytes.write(to: f, options: .atomic) }
                if let now = builder.readParams(p, preset: f.path, bands: bands)?["params"] as? [[String: Any]] { ps = now } else { out.known = false }
            } else if bands { ps = (builder.readParams(p, bands: true)?["params"] as? [[String: Any]]) ?? ps }
            func n(_ q: [String: Any], _ k: String) -> Double { (q[k] as? NSNumber)?.doubleValue ?? 0 }
            var now: [UInt32: String] = [:]
            for m in d.maps {
                guard let id = UInt32(m.id), let q = ps.first(where: { RackBuilder.pid($0) == id }) else { continue }
                let v = at(m), t = RackFile.label(q, plain: v)
                now[id] = t
                // a switch or a frequency that stays put belongs to its macro, but does not turn
                if m.from != m.to { out.maps.append((q["title"] as? String ?? "", t, m.macro)) }
            }
            let mapped = Set(d.maps.compactMap { UInt32($0.id) })
            for q in ps {
                let id = RackBuilder.pid(q), t = q["title"] as? String ?? "", fl = Int(n(q, "flags"))
                guard !mapped.contains(id), fl & 1 != 0, fl & (2 | 16 | 32768 | 65536) == 0, let was = start[id], abs(n(q, "cur") - n(was, "cur")) > 1e-3, n(q, "pmin") != n(q, "pmax"),
                      t.range(of: #"^$|\bcc ?#?\d|midi|after ?touch|pitch ?bend|bypass|^gui |window|meter|preset|program"#, options: [.regularExpression, .caseInsensitive]) == nil else { continue }
                let steps = Int(n(q, "steps"))
                // a shell that names its knobs only once something is in it: no fresh value to compare with
                if was["title"] as? String != t {
                    if steps == 0 || steps >= 12 { out.changed.append(Knob(id: String(id), title: t, text: q["text"] as? String ?? "", was: "", norm: n(q, "cur"), weight: 0.5)) }
                    continue
                }
                out.changed.append(Knob(id: String(id), title: t, text: q["text"] as? String ?? "", was: was["text"] as? String ?? "", norm: n(q, "cur"), weight: (steps == 0 || steps >= 12 ? 1 : 0) + abs(n(q, "cur") - n(was, "cur"))))
            }
            let label = { (q: [String: Any]) in now[RackBuilder.pid(q)] ?? q["text"] as? String ?? "" }
            if bands { (out.set, out.notes) = RackBuilder.startValues(RackBuilder.readBands(ps, text: label)) }
            if role != "eq" && role != "dyneq" {
                var used = Set<UInt32>()
                for (l, pats) in RackBuilder.macroSpecs[role] ?? [] where RackBuilder.eqBands[l] == nil {
                    guard let q = RackBuilder.match(ps, pats + (RackBuilder.more[l] ?? []), used, stepped: true) else { continue }
                    used.insert(RackBuilder.pid(q))
                    if let v = RackFile.quantity(label(q)) { out.set[l] = v }
                }
            }
        } else { out.known = false }
        out.changed.sort { $0.weight > $1.weight }
        if out.changed.count > 40 { out.changed = Array(out.changed.prefix(40)) }
        return out
    }

    /// What a plugin shows at a plain value, from its sampled labels.
    private static func label(_ q: [String: Any], plain v: Double) -> String {
        let s = (q["samples"] as? [[Any]] ?? []).compactMap { x -> (String, Double)? in x.count > 2 ? (x[1] as? String).flatMap { t in (x[2] as? NSNumber).map { (t, $0.doubleValue) } } : nil }
        return s.min { abs($0.1 - v) < abs($1.1 - v) }?.0 ?? text(v)
    }
    /// "-12.0 dB" → -12, dB. Labels without a unit stay without one.
    static func quantity(_ t: String) -> (Double, String)? {
        guard let r = t.range(of: #"^\s*[-+]?\d+(\.\d+)?"#, options: .regularExpression), let v = Double(t[r].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "+", with: "")) else { return nil }
        let u = t[r.upperBound...].trimmingCharacters(in: .whitespaces).lowercased()
        return (v, u.hasPrefix("db") ? "dB" : u.hasPrefix("ms") ? "ms" : u.hasPrefix("s") ? "s" : u.hasPrefix("%") ? "%" : u.hasPrefix("k") ? "kHz" : u.hasPrefix("hz") ? "Hz" : "")
    }
    private static func unstore(_ k: StockDevices.Knob, _ v: Double) -> (Double, String)? {
        func r(_ x: Double) -> Double { (x * 100).rounded() / 100 }
        switch k.scale {
        case .percent: return (r(v * 100), "%")
        case .gain: return (r(20 * log10(max(v, 1e-5))), "dB")
        case .ms: return (r(v), "ms")
        case .steps(let l): return l.indices.contains(Int(v)) ? (l[Int(v)], "") : nil
        case .negativeRatio: return (r(1 / max(0.001, 1 + v)), "")
        case .same: return v > 1e30 ? nil : (r(v), ["Freq", "HPF", "Tone", "Cutoff"].contains { k.label.hasSuffix($0) } ? "Hz" : ["Attack", "Release"].contains(k.label) ? "ms" : ["Low", "High", "Mud", "Presence", "Output", "Thresh", "Gain", "Drive", "Ceiling"].contains(k.label) ? "dB" : "")
        }
    }

    // MARK: changing a copy

    private func setMacro(_ i: Int, name: String?, value: Double?) {
        if let name { RackFile.child(outer, "MacroDisplayNames.\(i)")?.setAttributesWith(["Value": name]); macros[i].name = name }
        if let value { RackFile.child(RackFile.knob(outer, i), "Manual")?.setAttributesWith(["Value": StockDevices.Unit.text(value)]); macros[i].value = value }
        if let v = RackFile.child(outer, "NumVisibleMacroControls"), (RackFile.number(v) ?? 8) <= Double(i) { v.setAttributesWith(["Value": String((i / 8 + 1) * 8)]) }
    }
    /// Macros nothing hangs on; a path's level or a chain selector counts as well.
    private func freeMacros() -> [Int] {
        var used = Set(devices.flatMap { $0.maps.map(\.macro) })
        for n in (try? doc.rootElement()?.nodes(forXPath: ".//KeyMidi/NoteOrController/@Value | .//MacroControlIndex/@Value | .//PowerMacroControlIndex/@Value")) ?? [] { if let v = n.stringValue.flatMap(Int.init), v >= 0 { used.insert(v) } }
        return macros.indices.filter { !used.contains($0) }
    }

    /// Puts another device in the place of one, with the same values; its knobs take over the macros of the old one.
    /// A macro that also moves other devices stays as it is: the new device then only gets the value.
    func swap(_ i: Int, for new: (device: RackWriter.Device, macros: [RackWriter.Macro], prefix: String, notes: [String])) -> Bool {
        guard devices.indices.contains(i), devices[i].top, let parent = devices[i].node.parent as? XMLElement else { return false }
        let old = devices[i], others = Set(devices.enumerated().filter { $0.offset != i }.flatMap { $0.element.maps.map(\.macro) })
        var own = Array(Set(old.maps.filter { $0.from != $0.to }.map(\.macro))).filter { !others.contains($0) }.sorted()
        var place: [Int: Int] = [:]                                              // the new device's macro → the rack's
        let label = { (m: RackWriter.Macro) in m.name.hasPrefix(new.prefix + " ") ? String(m.name.dropFirst(new.prefix.count + 1)) : m.name }
        for (k, m) in new.macros.enumerated() { if let hit = own.firstIndex(where: { macros[$0].name.hasSuffix(label(m)) }) { place[k] = own.remove(at: hit) } }
        let kept = Set(place.values)
        old.node.detach()
        devices[i].maps = []
        var free = own + freeMacros().filter { !own.contains($0) && !kept.contains($0) }
        for k in new.macros.indices where place[k] == nil && !free.isEmpty { place[k] = free.removeFirst() }
        for m in own where !place.values.contains(m) { setMacro(m, name: "Macro \(m + 1)", value: 0) }
        var d = new.device
        let hold = place.values.first ?? 0
        if d.stock != nil { d.params = d.params.compactMap { p in place[p.macro].map { var q = p; q.macro = $0; return q } } }
        else {
            d.params = d.params.map { p in
                var q = p
                if let m = place[p.macro] { q.macro = m } else {                 // no macro left: the value alone, the same at both ends
                    let v = p.min + new.macros[p.macro].value / 127 * (p.max - p.min)
                    q.min = v; q.max = v; q.macro = hold
                }
                return q
            }
        }
        for (k, m) in place { setMacro(m, name: kept.contains(m) ? nil : new.macros[k].name, value: new.macros[k].value) }
        guard let id = Int(old.node.attribute(forName: "Id")?.stringValue ?? "0"),
              let x = (try? XMLDocument(xmlString: RackWriter.deviceXML(d, index: id), options: []))?.rootElement() else { return false }
        x.detach()
        parent.insertChild(x, at: min(old.node.index < 0 ? 0 : at(parent, id), parent.childCount))
        devices[i].node = x
        devices[i].maps = d.params.filter { $0.min != $0.max }.map { (String($0.paramId), "", $0.macro, $0.min, $0.max) }
        return true
    }
    private func at(_ parent: XMLElement, _ id: Int) -> Int {
        parent.children?.firstIndex { Int(($0 as? XMLElement)?.attribute(forName: "Id")?.stringValue ?? "") ?? -1 > id } ?? parent.childCount
    }

    /// Changed settings that can go on a free macro, taking turns across the devices.
    func offers(_ reads: [Int: Reading]) -> [(device: Int, knob: Knob, macro: Int)] {
        var free = freeMacros(), out: [(Int, Knob, Int)] = [], round = 0
        let lists = reads.filter { devices[$0.key].top }.sorted { $0.key < $1.key }.map { i, r in (i, r.changed.filter { can(i, $0) }) }
        while !free.isEmpty, lists.contains(where: { $0.1.count > round }) {
            for (i, l) in lists where l.count > round && !free.isEmpty { out.append((i, l[round], free.removeFirst())) }
            round += 1
        }
        return out
    }
    private func can(_ i: Int, _ k: Knob) -> Bool {
        devices[i].kind == "max" && k.id.contains("MxDFloat") || !newer && devices[i].kind == "vst3" || !newer && devices[i].kind == "live" && StockDevices.specs[devices[i].name]?.knobs.contains { $0.path == k.id && $0.curve != nil } == true
    }

    /// Puts them there; every knob stays where it stands.
    func put(_ l: [(device: Int, knob: Knob, macro: Int)], builder: RackBuilder, library: Library?) {
        for (i, k, m) in l {
            let d = devices[i], name = RackBuilder.shortTitle(k.title)
            // Max for Live moves evenly from the smallest to the largest value
            if d.kind == "max", let e = RackFile.child(d.node, "Device")?.children?.compactMap({ $0 as? XMLElement }).first, let x = RackFile.settings(e).first(where: { $0.path == k.id })?.node,
               let man = x.elements(forName: "Manual").first, let v = RackFile.number(man), let par = x.parent as? XMLElement, let lo = RackFile.number(par, "MinValue"), let hi = RackFile.number(par, "MaxValue"), hi > lo {
                let curve = RackFile.child(x, "MappingCurve"), T = StockDevices.Unit.text
                guard let a = RackFile.child(x, "MidiControllerRange/Min") ?? RackFile.child(curve, "OutMin"), let b = RackFile.child(x, "MidiControllerRange/Max") ?? RackFile.child(curve, "OutMax"),
                      curve == nil || RackFile.child(curve, "Breakpoints")?.childCount ?? 0 <= 2 else { continue }
                x.elements(forName: "KeyMidi").forEach { $0.detach() }
                x.insertChild(StockDevices.Unit.key(m), at: RackFile.child(x, "LomId").map { $0.index + 1 } ?? 0)
                a.setAttributesWith(["Value": T(lo)]); b.setAttributesWith(["Value": T(hi)])
                setMacro(m, name: name, value: max(0, min(1, (v - lo) / (hi - lo))) * 127)
                devices[i].maps.append((k.id, k.title, m, lo, hi))
                continue
            }
            if d.kind == "live", let e = RackFile.child(d.node, "Device")?.children?.compactMap({ $0 as? XMLElement }).first, let x = RackFile.child(e, k.id),
               let s = StockDevices.specs[d.name]?.knobs.first(where: { $0.path == k.id }), let c = s.curve, let man = x.elements(forName: "Manual").first, let v = RackFile.number(man) {
                let lo = min(s.lo, v), hi = max(s.hi, v), a = c.norm(lo), b = c.norm(hi)
                x.elements(forName: "KeyMidi").forEach { $0.detach() }
                x.insertChild(StockDevices.Unit.key(m), at: man.index)
                RackFile.child(x, "MidiControllerRange/Min")?.setAttributesWith(["Value": StockDevices.Unit.text(lo)])
                RackFile.child(x, "MidiControllerRange/Max")?.setAttributesWith(["Value": hi > 1e30 ? "340282326356119256160033759537265639424" : StockDevices.Unit.text(hi)])
                setMacro(m, name: name, value: b == a ? 0 : max(0, min(1, (c.norm(v) - a) / (b - a))) * 127)
            } else if d.kind == "vst3", let p = RackFile.plugin(d.cid, library), let ps = builder.readParams(p)?["params"] as? [[String: Any]], let q = ps.first(where: { String(RackBuilder.pid($0)) == k.id }) {
                let lo = (q["pmin"] as? NSNumber)?.doubleValue ?? 0, hi = (q["pmax"] as? NSNumber)?.doubleValue ?? 1, v = RackBuilder.plain(q, at: k.norm) ?? lo + k.norm * (hi - lo)
                guard let list = RackFile.child(d.node, "ParameterSettings") else { continue }
                list.elements(forName: "PluginParameterSettings").filter { RackFile.value($0, "ParameterId") == k.id }.forEach { $0.detach() }
                let n = list.childCount, T = StockDevices.Unit.text
                let xml = "<PluginParameterSettings Id=\"\(1000 + n)\"><Index Value=\"\(n)\" /><VisualIndex Value=\"\(n)\" /><ParameterId Value=\"\(k.id)\" /><Type Value=\"PluginFloatParameter\" /><MacroControlIndex Value=\"\(m)\" />"
                    + "<MidiControllerRange><MidiControllerRange Id=\"0\"><Min Value=\"\(T(lo))\" /><Max Value=\"\(T(hi))\" /></MidiControllerRange></MidiControllerRange><LomId Value=\"0\" /></PluginParameterSettings>"
                guard let x = try? XMLElement(xmlString: xml) else { continue }
                list.addChild(x)
                setMacro(m, name: name, value: max(0, min(1, (v - lo) / (hi - lo))) * 127)
                devices[i].maps.append((k.id, k.title, m, lo, hi))
            }
        }
    }

    func data() -> Data? { RackWriter.gzip(Data(doc.xmlString(options: .nodeCompactEmptyElement).utf8)) }

    // MARK: for the page

    /// The rack with other devices in some places and, if wanted, its changed settings on free macros; `name` writes it as a new file.
    static func work(_ url: URL, swaps: [Int: (family: String, role: String)], roles: [Int: String], offer: Bool, builder: RackBuilder, library: Library?, save: (name: String, base: URL)? = nil) -> [String: Any] {
        guard let f = RackFile(url) else { return ["ok": false, "msg": "Cannot read the rack file"] }
        var reads: [Int: Reading] = [:], notes: [String: [String]] = [:], shown: [String: [String: Any]] = [:], failed: [String] = []
        for i in f.devices.indices.prefix(maxDevices) { reads[i] = f.read(i, role: roles[i] ?? swaps[i]?.role ?? "", builder: builder, library: library) }
        if f.newer, !swaps.isEmpty { return ["ok": false, "msg": "This rack was saved by Live 13. Its devices cannot be exchanged yet; loading it as it is works."] }
        for (i, s) in swaps.sorted(by: { $0.key < $1.key }) {
            guard let r = reads[i] else { continue }
            let labels = r.set.keys.filter { !$0.hasSuffix("Freq") && !["MudQ", "PresQ"].contains($0) }.sorted { (["Low", "Mud", "Presence", "High", "HPF"].firstIndex(of: $0) ?? -1, $0) < (["Low", "Mud", "Presence", "High", "HPF"].firstIndex(of: $1) ?? -1, $1) }
            let slot = RackBuilder.Slot(family: s.family, role: s.role, label: f.devices[i].name, set: r.set, macros: labels, exact: !labels.isEmpty)
            guard let new = builder.one(slot, library: library), f.swap(i, for: new) else { failed.append(f.devices[i].name); continue }
            notes[String(i)] = (r.set.isEmpty ? ["No values could be taken over from \(f.devices[i].name)"] : []) + r.notes + (builder.fit(slot, library: library)?.notes ?? new.notes)
            var n = Reading()
            n.set = r.set
            n.maps = f.devices[i].maps.map { m in
                let name = f.macros[m.macro].name, l = r.set.keys.filter { name.hasSuffix($0) }.max { $0.count < $1.count }
                return (l ?? name, l.flatMap { r.set[$0] }.map { "\(text($0.0)) \($0.1)" } ?? "", m.macro)
            }
            reads[i] = n
        }
        let offers = f.offers(reads)
        // for the page they are put into the copy in memory only, to say where each knob would stand
        if offer || save == nil { f.put(offers, builder: builder, library: library) }
        for (i, r) in reads {
            shown[String(i)] = ["known": r.known, "maps": r.maps.map { ["title": $0.title, "text": $0.text, "macro": $0.macro + 1] as [String: Any] }, "set": r.set.mapValues { [$0.0, $0.1] as [Any] },
                                "changed": r.changed.map { ["title": $0.title, "text": $0.text, "was": $0.was] }]
        }
        var out: [String: Any] = ["ok": failed.isEmpty, "devices": shown, "notes": notes, "macros": f.macros.map { ["name": $0.name, "value": $0.value] as [String: Any] },
                                  "offers": offers.map { ["device": $0.device, "title": $0.knob.title, "text": $0.knob.text, "was": $0.knob.was, "macro": $0.macro + 1] as [String: Any] }]
        if !failed.isEmpty { out["msg"] = "Could not replace \(failed.joined(separator: ", "))"; return out }
        guard let save else { return out }
        let sub = f.kind == "fx" ? "PlugShelf" : f.kind == "inst" ? "PlugShelf Instruments" : f.kind == "drum" ? "PlugShelf Drums" : "PlugShelf MIDI", folder = save.base.appendingPathComponent(sub, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // never over a rack that is there
        let name = RackBuilder.fileName(save.name)
        var file = folder.appendingPathComponent(name + ".adg"), n = 2
        guard let d = f.data() else { out["ok"] = false; out["msg"] = "Cannot save the rack"; return out }
        while FileManager.default.fileExists(atPath: file.path), (try? Data(contentsOf: file)) != d { file = folder.appendingPathComponent("\(name) \(n).adg"); n += 1 }
        guard FileManager.default.fileExists(atPath: file.path) || (try? d.write(to: file, options: .withoutOverwriting)) != nil else { out["ok"] = false; out["msg"] = "Cannot save the rack"; return out }
        out["name"] = file.deletingPathExtension().lastPathComponent
        out["folder"] = sub; out["kind"] = f.kind; out["path"] = file.path
        return out
    }

    // MARK: all racks

    /// What every rack in the User Library holds. Kept on disk; only new and changed files are read again.
    static func shelf(_ racks: [[String: Any]], root: URL, library: Library?) -> [[String: Any]] {
        shelfLock.lock(); defer { shelfLock.unlock() }
        let store = Paths.support.appendingPathComponent("racks.json")
        let old = ((try? Data(contentsOf: store)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: [String: Any]] }) ?? [:]
        var keep: [String: [String: Any]] = [:], changed = false
        for r in racks {
            guard let id = r["id"] as? String, let rel = r["rel"] as? String else { continue }
            let sig = "3:\((r["mtime"] as? Double) ?? 0)"
            if let o = old[id], o["sig"] as? String == sig { keep[id] = o; continue }
            changed = true
            autoreleasepool {
                guard let f = RackFile(root.appendingPathComponent(rel)) else { return }       // tried again next time: it may just be saving
                keep[id] = ["sig": sig, "newer": f.newer, "branches": f.branches, "count": f.devices.count,
                            "devices": f.devices.prefix(maxDevices).map { d in ["name": d.name, "kind": d.kind, "file": d.file, "cid": d.cid, "branch": f.branches > 1 ? d.branch : "", "top": d.top, "macros": Array(Set(d.maps.filter { $0.from != $0.to }.map { $0.macro + 1 })).sorted()] as [String: Any] },
                            "macros": f.macros.map { ["name": $0.name, "value": $0.value] as [String: Any] }]
            }
        }
        if changed || keep.count != old.count, let d = try? JSONSerialization.data(withJSONObject: keep) { try? d.write(to: store, options: .atomic) }
        var byCid: [String: Plugin] = [:]
        for p in library?.plugins ?? [] where p.format == "VST3" { let k = p.uid.lowercased().filter(\.isHexDigit); if byCid[k] == nil { byCid[k] = p } }
        return racks.compactMap { r in
            guard let id = r["id"] as? String, let k = keep[id] else { return nil }
            var out = r.merging(k) { a, _ in a }
            out["devices"] = (k["devices"] as? [[String: Any]] ?? []).map { d -> [String: Any] in
                var d = d
                if let p = byCid[d["cid"] as? String ?? ""] { d["family"] = p.family; d["name"] = p.display.isEmpty ? p.name : p.display }
                // PlugShelf's own two: one listens in front of the rack, the other sets the level behind it ("PLUGSHLFLEVL" + 1 or 2)
                else if let c = d["cid"] as? String, c.hasPrefix("504c554753484c464c45564c") { d["own"] = true; d["name"] = c.hasSuffix("1") ? "Auto Gain – input" : "Auto Gain" }
                else if d["kind"] as? String == "live", let n = d["name"] as? String { d["family"] = "live:" + n.lowercased() }
                if (d["name"] as? String ?? "").isEmpty { d["name"] = d["kind"] as? String == "au" ? "Audio Unit" : "Plugin that is not installed" }
                return d
            }
            return out
        }
    }
    private static let shelfLock = NSLock()
    static let maxDevices = 24
}
