import Foundation

/// The bands of any equalizer, read off the names of its knobs: "HMF Gain", "HMF Freq" and "HMF Q" belong together.
/// So a chain's gain lands at the frequency it is meant for, and a band can move from one equalizer to another.
extension RackBuilder {
    struct EQBand: Equatable {
        enum Shape: String { case lowCut, lowShelf, bell, highShelf, highCut }
        var shape: Shape
        var hz: Double
        var gain = 0.0
        var q: Double? = nil
    }

    /// The knobs of one band. `hz` is set instead of `freq` where the frequency is fixed and stands in the name ("650 Hz").
    struct BandKnobs {
        var key: String
        var gain: [String: Any]?, freq: [String: Any]?, q: [String: Any]?, shape: [String: Any]?
        var on: [[String: Any]] = []
        var hz: Double?
    }

    static let bandQ = ["Mud": "MudQ", "Presence": "PresQ"]
    static let bandKeys = Set(bandHz.values).union(bandQ.values)

    private static func has(_ t: String, _ pat: String) -> Bool { t.range(of: pat, options: .regularExpression) != nil }

    static func eqKnobs(_ params: [[String: Any]]) -> [BandKnobs] {
        var out: [BandKnobs] = [], at: [String: Int] = [:], bare: [(String, [String: Any])] = []
        func band(_ key: String) -> Int {
            if let i = at[key] { return i }
            at[key] = out.count; out.append(BandKnobs(key: key)); return out.count - 1
        }
        for p in params {
            let flags = (p["flags"] as? NSNumber)?.intValue ?? 0
            if flags & (1 << 1 | 1 << 4 | 1 << 15) != 0 { continue }
            // "Band1Freq" → "band1 freq"
            var t = (p["title"] as? String ?? "").replacingOccurrences(of: #"(?<=[a-z0-9])(?=[A-Z][a-z])"#, with: " ", options: .regularExpression).lowercased().trimmingCharacters(in: .whitespaces)
            // not the filters of a side chain or a compressor, and not the second channel
            if has(t, #"\b(dyn|dynamics?|det|side ?chain|sc|comp|gate|key|link|lfo|window|gui|solo|max|range|scale|input|output|out|in gain|limiter|compressor|de-?esser|midi|cc|mono|spectral|speakers|classic|mastering|end|x\d+)\b"#) || has(t, #"ch\.? ?2|^2 |^l/c"#) { continue }
            t = t.replacingOccurrences(of: #"^ch\.? ?1: |\beq (band )?|\bch\.? ?1$|\((peaking|shelving)\)|\bband (?=in$)"#, with: "", options: .regularExpression)
            for (a, b) in [(#"\b(lo|low)[ -]?mid(dle)?\b"#, "lmf"), (#"\b(hi|high)[ -]?mid(dle)?\b"#, "hmf"), (#"\b(low|lo|bass)( ?shelf)?\b"#, "lf"), (#"\b(high|hi|treble)( ?shelf)?\b"#, "hf"), (#"\bmid(dle)?\b"#, "mf"), (#"\bpres\b"#, "presence")] {
                t = t.replacingOccurrences(of: a, with: b, options: .regularExpression)
            }
            if let m = t.range(of: #"\d+(\.\d+)? ?k?hz"#, options: .regularExpression), !has(t, "freq"), steps(p) == 0 || steps(p) >= 12, let hz = hertz(String(t[m])) {
                let i = band("fixed \(hz)"); out[i].gain = p; out[i].hz = hz; continue
            }
            func rest(_ word: String) -> String? {
                guard let r = t.range(of: word, options: .regularExpression) else { return nil }
                return (String(t[..<r.lowerBound]) + " " + String(t[r.upperBound...])).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            }
            if let k = rest(#"\bfreq(uency)?\b\.?"#), !k.isEmpty { let i = band(k); if out[i].freq == nil { out[i].freq = p } }
            else if steps(p) == 0 || steps(p) >= 12, let k = rest(#"\b(gain|boost|peak|dip)\b"#), !k.isEmpty { let i = band(k); if out[i].gain == nil { out[i].gain = p } }
            else if let k = rest(#"\b(q|quality|bandwidth)\b"#), !k.isEmpty { let i = band(k); if out[i].q == nil { out[i].q = p } }
            else if let k = rest(#"\b(type|shape)$"#), !k.isEmpty { out[band(k)].shape = p }
            else if (1...2).contains(steps(p)), let k = rest(#"\b(used|state|enabled?|ena|active|in|on/off|on)$"#), !k.isEmpty { out[band(k)].on.append(p) }
            else { bare.append((t, p)) }
        }
        // "Low" next to "Low Freq"
        for (t, p) in bare { if let i = at[t], out[i].gain == nil, out[i].freq != nil { out[i].gain = p } }
        return out.filter { $0.gain != nil && ($0.freq != nil || $0.hz != nil) }
    }

    private static func steps(_ p: [String: Any]) -> Int { (p["steps"] as? NSNumber)?.intValue ?? 0 }

    /// "4.3 kHz", "1.20 k", "100 CPS", "4 KCS" in Hz.
    static func hertz(_ text: String) -> Double? {
        let t = text.lowercased().replacingOccurrences(of: ",", with: ".")
        guard let m = t.range(of: #"\d+(\.\d+)?"#, options: .regularExpression), let v = Double(t[m]) else { return nil }
        return t[m.upperBound...].trimmingCharacters(in: .whitespaces).hasPrefix("k") ? v * 1000 : v
    }

    /// Every position of a frequency knob: 0…1 and Hz. Empty when its labels are no frequencies.
    static func scale(_ p: [String: Any]) -> [(at: Double, hz: Double)] {
        let s = (p["samples"] as? [[Any]] ?? []).compactMap { x -> (at: Double, hz: Double, text: String)? in
            guard x.count > 1, let n = (x[0] as? NSNumber)?.doubleValue, let t = x[1] as? String, let v = hertz(t) else { return nil }
            return (n, v, t.lowercased())
        }
        guard let top = s.map(\.hz).max(), Set(s.map(\.hz)).count > 1 else { return [] }
        // a console that writes 2.9 for 2.9 kHz
        let short = top <= 40 && !s.contains { $0.text.contains("hz") || $0.text.contains("k") }
        if short && top <= 1.5 { return [] }
        return s.map { ($0.at, short ? $0.hz * 1000 : $0.hz) }
    }

    /// Where a knob comes closest to a frequency.
    static func place(_ p: [String: Any], hz: Double) -> (at: Double, hz: Double)? {
        let s = scale(p).filter { $0.hz > 0 }
        guard let near = s.min(by: { abs(log2($0.hz / hz)) < abs(log2($1.hz / hz)) }) else { return nil }
        if steps(p) > 0, steps(p) < 12 { return near }
        for k in 1..<max(1, s.count) where (s[k - 1].hz <= hz && hz <= s[k].hz) || (s[k].hz <= hz && hz <= s[k - 1].hz) {
            let a = s[k - 1], b = s[k]
            return a.hz == b.hz ? a : (a.at + log(hz / a.hz) / log(b.hz / a.hz) * (b.at - a.at), hz)
        }
        return near
    }

    static func hzText(_ hz: Double) -> String {
        hz >= 1000 ? String(format: hz >= 9950 ? "%.0f kHz" : "%.1f kHz", hz / 1000) : String(format: "%.0f Hz", hz)
    }

    /// Puts the gains that come with a frequency on the bands that reach it. `blocked`: gains that must not land anywhere else.
    static func tunedBands(_ params: [[String: Any]], set: [String: (Double, String)]) -> (knobs: [BandKnob], blocked: Set<String>, notes: [String]) {
        let asked = ["Low", "Mud", "Presence", "High"].filter { set[$0] != nil && set[bandHz[$0]!] != nil }
        let bands = asked.isEmpty ? [] : eqKnobs(params)
        guard !bands.isEmpty else {
            let some = asked.filter { set[$0]!.0 != 0 }
            return ([], [], some.isEmpty ? [] : ["No frequency to set for \(some.map { hzText(hz(set, $0)) }.joined(separator: ", ")): adjust it by ear"])
        }
        var free = bands, out: [BandKnob] = [], blocked = Set<String>(), notes: [String] = []
        // what moves most takes its band first
        for label in asked.sorted(by: { abs(set[$0]!.0) > abs(set[$1]!.0) }) {
            let want = hz(set, label), dB = set[label]!.0, shelf = label == "Low" || label == "High"
            var best: (i: Int, cost: Double, at: Double?, hz: Double, gain: Double)?
            for (i, b) in free.enumerated() {
                guard let g = b.gain, let level = solve(g, value: dB, unit: "dB") else { continue }
                let spot = b.freq.flatMap { place($0, hz: want) }, there = spot?.hz ?? b.hz ?? 0
                guard there > 0 else { continue }
                let off = abs(log2(there / want)), edge = b.key.hasPrefix("lf") || b.key.hasPrefix("hf"), side = b.key.hasPrefix("lf") == (label == "Low")
                let home = b.freq.flatMap { hertz($0["text"] as? String ?? "") }.map { $0 > 0 ? min(3, abs(log2($0 / want))) : 3 } ?? 0
                let cost = off * 6 + home * 0.2 + (shelf ? (edge && side ? 0 : 1) : (edge ? 1 : 0))
                if off <= 0.5, best == nil || cost < best!.cost { best = (i, cost, spot?.at, there, level) }
            }
            guard let best else {
                blocked.insert(label)
                if dB != 0 { notes.append("No band at \(hzText(want)): \(String(format: "%+.1f", dB)) dB left out") }
                continue
            }
            let b = free.remove(at: best.i)
            var fixed: [(id: UInt32, value: Double)] = []
            func fix(_ p: [String: Any], _ norm: Double) {
                let lo = (p["pmin"] as? NSNumber)?.doubleValue ?? 0, hi = (p["pmax"] as? NSNumber)?.doubleValue ?? 1
                fixed.append((pid(p), plain(p, at: norm) ?? lo + norm * (hi - lo)))
                if let t = twin(of: p, in: params) { fixed.append((pid(t), fixed.last!.value)) }
            }
            if let f = b.freq, let at = best.at { fix(f, at) }
            for s in b.on where has((s["text"] as? String ?? "").lowercased(), "^(off|out|0|disabled|unused|no)") { fix(s, 1) }
            if let s = b.shape {
                if let v = shape(s, !shelf ? "^(bell|peak)" : label == "Low" ? "^low ?-?shelf" : "^high ?-?shelf") { fixed.append((pid(s), v)) }
            }
            if abs(log2(best.hz / want)) > 0.04 { notes.append("\(hzText(best.hz)) instead of \(hzText(want))") }
            if let key = bandQ[label], let q = set[key]?.0 {
                if let p = b.q, let at = solve(p, value: q, unit: "") { fix(p, at) } else if dB != 0 { notes.append("No Q for \(hzText(want))") }
            }
            let scaleOnly = ((b.gain!["samples"] as? [[Any]]) ?? []).allSatisfy { !(($0.count > 1 ? $0[1] as? String : nil) ?? "").contains("-") } && dB > 0
            if scaleOnly { notes.append("\(hzText(best.hz)) counts from 0, not in dB: adjust it by ear") }
            out.append(BandKnob(label: label, param: b.gain!, target: best.gain, fixed: fixed))
        }
        // no knob for a cut, but a band that can become one
        for (label, kind) in [("HPF", "^(high ?-?pass|low ?-?cut)"), ("Tone", "^(low ?-?pass|high ?-?cut)")] {
            guard let v = set[label], match(params, macroSpecs["eq"]?.first { $0.0 == label }?.1 ?? more[label] ?? [], []) == nil,
                  let i = free.firstIndex(where: { $0.freq != nil && $0.shape.flatMap { shape($0, kind) } != nil }) else { continue }
            let b = free.remove(at: i), want = v.1.lowercased() == "khz" ? v.0 * 1000 : v.0
            guard let at = place(b.freq!, hz: want) else { continue }
            out.append(BandKnob(label: label, param: b.freq!, target: at.at, fixed: [(pid(b.shape!), shape(b.shape!, kind)!)] + b.on.map { (pid($0), ($0["pmax"] as? NSNumber)?.doubleValue ?? 1) }))
        }
        return (out, blocked, notes)
    }
    /// The plain value of a band's type, by its label.
    private static func shape(_ p: [String: Any], _ pat: String) -> Double? {
        let l = (p["samples"] as? [[Any]] ?? []).filter { has(($0.count > 2 ? $0[1] as? String ?? "" : "").lowercased(), pat) }
        return l.isEmpty ? nil : (l[l.count / 2][2] as? NSNumber)?.doubleValue
    }
    private static func hz(_ set: [String: (Double, String)], _ label: String) -> Double {
        let v = set[bandHz[label]!]!
        return v.1.lowercased() == "khz" ? v.0 * 1000 : v.0
    }

    /// What an equalizer does right now; `text` gives a knob's label at its present position.
    static func readBands(_ params: [[String: Any]], text: ([String: Any]) -> String) -> [EQBand] {
        var out: [EQBand] = eqKnobs(params).compactMap { b in
            if b.on.contains(where: { has(text($0).lowercased(), "^(off|out|0|disabled|unused|no)") }) { return nil }
            guard let g = b.gain, let hz = b.hz ?? b.freq.flatMap({ f in
                let t = text(f), top = scale(f).map(\.hz).max() ?? 0
                return hertz(t).map { $0 <= 40 && top > 1000 && !t.lowercased().contains("hz") && !t.lowercased().contains("k") && !scaleHas(f, $0) ? $0 * 1000 : $0 }
            }), hz > 0 else { return nil }
            let s = b.shape.map { text($0).lowercased() } ?? "", gain = Double(text(g).replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: #"[^-+0-9.].*$"#, with: "", options: .regularExpression)) ?? 0
            let shape: EQBand.Shape = has(s, "low ?cut|high ?pass|^hp") ? .lowCut : has(s, "high ?cut|low ?pass|^lp") ? .highCut : has(s, "low ?-?shelf") ? .lowShelf : has(s, "high ?-?shelf") ? .highShelf
                : b.shape == nil && b.key.hasPrefix("lf") ? .lowShelf : b.shape == nil && b.key.hasPrefix("hf") ? .highShelf : .bell
            if gain == 0 && shape != .lowCut && shape != .highCut { return nil }
            return EQBand(shape: shape, hz: hz, gain: gain, q: shape == .bell ? b.q.flatMap { hertz(text($0)) } : nil)
        }
        if !out.contains(where: { $0.shape == .lowCut }), let p = match(params, macroSpecs["eq"]!.first { $0.0 == "HPF" }!.1, []), let hz = hertz(text(p)), hz > 20, hz < 1000 { out.append(EQBand(shape: .lowCut, hz: hz)) }
        return out
    }
    private static func scaleHas(_ p: [String: Any], _ hz: Double) -> Bool { scale(p).contains { abs($0.hz - hz) < 0.5 } }

    /// Bands as the starting values of a chain. shortcut: four bands and the two cuts, the strongest first; what does not fit is said.
    static func startValues(_ bands: [EQBand]) -> (set: [String: (Double, String)], notes: [String]) {
        var set: [String: (Double, String)] = [:], notes: [String] = []
        for b in bands.sorted(by: { abs($0.gain) > abs($1.gain) }) {
            let labels: [String]
            switch b.shape {
            case .lowCut: if set["HPF"] == nil { set["HPF"] = (b.hz, "Hz") }; continue
            case .highCut: if set["Tone"] == nil { set["Tone"] = (b.hz, "Hz") }; continue
            case .lowShelf: labels = ["Low"]
            case .highShelf: labels = ["High"]
            case .bell: labels = b.hz < 900 ? ["Mud", "Presence"] : ["Presence", "Mud"]
            }
            guard let l = labels.first(where: { set[$0] == nil }) else { notes.append("\(String(format: "%+.1f", b.gain)) dB at \(hzText(b.hz)) does not fit any more"); continue }
            set[l] = (b.gain, "dB"); set[bandHz[l]!] = (b.hz, "Hz")
            if let q = b.q, let k = bandQ[l] { set[k] = (q, "") }
        }
        return (set, notes)
    }
}
