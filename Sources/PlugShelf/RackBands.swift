import Foundation

/// Equalizers and multiband compressors that start with their bands switched off, or with one set of knobs per channel:
/// the bands a chain needs are opened with the right shape and frequency, for the middle and the sides separately if it asks for that.
extension RackBuilder {
    /// A knob on a band PlugShelf opens itself, and what goes with it: settings that stay put (parameter → plain value)
    /// and further knobs the same macro turns, each over its own range.
    struct BandKnob {
        var label: String
        var param: [String: Any]
        var target: Double
        var fixed: [(id: UInt32, value: Double)] = []
        var also: [(id: UInt32, min: Double, max: Double)] = []
    }

    enum Band { case lowCut, low, mud, presence, high, highCut }
    enum Side { case both, mid, side }

    /// What an equalizer's knob labels stand for. The mid/side ones only move a little: they are for buses and masters.
    static let eqBands: [String: (side: Side, band: Band, hz: Double)] = [
        "HPF": (.both, .lowCut, 30), "Low": (.both, .low, 100), "Mud": (.both, .mud, 300), "Presence": (.both, .presence, 3000), "High": (.both, .high, 10000), "Tone": (.both, .highCut, 18000),
        "Mid Low": (.mid, .low, 80), "Mid Mud": (.mid, .mud, 300), "Mid Presence": (.mid, .presence, 3000), "Mid Air": (.mid, .high, 10000),
        "Side Low Cut": (.side, .lowCut, 20), "Side Low": (.side, .low, 100), "Side Presence": (.side, .presence, 3000), "Side Air": (.side, .high, 10000),
    ]
    /// The set key that moves a band's frequency.
    static let bandHz: [String: String] = ["Low": "LowFreq", "Presence": "PresFreq", "High": "HighFreq", "Mud": "MudFreq"]
    static func isMidSide(_ label: String) -> Bool { label.hasPrefix("Mid ") || label.hasPrefix("Side ") }

    /// The bands of a multiband compressor a chain can name one by one, in Hz.
    static let controlBands: [String: (lo: Double, hi: Double)] = [
        "Low Ctrl": (30, 120), "LowMid Ctrl": (120, 500), "Harsh Ctrl": (2000, 6000), "High Ctrl": (6000, 30000),
    ]
    /// The split when a chain only asks for multiband compression in general.
    static let fourBands: [(lo: Double, hi: Double)] = [(30, 120), (120, 800), (800, 5000), (5000, 30000)]

    private static func num(_ p: [String: Any], _ k: String) -> Double { (p[k] as? NSNumber)?.doubleValue ?? 0 }

    /// The same knob, limited to the stretch `lo`…`hi` (plain values) and standing at `value`.
    static func limited(_ p: [String: Any], from lo: Double, to hi: Double, at value: Double) -> (param: [String: Any], target: Double) {
        var q = p
        let v = Swift.min(Swift.max(value, Swift.min(lo, hi)), Swift.max(lo, hi)), at = hi == lo ? 0 : (v - lo) / (hi - lo)
        q["pmin"] = lo; q["pmax"] = hi; q["samples"] = nil; q["cur"] = at
        return (q, at)
    }

    /// The plain value of a setting like "-3 dB": from the knob's own labels, or as it is where the knob counts in that unit.
    static func plainValue(_ p: [String: Any], _ value: Double, _ unit: String) -> Double? {
        if p["samples"] == nil { return value }
        return solve(p, value: value, unit: unit).flatMap { plain(p, at: $0) }
    }

    /// The knobs a chain limits to a useful stretch (`range`), for example a width of 70 to 130 %.
    static func limit(_ prm: [String: Any], target: Double?, range: (Double, Double, String)) -> (param: [String: Any], target: Double?) {
        guard let a = plainValue(prm, range.0, range.2), let b = plainValue(prm, range.1, range.2), a != b else { return (prm, target) }
        let lo = num(prm, "pmin"), hi = num(prm, "pmax"), at = target ?? num(prm, "cur")
        let now = plain(prm, at: at) ?? (lo + at * (hi - lo))
        let k = limited(prm, from: a, to: b, at: now)
        return (k.param, k.target)
    }

    /// Opens a free band for every knob a chain asks for on plugins whose bands start switched off.
    static func openBands(_ all: [[String: Any]], role: String, macros: [String], set: [String: (Double, String)]) -> [BandKnob] {
        let named = Dictionary(all.map { ($0["title"] as? String ?? "", $0) }, uniquingKeysWith: { a, _ in a })
        if role == "multiband" { return openMultiband(named, macros: macros, set: set) }
        guard role == "eq" || role == "preamp" || role == "dyneq" else { return [] }
        if role != "dyneq" {
            var asked: [String] = []
            for l in macros + set.keys.sorted() where eqBands[l] != nil && !asked.contains(l) { asked.append(l) }
            if named["Filter On/Off 1 Ch.1"] != nil, named["Boost 2 Ch.2"] != nil { return weiss(named, asked: whole(asked, ["Low", "High"]), set: set) }
            if named["Modus"] != nil, named["EQ Band LF 2 Gain"] != nil { return bxDigital(named, asked: whole(asked, ["Low", "High", "Presence"]), set: set) }
        }
        let v2 = (named["Band 1 State"]?["text"] as? String).map { ["unused", "enabled", "disabled"].contains($0.lowercased()) } ?? false     // Pro-Q 2
        if named["Band 1 Shape"] != nil, named["Band 1 Used"] != nil || v2 { return proQ(named, role: role, macros: macros, set: set) }
        return []
    }

    /// The usual tone knobs come along, unless the chain works on the middle and the sides.
    private static func whole(_ asked: [String], _ usual: [String]) -> [String] {
        asked.contains(where: isMidSide) ? asked : asked + usual.filter { !asked.contains($0) }
    }
    private static func hertz(_ set: [String: (Double, String)], _ key: String?, _ standard: Double) -> Double {
        key.flatMap { set[$0] }.map { $0.1.lowercased() == "khz" ? $0.0 * 1000 : $0.0 } ?? standard
    }
    // FabFilter keeps frequencies as octaves (log2 of the value in Hz)
    private static func octaves(_ hz: Double, _ p: [String: Any]) -> Double { Swift.min(Swift.max(log2(hz), num(p, "pmin")), num(p, "pmax")) }
    private static func isOctaves(_ p: [String: Any]) -> Bool { num(p, "pmin") > 3 && num(p, "pmax") < 16 }

    // MARK: FabFilter Pro-Q 2, 3 and 4

    private static func proQ(_ named: [String: [String: Any]], role: String, macros: [String], set: [String: (Double, String)]) -> [BandKnob] {
        // Pro-Q 2 has one switch with three positions (0 Disabled, 1 Enabled, 2 Unused) and a mid/side mode for the whole plug-in
        let use = named["Band 1 Used"] != nil ? "Used" : "State", two = use == "State"
        var asked: [String] = []
        for l in macros + set.keys.sorted() where !asked.contains(l) && (role == "dyneq" ? l == "Depth" : eqBands[l] != nil) { asked.append(l) }
        if asked.isEmpty { asked = role == "eq" ? ["Low", "High"] : role == "dyneq" ? ["Depth"] : [] }
        var free = (1...24).filter { n in (named["Band \(n) \(use)"]?["text"] as? String)?.lowercased() == "unused" }
        var out: [BandKnob] = []
        for label in asked {
            guard let n = free.first, let used = named["Band \(n) \(use)"], let shape = named["Band \(n) Shape"], let freq = named["Band \(n) Frequency"], isOctaves(freq),
                  let gain = named[label == "Depth" ? "Band \(n) Dynamic Range" : "Band \(n) Gain"] else { break }
            if label == "Depth" {
                free.removeFirst()
                let k = limited(gain, from: -12, to: 0, at: -2)
                out.append(BandKnob(label: label, param: k.param, target: k.target, fixed: [(pid(used), 1), (pid(shape), 0), (pid(freq), octaves(hertz(set, "PresFreq", 3000), freq))]))
                continue
            }
            guard let b = eqBands[label] else { continue }
            // 0 Left, 1 Right, 2 Stereo, 3 Mid, 4 Side
            let place = named["Band \(n) Stereo Placement"]
            if b.side != .both && (place == nil || two && named["Channel Mode"] == nil) { continue }
            free.removeFirst()
            // 0 Bell, 1 Low Shelf, 2 Low Cut, 3 High Shelf, 4 High Cut
            let form: Double = b.band == .lowCut ? 2 : b.band == .low ? 1 : b.band == .high ? 3 : b.band == .highCut ? 4 : 0
            var fixed = [(id: pid(used), value: 1.0), (id: pid(shape), value: form)]
            if two, let slope = named["Band \(n) Slope"], let q = named["Band \(n) Q"] {
                fixed += [(pid(slope), 1), (pid(q), 0.5)]                       // 12 dB per octave, Q 1
                if b.side != .both, let mode = named["Channel Mode"], let place { fixed += [(pid(mode), 1), (pid(place), b.side == .mid ? 0 : 1)] }
            } else if b.side != .both, let place { fixed.append((pid(place), b.side == .mid ? 3 : 4)) }
            if b.band == .lowCut || b.band == .highCut {
                let stretch: (Double, Double) = b.band == .highCut ? (1000, 20000) : b.side == .both ? (20, 1000) : (20, 300)
                let k = limited(freq, from: octaves(stretch.0, freq), to: octaves(stretch.1, freq), at: octaves(hertz(set, label, b.hz), freq))
                out.append(BandKnob(label: label, param: k.param, target: k.target, fixed: fixed))
            } else {
                fixed.append((pid(freq), octaves(hertz(set, bandHz[label], b.hz), freq)))
                // FabFilter's width knob: Q 0.025 to 40, evenly spaced in octaves
                if let key = bandQ[label], let want = set[key]?.0, want > 0, let q = named["Band \(n) Q"] { fixed.removeAll { $0.id == pid(q) }; fixed.append((pid(q), Swift.min(1, Swift.max(0, log(want / 0.025) / log(1600))))) }
                let most = b.side == .both ? 12.0 : 3.0
                let k = limited(gain, from: -most, to: most, at: set[label]?.0 ?? 0)
                out.append(BandKnob(label: label, param: k.param, target: k.target, fixed: fixed))
            }
        }
        return out
    }

    // MARK: equalizers with one set of knobs per channel

    /// One channel's band: the knob for the macro, the settings that go with it, and the position of a frequency.
    private struct ChannelBand { var knob: [String: Any]; var fixed: [(id: UInt32, value: Double)] }

    /// A macro turns both channels, unless the chain means the middle or the sides.
    private static func channels(_ label: String, _ b: (side: Side, band: Band, hz: Double), lo: Double, hi: Double, at: Double, common: [(id: UInt32, value: Double)],
                                 _ channel: (Int) -> ChannelBand?) -> BandKnob? {
        let main = b.side == .side ? 2 : 1
        guard let one = channel(main) else { return nil }
        let k = limited(one.knob, from: lo, to: hi, at: at)
        var out = BandKnob(label: label, param: k.param, target: k.target, fixed: common + one.fixed)
        if b.side == .both, let two = channel(2) {
            out.also = [(pid(two.knob), lo, hi)]
            out.fixed += two.fixed
        }
        return out
    }

    /// Weiss EQ1 and EQ MP: seven filters per channel, all off. The first is a low cut, the second a low shelf, the sixth a high shelf.
    private static func weiss(_ named: [String: [String: Any]], asked: [String], set: [String: (Double, String)]) -> [BandKnob] {
        let ms = asked.contains(where: isMidSide)
        var common: [(id: UInt32, value: Double)] = []
        if ms {
            guard let mode = named["MS Mode"], let ganged = named["Ganged"] else { return [] }
            common = [(pid(mode), 1), (pid(ganged), 0)]
        }
        return asked.compactMap { label in
            guard let b = eqBands[label], b.side != .both || !ms else { return nil }
            let n = b.band == .lowCut ? 1 : b.band == .low ? 2 : b.band == .mud ? 3 : b.band == .presence ? 5 : b.band == .high ? 6 : 7
            let cut = b.band == .lowCut || b.band == .highCut
            guard let boost = named["Boost \(n) Ch.1"], let range = cut ? (0, 1) : gain(boost, set[label]?.0, narrow: b.side != .both) else { return nil }
            let hz = hertz(set, cut ? label : bandHz[label], b.hz)
            let lo = !cut ? range.0 : weissPosition(b.band == .highCut ? 1000 : 20), hi = !cut ? range.1 : weissPosition(b.band == .highCut ? 20000 : b.side == .both ? 1000 : 300)
            return channels(label, b, lo: lo, hi: hi, at: cut ? weissPosition(hz) : plainValue(boost, set[label]?.0 ?? 0, "dB") ?? num(boost, "cur"), common: common) { c in
                guard let on = named["Filter On/Off \(n) Ch.\(c)"], let freq = named["Frequency \(n) Ch.\(c)"], let gain = named["Boost \(n) Ch.\(c)"] else { return nil }
                return ChannelBand(knob: cut ? freq : gain, fixed: [(pid(on), 1)] + (cut ? [] : [(pid(freq), place(freq, hz: hz)?.at ?? weissPosition(hz))]) + (named["Q \(n) Ch.\(c)"].flatMap { width(set, label, $0) }.map { [$0] } ?? []))
            }
        }
    }

    /// ±12 dB (±3 for mid/side) on a knob that labels its positions, as plain values.
    private static func gain(_ p: [String: Any], _ want: Double?, narrow: Bool) -> (Double, Double)? {
        let most = narrow ? 3.0 : abs(want ?? 0) > 6 ? 12.0 : 6.0
        guard let lo = plainValue(p, -most, "dB"), let hi = plainValue(p, most, "dB"), lo != hi else { return nil }
        return (lo, hi)
    }

    /// Where a frequency sits on the Weiss knobs, which are not evenly spaced (read off the plug-in at 25 positions).
    static func weissPosition(_ hz: Double) -> Double {
        let t: [Double] = [13.8, 24.5, 43.7, 60, 77.8, 100, 130.8, 164.8, 200, 250, 311.1, 392, 554.4, 740, 987.8, 1396.9, 1864.7, 2489, 3520, 4698.6, 6271.9, 8869.8, 11839.8, 15804.3, 21096.2]
        guard hz > t[0] else { return 0 }
        for k in 1..<t.count where hz <= t[k] { return (Double(k - 1) + log(hz / t[k - 1]) / log(t[k] / t[k - 1])) / Double(t.count - 1) }
        return 1
    }

    /// bx_digital V3 works in mid/side from the start: its first set of knobs is the middle, the second the sides.
    private static func bxDigital(_ named: [String: [String: Any]], asked: [String], set: [String: (Double, String)]) -> [BandKnob] {
        guard let mode = named["Modus"] else { return [] }
        let ms = asked.contains(where: isMidSide)
        func at(_ hz: Double, _ lo: Double, _ hi: Double) -> Double { Swift.min(1, Swift.max(0, log(hz / lo) / log(hi / lo))) }
        return asked.compactMap { label in
            guard let b = eqBands[label], b.side != .both || !ms else { return nil }
            let common = b.side == .both ? [] : [(id: pid(mode), value: 1.0)]       // 0 L/R, 1 M/S Master, 2 M/S Record
            let cut = b.band == .lowCut
            let (name, lo, hi, shelf): (String, Double, Double, Double) = b.band == .low ? ("LF", 20, 2000, 1) : b.band == .mud ? ("LMF", 20, 2000, 0) : b.band == .high ? ("HF", 2000, 40000, 1) : ("HMF", 400, 22000, 0)
            let hz = hertz(set, cut ? label : bandHz[label], b.hz)
            if cut {
                return channels(label, b, lo: 0, hi: at(b.side == .both ? 1000 : 300, 20, 22000), at: at(hz, 20, 22000), common: common) { c in
                    guard let freq = named["High-pass \(c) Frequency"], let slope = named["High-pass \(c) Slope"] else { return nil }
                    return ChannelBand(knob: freq, fixed: [(pid(slope), 2)])         // 12 dB per octave
                }
            }
            if b.band == .highCut {
                return channels(label, b, lo: at(1000, 20, 30000), hi: at(20000, 20, 30000), at: at(hz, 20, 30000), common: common) { c in
                    guard let freq = named["Low-pass \(c) Frequency"], let slope = named["Low-pass \(c) Slope"] else { return nil }
                    return ChannelBand(knob: freq, fixed: [(pid(slope), 2)])
                }
            }
            guard let main = named["EQ Band \(name) 1 Gain"], let range = gain(main, set[label]?.0 ?? 12, narrow: b.side != .both) else { return nil }
            return channels(label, b, lo: range.0, hi: range.1, at: plainValue(main, set[label]?.0 ?? 0, "dB") ?? num(main, "cur"), common: common) { c in
                guard let knob = named["EQ Band \(name) \(c) Gain"], let type = named["EQ Band \(name) \(c) Type"], let freq = named["EQ Band \(name) \(c) Frequency"], let q = named["EQ Band \(name) \(c) Q"] else { return nil }
                // the wide shelf and the usual bell of the first channel, so both sound the same
                return ChannelBand(knob: knob, fixed: [(pid(type), shelf), (pid(freq), at(hz, lo, hi)), width(set, label, q) ?? (pid(q), shelf == 1 ? 0 : 0.32)])
            }
        }
    }

    /// The width a chain asks for, on a knob that labels its positions.
    private static func width(_ set: [String: (Double, String)], _ label: String, _ p: [String: Any]) -> (id: UInt32, value: Double)? {
        guard let key = bandQ[label], let want = set[key]?.0, let at = solve(p, value: want, unit: "") else { return nil }
        return (pid(p), plain(p, at: at) ?? at)
    }

    // MARK: multiband compressors

    private static func openMultiband(_ named: [String: [String: Any]], macros: [String], set: [String: (Double, String)]) -> [BandKnob] {
        let depth = set["Depth"].flatMap { $0.1 == "dB" ? Swift.max(-6, $0.0) : nil } ?? -3     // other makers' "depth" goes far lower than a gentle range here
        let threshold = set["Thresh"].flatMap { $0.1 == "dB" ? $0.0 : nil } ?? -24
        // Pro-MB
        if (named["Band 1 State"]?["text"] as? String)?.lowercased() == "unused", named["Band 1 Range"] != nil, named["Band 1 Low Crossover"].map(isOctaves) == true {
            var asked: [String] = []
            for l in macros + set.keys.sorted() where controlBands[l] != nil && !asked.contains(l) { asked.append(l) }
            asked.sort { controlBands[$0]!.lo < controlBands[$1]!.lo }
            let single = set["BandLow"] != nil || set["BandHigh"] != nil
            let spans = !asked.isEmpty ? asked.map { controlBands[$0]! } : single ? [(hertz(set, "BandLow", 30), hertz(set, "BandHigh", 30000))] : fourBands
            var ranges: [[String: Any]] = [], thresholds: [[String: Any]] = [], fixed: [[(id: UInt32, value: Double)]] = []
            for (i, span) in spans.enumerated() {
                let n = i + 1
                guard let state = named["Band \(n) State"], let range = named["Band \(n) Range"], let th = named["Band \(n) Threshold"],
                      let low = named["Band \(n) Low Crossover"], let high = named["Band \(n) High Crossover"] else { return [] }
                ranges.append(range); thresholds.append(th)
                fixed.append([(pid(state), 1), (pid(low), octaves(span.0, low)), (pid(high), octaves(span.1, high))])      // 0 Disabled, 1 Enabled, 2 Unused
            }
            var out: [BandKnob] = []
            if asked.isEmpty {
                let k = limited(ranges[0], from: -12, to: 0, at: depth)
                out.append(BandKnob(label: "Depth", param: k.param, target: k.target, fixed: fixed.flatMap { $0 }, also: ranges.dropFirst().map { (pid($0), -12, 0) }))
            } else {
                for (i, label) in asked.enumerated() {
                    let k = limited(ranges[i], from: -6, to: 0, at: set[label]?.0 ?? -1)
                    out.append(BandKnob(label: label, param: k.param, target: k.target, fixed: fixed[i]))
                }
            }
            out += sharedThreshold(thresholds, from: -60, at: threshold)
            return out
        }
        // Weiss DS5: five bands that are on, but with the threshold at the very top. "Range" is how far each may turn down.
        let ranges = (1...5).compactMap { named["Range \($0)"] }, thresholds = (1...5).compactMap { named["Threshold \($0)"] }
        if ranges.count == 5, thresholds.count == 5, named["X-Over Low Mid"] != nil {
            // the scale is even up to 10 dB at a third of the way
            let k = limited(ranges[0], from: 0, to: 1.0 / 3, at: -depth / 30)
            return [BandKnob(label: "Depth", param: k.param, target: k.target, also: ranges.dropFirst().map { (pid($0), 0, 1.0 / 3) })] + sharedThreshold(thresholds, from: -60, at: threshold)
        }
        return []
    }

    /// One macro for the thresholds of all bands.
    private static func sharedThreshold(_ all: [[String: Any]], from floor: Double, at value: Double) -> [BandKnob] {
        guard let first = all.first, let lo = plainValue(first, floor, "dB"), let hi = plainValue(first, 0, "dB"), let v = plainValue(first, value, "dB"), lo != hi else { return [] }
        let k = limited(first, from: lo, to: hi, at: v)
        return [BandKnob(label: "Thresh", param: k.param, target: k.target, also: all.dropFirst().map { (pid($0), lo, hi) })]
    }

    /// Ozone's Dynamics and Imager start with one band; bands added later in the plug-in follow the macro of the first.
    static func followers(of p: [String: Any], in params: [[String: Any]]) -> [[String: Any]] {
        let t = p["title"] as? String ?? ""
        guard t.range(of: #"Main Band 1 (Comp Threshold|Width Percent)$"#, options: .regularExpression) != nil else { return [] }
        return (2...4).compactMap { n in params.first { $0["title"] as? String == t.replacingOccurrences(of: "Band 1 ", with: "Band \(n) ") } }
            .filter { num($0, "pmin") == num(p, "pmin") && num($0, "pmax") == num(p, "pmax") && abs(num($0, "cur") - num(p, "cur")) < 0.001 }
    }
}
