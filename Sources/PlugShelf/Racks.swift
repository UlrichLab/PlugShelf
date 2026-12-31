import Foundation

/// Turns a chain into an Ableton Audio Effect Rack (.adg) with mapped, named and coloured macros,
/// saves it in the User Library and can load it onto Live's selected track.
final class RackBuilder {
    /// `set`: starting values per knob label. `macros`: knob labels that must get a macro first
    /// (the settings a chain leaves to taste, e.g. "Thresh" for "about 3 dB of gain reduction").
    struct Slot {
        var family: String; var role: String; var label: String
        var set: [String: (Double, String)] = [:]
        var macros: [String] = []
        var preset: String? = nil      // a maker preset file, loaded into the plugin first (see PresetState)
        // only for Live's own devices (family "live:compressor"):
        var base: String? = nil        // one of Live's presets to start from, e.g. "OTT"
        var raw: [String: Double] = [:]   // further settings, by their element in the preset
        var title = ""                 // the device's name in the rack
        var range: [String: (Double, Double, String)] = [:]   // knobs whose macro only covers a stretch, e.g. Width 70…130 %
        var path = ""                 // parallel paths: "" before them, ">" behind them, else the path's id
        var vals: [String: Double] = [:]   // macro positions (0-127) saved with a chain, per knob label
        var exact = false              // only the knobs named in `macros` and `set`, no others
        var names: [String: String] = [:]     // macros renamed by hand: the knob's label or its parameter -> the name in the rack
        var own: [(id: UInt32, name: String)]? = nil      // picked by hand in the Builder: exactly these parameters, in this order
    }
    struct Progress { var running = false; var done = 0; var total = 0; var current = "" }

    private let lock = NSLock()
    private var _progress = Progress()
    private var _result: [String: Any]?

    var progress: Progress { lock.lock(); defer { lock.unlock() }; return _progress }
    var result: [String: Any]? { lock.lock(); defer { lock.unlock() }; return _result }

    static let cacheDir: URL = {
        let u = Paths.support.appendingPathComponent("params", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    // MARK: what goes on the macros

    private static let mix = ["^mix$", "^mix ?%", "^dry ?/ ?wet$", "^dry ?wet$", "^wet$", "^blend$", "^mix level$", "^parallel"]
    private static let low = ["^bass ?gain", "^boost 1 ch", "^low ?boost", "^lf ?boost", "^lo ?boost", "^low ?gain", "^lf ?gain", "^low ?shelf", "^bass$", "^lf$"]
    private static let high = ["^treble ?gain", "^boost 7 ch", "^high ?boost", "^hf ?boost", "^hi ?boost", "^high ?gain", "^hf ?gain", "^high ?shelf", "^air", "^treble$", "^hf$"]
    private static let hpf = ["^hpf", "high[- ]?pass", "^low ?cut", "^lo ?cut", "^hp ?freq", "^lcf"]
    private static let presence = ["^presence", "^hi ?mid ?gain", "^mid ?gain", "^hmf ?gain", "^hm ?gain", "^mid ?boost", "^mf ?gain"]
    private static let tone = ["^tone$", "^colou?r$", "^damp", "^high ?cut", "^hi ?cut", "^lpf"]
    private static let feedback = ["feedback", "^regen", "^repeats?$"]
    private static let noise = ["crackle", "^noise", "^dust", "^vinyl", "^hiss"]

    /// Per role: (macro label, title patterns tried in order). The first entry is the main knob.
    static let macroSpecs: [String: [(String, [String])]] = [
        "comp": [("Thresh", ["^thresh", "^comp ?thresh", "threshold", "^input( gain)?$", "^peak ?red", "^compress", "^squash", "^amount$"]), ("Ratio", ["^ratio", "^comp ?ratio"]), ("Attack", ["^attack", "^comp ?attack"]), ("Release", ["^release", "^comp ?rel"]), ("Mix", mix), ("Output", ["^output", "^makeup", "^out ?gain", "^gain$"])],
        "multiband": [("Depth", ["^depth", "^amount", "^range$"]), ("Output", ["^output", "^gain$"])],
        "limiter": [("Thresh", ["^thresh", "threshold", "^limiter gain", "^gain$", "^input", "^drive"]), ("Ceiling", ["ceiling", "^output( level)?$", "^out ?ceiling", "true ?peak"])],
        "clipper": [("Thresh", ["^thresh", "threshold", "^input", "^drive", "^gain$", "^ceiling"]), ("Output", ["^output"])],
        "gate": [("Thresh", ["thresh"]), ("Range", ["^range", "^floor"]), ("Release", ["^release", "^decay"]), ("Hold", ["^hold"])],
        "transient": [("Attack", ["attack", "punch"]), ("Sustain", ["sustain", "body"])],
        "deess": [("Thresh", ["thresh", "^range", "reduction", "^amount", "intensity"]), ("Freq", ["^freq", "frequency"])],
        "eq": [("Low", low), ("High", high), ("HPF", hpf), ("Presence", presence), ("Output", ["^output", "^out ?gain", "^master gain", "^gain$"])],
        "dyneq": [("Depth", ["^depth", "^amount", "^mix$", "^delta"]), ("Mix", mix)],
        "sat": [("Drive", ["^drive", "^satur", "^input", "^amount", "^gain$", "warmth", "^heat", "^tube"]), ("Mix", mix), ("Tone", tone)],
        "dist": [("Drive", ["^drive", "^distort", "^input", "^amount", "^gain$", "^fuzz"]), ("Mix", mix), ("Tone", tone)],
        "amp": [("Gain", ["^gain", "^dirty gain", "^drive", "^input"]), ("Tone", ["^tone", "^treble", "^dirty treble", "^presence"])],
        "tape": [("Drive", ["^input", "^drive", "^satur", "^record"]), ("Wow", ["^wow", "flutter"]), ("Noise", noise), ("Mix", mix)],
        "crush": [("Crush", ["^bits?$", "bit ?depth", "^crush", "downsample", "^rate", "^amount"]), ("Mix", mix), ("Noise", noise)],
        "exciter": [("Amount", ["^amount", "^drive", "^harmonic", "^mix$", "^intensity"]), ("Mix", mix)],
        "reverb": [("Mix", mix), ("Decay", ["^decay", "decay time", "^time$", "reverb time", "^size$", "^length", "rt60"]), ("PreDly", ["pre.?delay"]), ("Tone", tone)],
        "delay": [("Mix", mix), ("Feedback", feedback), ("Time", ["^time", "delay time"]), ("Mod", ["^mod", "^wow", "flutter", "^age"]), ("Tone", tone)],
        "chorus": [("Mix", mix), ("Depth", ["^depth", "^amount", "^width"]), ("Feedback", feedback)],
        "mod": [("Mix", mix), ("Rate", ["^rate", "^speed", "^freq"]), ("Depth", ["^depth"]), ("Feedback", feedback + ["^resonance"])],
        "inst": [("Cutoff", ["^cutoff", "filter ?cutoff", "^vcf ?cutoff", "^filter ?freq", "^brightness", "^cut ?off", "^flt.*cutoff"]), ("Reso", ["^reso", "filter ?reso", "^emphasis", "^peak$"]), ("Attack", ["^amp.*attack", "^vca.*attack", "^attack"]), ("Release", ["^amp.*release", "^vca.*release", "^release"]), ("Glide", ["^glide", "^portamento", "^porta"]), ("Volume", ["^master ?vol", "^volume", "^output", "^level$"])],
        "filter": [("Cutoff", ["cutoff", "^freq", "frequency"]), ("Reso", ["^reso", "^q$", "^emphasis"]), ("LFO", ["lfo ?(amount|depth)", "^mod ?depth", "^env(elope)? ?(amount|depth)", "^depth$"]), ("Drive", ["^drive"]), ("Mix", mix)],
        "tune": [("Retune", ["retune", "^speed", "correction", "^amount"]), ("Humanize", ["humani"])],
        "pitch": [("Pitch", ["^pitch", "semitone", "^shift", "transpose"]), ("Mix", mix), ("Detune", ["detune", "^fine", "^cents?"])],
        "width": [("Width", ["width", "spread", "^stereo", "^amount"])],
        "sidechain": [("Depth", ["^mix$", "^depth", "^amount", "^duck"]), ("Rate", ["^rate", "^speed"])],
        "glitch": [("Mix", mix)],
        "preamp": [("Drive", ["^drive", "^gain$", "^input", "^preamp", "^mic gain"]), ("Output", ["^output", "^trim"]), ("High", high), ("HPF", hpf), ("Low", low)],
        "suite": [("Output", ["^output", "^gain$"])],
        "meter": [],
    ]

    /// Without the knobs of EQ and dynamics bands that are switched off: a macro on them would do nothing.
    /// A band counts as off when its own switch says so ("Band 1 Used", "Enable 3") or reads "Unused".
    static func awake(_ params: [[String: Any]]) -> [[String: Any]] {
        func title(_ p: [String: Any]) -> String { p["title"] as? String ?? "" }
        let off = offBands(params)
        // Ozone's second set of knobs ("Aux") only works in its mid/side modes
        let aux = { (t: String) in t.range(of: #"^[A-Z]+: Aux "#, options: .regularExpression) != nil }
        return params.filter { p in let t = title(p); return !aux(t) && !off.contains { t.hasPrefix($0.head) && t.hasSuffix($0.tail) } }
    }

    /// The bands that are switched off: how their knobs' titles begin and end, and the switch.
    static func offBands(_ params: [[String: Any]]) -> [(head: String, tail: String, sw: [String: Any])] {
        func title(_ p: [String: Any]) -> String { p["title"] as? String ?? "" }
        let re = try! NSRegularExpression(pattern: #"^(.*?)(used|enabled?|(?:is )?active|state)(?: (\d+))?$"#, options: [.caseInsensitive])
        var off: [(head: String, tail: String, sw: [String: Any])] = []
        for p in params {
            let t = title(p), steps = (p["steps"] as? NSNumber)?.intValue ?? 0
            guard steps == 1 || steps == 2, let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { continue }
            let part = { (i: Int) in Range(m.range(at: i), in: t).map { String(t[$0]) } ?? "" }
            let head = part(1), number = part(3)
            let isBand = head.range(of: #"\bband ?\d+ $"#, options: [.regularExpression, .caseInsensitive]) != nil
            // "… Enable 3" names the band at the end, "Band 3 …" at the start; anything else is no band
            guard isBand != !number.isEmpty else { continue }
            let text = (p["text"] as? String ?? "").lowercased()
            let isOff = text == "unused" || (part(2).lowercased() != "state" && ((p["cur"] as? NSNumber)?.doubleValue ?? 1) == 0)
            if isOff { off.append((head, number.isEmpty ? "" : " " + number, p)) }
        }
        return off
    }
    /// A switch in its "on" position. With three positions FabFilter has 0 Disabled, 1 Enabled, 2 Unused.
    static func onValue(_ sw: [String: Any]) -> Double { (sw["steps"] as? NSNumber)?.intValue == 2 ? 1 : (sw["pmax"] as? NSNumber)?.doubleValue ?? 1 }

    /// The parameters somebody can put on a macro: automatable, not hidden or read-only, no MIDI controllers.
    static func pickable(_ params: [[String: Any]]) -> [[String: Any]] {
        params.filter { p in
            let f = (p["flags"] as? NSNumber)?.intValue ?? 1, t = p["title"] as? String ?? ""
            return f & 1 != 0 && f & (2 | 16 | 32768) == 0 && !t.isEmpty && t.range(of: #"^midi ?(cc|ch)|\bcc ?#?\d+ ?\||after ?touch|pitch ?bend$|^parameter ?#?\d+$"#, options: [.regularExpression, .caseInsensitive]) == nil
        }
    }

    /// The plugin a rack takes for a family: VST3, and the one that runs on this Mac first.
    static func plugin(_ family: String, in library: Library?) -> Plugin? {
        let l = (library?.plugins ?? []).filter { $0.family == family && $0.format == "VST3" && $0.status == "ok" && $0.liveFailed != true }
        return l.first { $0.archs.isEmpty || $0.archs.contains("arm64") || Scanner.machine != "arm64" }
    }

    /// Everything of a plugin or Live device that can go on a macro; nil when it cannot be opened.
    func knobs(_ family: String, library: Library?) -> [[String: Any]]? {
        if family.hasPrefix("live:") {
            guard let spec = StockDevices.specs.first(where: { $0.key.lowercased() == family.dropFirst(5) }),
                  let unit = StockDevices.Unit(name: spec.key, set: [:], raw: [:], base: nil, title: "", wet: false, macros: spec.value.knobs.map(\.label).filter { !RackBuilder.isMidSide($0) }) else { return nil }
            return unit.knobs.enumerated().map { ["id": $0, "title": $1.label] }
        }
        guard let p = RackBuilder.plugin(family, in: library), let all = readParams(p)?["params"] as? [[String: Any]] else { return nil }
        return RackBuilder.pickable(all).map { p in ["id": RackBuilder.pid(p), "title": p["title"] ?? "", "text": p["text"] ?? "", "steps": p["steps"] ?? 0] }
    }

    /// UAD's native plugins label every position of a knob with its current value, so a "2 dB" cannot be found on them.
    /// The DSP edition of the same unit has the same knobs and does tell (it needs no hardware for that).
    static let sameUnit: [String: String] = [
        "UADx 1176 FET Compressor": "UAD UA 1176LN Rev E", "UADx 1176 Rev A Compressor": "UAD UA 1176 Rev A", "UADx 1176AE Compressor": "UAD UA 1176AE",
        "UADx 1176LN Rev E Compressor": "UAD UA 1176LN Rev E", "UADx 175-B Compressor": "UAD UA 175-B", "UADx 176 Compressor": "UAD UA 176",
        "UADx 610-A Preamp and EQ": "UAD UA 610-A", "UADx 610-B Preamp and EQ": "UAD UA 610-B", "UADx API 2500 Bus Compressor": "UAD API 2500",
        "UADx Avalon VT-737 Channel Strip": "UAD Avalon VT-737sp", "UADx Capitol Chambers": "UAD Capitol Chambers",
        "UADx Century Tube Channel Strip": "UAD Century Tube Channel Strip", "UADx EMT 140 Plate Reverb": "UAD EMT 140", "UADx EMT 250 Electronic Reverb": "UAD EMT 250",
        "UADx Empirical Labs Distressor": "UAD Empirical Labs Distressor", "UADx Empirical Labs FATSO Jr": "UAD Empirical Labs FATSO Sr",
        "UADx Empirical Labs FATSO Sr": "UAD Empirical Labs FATSO Sr", "UADx Galaxy Tape Echo": "UAD Galaxy Tape Echo", "UADx LA-2 Compressor": "UAD Teletronix LA-2",
        "UADx LA-2A Gray Compressor": "UAD Teletronix LA-2A Gray", "UADx LA-2A Silver Compressor": "UAD Teletronix LA-2A Silver",
        "UADx Manley VOXBOX Channel Strip": "UAD Manley VOXBOX", "UADx Pure Plate Reverb": "UAD Pure Plate", "UADx Studer A800 Tape Recorder": "UAD Studer A800",
    ]

    /// Takes over a knob's labels where the plugin's own stand still and both editions show the same value at the same position.
    static func borrowScales(_ params: [[String: Any]], from other: [[String: Any]]) -> [[String: Any]] {
        func labels(_ p: [String: Any]) -> Set<String> { Set(((p["samples"] as? [[Any]]) ?? []).compactMap { $0.count > 1 ? $0[1] as? String : nil }) }
        func number(_ p: [String: Any], _ k: String) -> Double { (p[k] as? NSNumber)?.doubleValue ?? -1 }
        let known = Dictionary(other.map { ($0["title"] as? String ?? "", $0) }, uniquingKeysWith: { a, _ in a })
        return params.map { p in
            guard labels(p).count == 1, let q = known[p["title"] as? String ?? ""], labels(q).count > 2, p["text"] as? String == q["text"] as? String,
                  abs(number(p, "cur") - number(q, "cur")) < 0.002, number(p, "pmin") == number(q, "pmin"), number(p, "pmax") == number(q, "pmax") else { return p }
            var out = p
            out["samples"] = q["samples"]
            return out
        }
    }

    /// Reverbs and echoes without a mix knob have a level for the effect and often one for the dry signal.
    static let wetLevels = [#"^wet( gain| level)?$"#, #"^level stereo$"#, #"^volume a$"#]
    static func isWetLevel(_ p: [String: Any]) -> Bool {
        wetLevels.contains { (p["title"] as? String ?? "").range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }
    /// Where the effect level belongs for "Mix 20 %" next to a dry signal at full level: −14 dB, or 2 on a scale up to 10.
    static func solveWet(_ p: [String: Any], percent: Double) -> Double? {
        solve(p, value: percent <= 0 ? -60 : max(-60, 20 * log10(percent / 100)), unit: "dB").flatMap { (p["text"] as? String ?? "").contains("dB") ? $0 : nil }
            ?? min(1, max(0, percent / 100))
    }
    /// The dry level that goes with it: full in a row of effects, off on a return.
    static func dryLevel(_ params: [[String: Any]], returns: Bool) -> (id: UInt32, value: Double)? {
        guard let p = params.first(where: { ($0["title"] as? String ?? "").range(of: #"^(level )?dry( gain| level)?$"#, options: [.regularExpression, .caseInsensitive]) != nil }) else { return nil }
        let lo = (p["pmin"] as? NSNumber)?.doubleValue ?? 0, hi = (p["pmax"] as? NSNumber)?.doubleValue ?? 1
        guard let at = returns ? 0 : solve(p, value: 0, unit: "dB") else { return nil }
        return (pid(p), plain(p, at: at) ?? (lo + at * (hi - lo)))
    }

    /// Section switches some units (UAD Neve 1084, 88RS, Century, EMT 140) start with on "Out", and the knobs that need them.
    static let sections: [(sw: String, knobs: String)] = [
        (#"^(eql|eq in|eq enable|eq)$"#, #"^(hf|mf|hmf|lmf|lf) (gain|freq)|^(high|low) shelf$|^mid (gain|freq)|^[lh](gain|freq)$"#),
        (#"^(hp|lc) enable$"#, #"^(hp|lc) freq"#), (#"^(lp|hc) enable$"#, #"^(lp|hc) freq"#),
        (#"^l/c enable$"#, #"^l/c "#), (#"^gate enable$"#, #"^g/e "#), (#"^gr in$"#, #"^compression$"#),
    ]

    /// The switches of sections that are off although one of their knobs has a macro, each with that macro.
    static func sleeping(_ params: [[String: Any]], mapped: [RackWriter.Mapping]) -> [(param: [String: Any], macro: Int)] {
        // bx_digital V3 mix: the high-pass is off until it has a slope
        let slopes = params.filter { $0["title"] as? String == "High-pass Slope" && $0["text"] as? String == "Off" }.compactMap { s -> (param: [String: Any], macro: Int)? in
            guard let f = params.first(where: { $0["title"] as? String == "High-pass Frequency" }), let m = mapped.first(where: { $0.paramId == pid(f) }) else { return nil }
            return (s, m.macro)
        }
        func title(_ p: [String: Any]) -> String { p["title"] as? String ?? "" }
        func fits(_ t: String, _ pat: String) -> Bool { t.range(of: pat, options: [.regularExpression, .caseInsensitive]) != nil }
        let titles = Dictionary(params.map { (pid($0), title($0)) }, uniquingKeysWith: { a, _ in a })
        return slopes + sections.flatMap { s -> [(param: [String: Any], macro: Int)] in
            guard let knob = mapped.first(where: { fits(titles[$0.paramId] ?? "", s.knobs) }) else { return [] }
            return params.filter { p in
                fits(title(p), s.sw) && (p["steps"] as? NSNumber)?.intValue == 1 && ((p["cur"] as? NSNumber)?.doubleValue ?? 1) == 0
                    && ["out", "off"].contains((p["text"] as? String ?? "").trimmingCharacters(in: .whitespaces).lowercased())
                    && !mapped.contains { $0.paramId == pid(p) }
            }.map { ($0, knob.macro) }
        }
    }

    /// More names makers give the same knob (UAD, Neve, API, Arturia, Valhalla, D16, Ozone …), tried after the role's own.
    static let more: [String: [String]] = [
        "Thresh": [#"^comp ?\d? ?thr"#, #"\bthresh"#, #"^max: input gain"#, #"^l thresh"#, #"^limiter gain"#, #"^density$"#],
        "Ratio": [#"^comp ?\d? ?rat"#, #"\bratio\b"#],
        "Attack": [#"^comp ?\d? ?(atk|attack)"#, #"\battack\b"#, #"^boost depth$"#],
        "Release": [#"time ?c(o)?nst"#, #"^comp ?\d? ?(rcv|rcvr|rec|release)"#, #"recovery"#, #"\brelease\b"#],
        "Output": [#"\boutput\b"#, #"^comp ?\d? ?gain"#, #"make.?up"#, #"^output ?\d"#, #"out ?trim"#, #"output level"#, #"output volume"#, #"^level$"#],
        "Mix": [#"wet ?/ ?dry"#, #"dry ?/ ?wet"#, #"wet ?dry"#, #"^fx$"#, #"echo vol"#, #"parallel mix"#, #"main band 1 mix$"#],
        "Decay": [#"t60"#, #"decay rate"#, #"^damp ?a"#, #"late size"#, #"late feedback"#, #"^feedback$"#, #"^space$"#, #"^time$"#],
        "PreDly": [#"pre.?dly"#, #"predelay"#, #"delay_?ms"#, #"^early delay"#],
        "Feedback": [#"repeats"#, #"^intensity"#, #"recirc"#, #"feedback amount"#, #"^sustain a$"#],
        "Time": [#"echo ?1? ?time"#, #"^d1 time"#, #"echo ?rate"#, #"repeat rate"#, #"^delay time"#, #"^delay [ab]$"#, #"left delay time"#, #"delay 1 amount"#],
        "Tone": [#"^ch\d? ?tr$"#, #"high ?cut"#, #"highcut"#, #"low ?pass"#, #"^treble$"#, #"lp ?freq"#, #"\blpf\b"#, #"hf ?decay"#, #"^brightness$"#],
        "Low": [#"boost ?low"#, #"lowshelf gain"#, #"lo eq gain"#, #"\blf ?gain"#, #"lf boost"#, #"^bass$"#, #"^low$"#, #"^eq (band )?(low|lf)( 1)? gain"#, #"^sub$"#, #"^lgain$"#, #"^lo peak$"#, #"low boost amount"#, #"^gain 63 ?hz"#, #"^lmf gain"#],
        "High": [#"boost ?high"#, #"highshelf gain"#, #"hi eq gain"#, #"\bhf ?gain"#, #"hf boost"#, #"^treble$"#, #"^high$"#, #"^eq (band )?(high|hf)( 1)? gain"#, #"^hi$"#, #"^hgain$"#, #"^hi peak$"#, #"high boost amount"#, #"^gain 8 ?khz"#],
        "Presence": [#"presence gain"#, #"\bmf ?gain"#, #"^mid$"#, #"^middle$"#, #"^presence$"#, #"^eq (band )?(high mid|hmf)( 1)? gain"#, #"^hi presence$"#, #"high-mid boost amount"#, #"^2\.5 ?khz$"#, #"^gain 4 ?khz"#],
        "HPF": [#"highpass"#, #"hp ?filt"#, #"hp ?freq"#, #"low ?cut ?freq"#, #"^low ?cut$"#, #"^lowcut$"#, #"hi pass"#],
        "Drive": [#"input gain"#, #"mic gain"#, #"line gain"#, #"^input level"#, #"input drive"#, #"character drive"#, #"band 1 drive"#, #"^input$"#, #"^saturation$"#, #"^tape drive$"#, #"^in gain$"#, #"^heat$"#, #"^beauty$"#],
        "Amount": [#"main amount$"#, #"main band 1 amount$"#, #"global amount$"#, #"^effect$"#],
        "Gain": [#"^ch\d? ?vol$"#, #"^volume 1"#, #"^input$"#, #"^drive$"#],
        "Width": [#"width percent"#, #"global amount"#, #"stereo width"#, #"^width$"#],
        "Depth": [#"modulation ?depth"#, #"depth"#, #"^ratio$"#, #"main (amount|contrast)$"#, #"^range 1$"#, #"^band 1 range$"#, #"main band 1 comp threshold"#],
        "Rate": [#"mode i rate"#, #"manual rate"#, #"modrate"#, #"lfo rate"#, #"\brate\b"#],
        "Ceiling": [#"output level"#, #"out(put)? ?trim"#, #"max: output level"#],
        "Noise": [#"hiss noise"#, #"^noise"#],
        "Wow": [#"flutter"#, #"wow"#, #"motor"#, #"^instability"#],
        "LFO": [#"modulation ?depth"#, #"lfo ?amount"#, #"mod ?depth"#],
    ]

    /// The knob that makes a dynamics module work; it always gets a macro and starts engaged
    /// (compressor −12 dB, limiter −3 dB, clipper −2 dB) unless the template says otherwise.
    static let dynamicsKnob: [String: String] = ["comp": "Thresh", "limiter": "Thresh", "clipper": "Thresh", "multiband": "Depth", "gate": "Thresh", "deess": "Thresh"]

    /// Every knob label once, so a slot can ask for a knob its role does not list (e.g. "High" on a preamp).
    static let allSpecs: [String: [String]] = {
        var out: [String: [String]] = [:]
        for (_, specs) in macroSpecs { for (label, pats) in specs where out[label] == nil { out[label] = pats } }
        return out
    }()

    static let roleShort: [String: String] = [
        "comp": "Comp", "multiband": "MB", "limiter": "Limit", "clipper": "Clip", "gate": "Gate", "transient": "Trans",
        "deess": "DeEss", "eq": "EQ", "dyneq": "DynEQ", "sat": "Sat", "dist": "Dist", "amp": "Amp", "tape": "Tape",
        "crush": "Crush", "exciter": "Excite", "reverb": "Verb", "delay": "Delay", "chorus": "Chorus", "mod": "Mod",
        "filter": "Filter", "tune": "Tune", "pitch": "Pitch", "width": "Width", "sidechain": "Duck", "glitch": "Glitch",
        "preamp": "Pre", "suite": "Master", "meter": "Meter",
    ]

    /// Live palette indices, one colour family per kind of module.
    static let roleColor: [String: Int] = [
        "comp": 1, "multiband": 1, "limiter": 1, "clipper": 1, "gate": 1, "transient": 1, "deess": 1,
        "eq": 9, "dyneq": 9, "filter": 8, "sat": 14, "dist": 14, "amp": 14, "tape": 16, "crush": 14, "exciter": 3,
        "reverb": 24, "delay": 22, "chorus": 26, "mod": 26, "glitch": 26, "width": 20, "sidechain": 4,
        "preamp": 16, "tune": 12, "pitch": 12, "suite": 13, "meter": 13,
    ]

    /// Starting values engineers commonly reach for. On send/return chains effects run 100 % wet.
    /// Templates add their own per slot (ratio, attack, decay …) on top of these.
    static func targets(role: String, returns: Bool) -> [String: (Double, String)] {
        switch role {
        case "comp": return ["Ratio": (3, ""), "Thresh": (-12, "dB")]
        case "reverb": return ["Mix": (returns ? 100 : 25, "%"), "Decay": (1.8, "s"), "PreDly": (20, "ms")]
        case "delay": return ["Mix": (returns ? 100 : 20, "%"), "Feedback": (30, "%")]
        case "chorus", "mod": return ["Mix": (40, "%")]
        case "limiter": return ["Ceiling": (-1, "dB"), "Thresh": (-3, "dB")]
        case "clipper": return ["Thresh": (-2, "dB")]
        default: return [:]
        }
    }

    // MARK: building

    func start(name: String, annotation: String, slots: [Slot], returns: Bool, library: Library?, load: Bool, core: String? = nil, autoGain: Bool? = nil, paths: [RackWriter.Path] = []) -> Bool {
        lock.lock()
        if _progress.running { lock.unlock(); return false }
        _progress = Progress(running: true, done: 0, total: slots.count, current: "")
        _result = nil
        lock.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let r = build(name: name, annotation: annotation, slots: slots, returns: returns, library: library, load: load, core: core, autoGain: autoGain, paths: paths)
            lock.lock(); _result = r; _progress.running = false; _progress.current = ""; lock.unlock()
        }
        return true
    }

    /// Which macros a chain would get, per module – without saving anything (for the chain's description).
    /// One plan at a time: requests from the page queue up instead of opening plugins side by side.
    private let planLock = NSLock()
    func plan(slots: [Slot], returns: Bool, library: Library?, autoGain: Bool? = nil, paths: [RackWriter.Path] = []) -> [String: Any] {
        planLock.lock(); defer { planLock.unlock() }
        return build(name: "plan", annotation: "", slots: slots, returns: returns, library: library, load: false, autoGain: autoGain, paths: paths, dry: true)
    }

    /// One device as a rack would get it, with its macros, for a rack that exists already (see RackFile).
    func one(_ slot: Slot, library: Library?) -> (device: RackWriter.Device, macros: [RackWriter.Macro], prefix: String, notes: [String])? {
        planLock.lock(); defer { planLock.unlock() }
        var got: (RackWriter.Device, [RackWriter.Macro], String)?
        let r = build(name: "one", annotation: "", slots: [slot], returns: false, library: library, load: false, dry: true) { d, m, p in if d.count == 1 { got = (d[0], m, p[0]) } }
        return got.map { ($0.0, $0.1, $0.2, (r["slotNotes"] as? [String: [String]])?["0"] ?? []) }
    }

    /// An equalizer with a frequency for one of its gains.
    static func tuned(_ slot: Slot) -> Bool { ["eq", "dyneq", "preamp"].contains(slot.role) && bandHz.contains { slot.set[$0.key] != nil && slot.set[$0.value] != nil } }

    /// The low and high cut a slot asks for where the plugin has no knob for them.
    static func missingCuts(_ all: [[String: Any]], _ slot: Slot) -> [String] {
        let open = openBands(all, role: slot.role, macros: ["HPF", "Tone"], set: slot.set).map(\.label) + tunedBands(all, set: slot.set).knobs.map(\.label)
        return [("HPF", "low"), ("Tone", "high")].compactMap { l, word in
            guard let v = slot.set[l], !open.contains(l), match(all, macroSpecs["eq"]?.first { $0.0 == l }?.1 ?? more[l] ?? [], []) == nil else { return nil }
            return "No \(word) cut: \(hzText(v.0)) left out"
        }
    }

    /// Can this plugin do what the slot asks for? The bands it misses or only nearly reaches, in words; nil when it cannot be opened.
    func fit(_ slot: Slot, library: Library?) -> (placed: Int, of: Int, notes: [String])? {
        let asked = RackBuilder.bandHz.filter { slot.set[$0.key] != nil && slot.set[$0.key]!.0 != 0 && slot.set[$0.value] != nil }.map(\.key)
        if slot.family.hasPrefix("live:") {
            guard let spec = StockDevices.specs.first(where: { $0.key.lowercased() == slot.family.dropFirst(5) })?.value else { return nil }
            let ok = asked.filter { l in spec.knobs.contains { $0.label == l } && spec.knobs.contains { $0.label == RackBuilder.bandHz[l] } }
            return (ok.count, asked.count, ok.count == asked.count ? [] : ["Has no band for \(asked.count - ok.count) of the frequencies"])
        }
        guard let p = library?.plugins.first(where: { $0.family == slot.family && $0.format == "VST3" && $0.status == "ok" && $0.liveFailed != true }),
              let all = readParams(p, bands: true)?["params"] as? [[String: Any]] else { return nil }
        let cuts = RackBuilder.missingCuts(all, slot), all4 = asked.count + slot.set.keys.filter { $0 == "HPF" || $0 == "Tone" }.count
        if !RackBuilder.openBands(all, role: slot.role, macros: [], set: slot.set).isEmpty { return (all4 - cuts.count, all4, cuts) }
        let t = RackBuilder.tunedBands(all, set: slot.set)
        return (asked.filter { l in t.knobs.contains { $0.label == l } }.count + all4 - asked.count - cuts.count, all4, t.notes + cuts)
    }

    /// `autoGain`: nil without, else whether its switch starts on (see AutoGain).
    private func build(name: String, annotation: String, slots: [Slot], returns: Bool, library: Library?, load: Bool, core: String? = nil, autoGain: Bool? = nil, paths wanted: [RackWriter.Path] = [], dry: Bool = false, take: (([RackWriter.Device], [RackWriter.Macro], [String]) -> Void)? = nil) -> [String: Any] {
        var byFamily: [String: [Plugin]] = [:]
        for p in library?.plugins ?? [] { byFamily[p.family, default: []].append(p) }

        var devices: [RackWriter.Device] = []
        var macros: [RackWriter.Macro] = []
        var skipped: [String] = []
        // per device: the knobs found for it, main one first
        // per device: the knobs that get a macro first (template's choice or the main knob), then the others
        var found: [[(label: String, param: [String: Any], target: Double?)]] = []
        var later: [[(label: String, param: [String: Any], target: Double?)]] = []
        var roles: [String] = []
        var slotKnobs: [String: [String]] = [:]    // per slot: the knobs its plugin has, on a macro or not
        var shorts: [String] = []                  // per device: what its macro names start with
        var opened: [(d: Int, knob: UInt32, fixed: [(id: UInt32, value: Double)], also: [(id: UInt32, min: Double, max: Double)])] = []     // see openBands
        var wet: [(d: Int, fixed: [(id: UInt32, value: Double)])] = []      // all wet on a path, without a macro
        var allParams: [[[String: Any]]] = []      // per device: every parameter, for filling up the macros
        var exactOf: [Bool] = []                   // per device: only the knobs the chain names
        var slotOf: [Int] = []                     // per device: its slot in `slots`
        var slotNotes: [String: [String]] = [:]     // per slot: values the plugin cannot take exactly
        var unusable: [String] = []                // families whose plugin cannot be opened (crashes, licence)

        for (slotIndex, slot) in slots.enumerated() {
            let items = byFamily[slot.family] ?? []
            let display = items.first?.display ?? slot.family
            if !dry { lock.lock(); _progress.current = display; lock.unlock() }
            defer { if !dry { lock.lock(); _progress.done += 1; lock.unlock() } }

            if slot.family.hasPrefix("live:") {
                let key = String(slot.family.dropFirst(5))
                guard let name = StockDevices.specs.keys.first(where: { $0.lowercased() == key }) else { skipped.append("\(key.capitalized) (cannot go into a rack)"); continue }
                let wet = returns && (slot.role == "reverb" || slot.role == "delay")
                guard let unit = StockDevices.Unit(name: name, set: slot.set, raw: slot.raw, base: slot.base, title: slot.title, wet: wet, macros: slot.macros, range: slot.range) else {
                    skipped.append("\(name) (not in this Live)"); continue
                }
                // its knobs in the form the macro code below uses for plugin parameters; positions are 0...1
                let prms: [[String: Any]] = unit.knobs.enumerated().map { i, k in
                    ["id": NSNumber(value: i), "title": k.label, "flags": 1, "steps": 0, "pmin": 0.0, "pmax": 1.0, "cur": unit.position(i)]
                }
                // all wet on a path of its own: already in the device, and the path's level sets the amount
                let allWet = !slot.path.isEmpty && slot.path != ">" && !slot.macros.contains("Mix") && (slot.set["Mix"]?.0 ?? 0) >= 100
                let knobs = prms.map { (label: $0["title"] as? String ?? "", param: $0, target: Double?.none) }.filter { !(allWet && $0.label == "Mix") }
                slotKnobs[String(slotIndex)] = Array(Set(StockDevices.specs[name]!.knobs.map(\.label) + unit.knobs.map(\.label))).sorted()
                // what the chain asks for first, else the main knob; then what it sets, then the rest
                var first = slot.macros.compactMap { m in knobs.first { $0.label == m } }
                if first.isEmpty, slot.own == nil, let head = knobs.first { first = [head] }
                if !slot.exact, let main = RackBuilder.dynamicsKnob[slot.role], let k = knobs.first(where: { $0.label == main }) { first.removeAll { $0.label == main }; first.insert(k, at: 0) }
                let rest = knobs.filter { k in !first.contains { $0.label == k.label } && (!slot.exact || slot.macros.contains(k.label) || slot.set[k.label] != nil) }
                found.append(first)
                later.append(rest.filter { unit.asked.contains($0.label) } + rest.filter { !unit.asked.contains($0.label) })
                roles.append(slot.role)
                shorts.append(unit.short)
                allParams.append(prms)
                slotOf.append(slotIndex)
                exactOf.append(slot.exact)
                devices.append(RackWriter.Device(cid: [], processorState: "", controllerState: "", params: [], stock: unit))
                continue
            }

            let native = { (p: Plugin) in p.archs.isEmpty || p.archs.contains("arm64") || Scanner.machine != "arm64" }
            guard let p = items.filter({ $0.format == "VST3" && $0.status == "ok" && $0.liveFailed != true }).sorted(by: { native($0) && !native($1) }).first else {
                skipped.append("\(display) (no VST3)"); continue
            }
            if !native(p) { skipped.append("\(display) (Intel only)"); continue }
            let isInstrument = slot.role == "inst"
            if isInstrument && !devices.isEmpty { skipped.append("\(display) (only one instrument per rack)"); continue }
            var info: [String: Any]? = nil
            if let preset = slot.preset, !preset.isEmpty {
                info = readParams(p, preset: preset)
                if (info?["preset"] as? [String: Any])?["applied"] as? Bool != true {
                    skipped.append("preset “\(URL(fileURLWithPath: preset).lastPathComponent)” for \(display) (the plugin did not take it)")
                    info = readParams(p)
                }
            } else {
                info = readParams(p, bands: RackBuilder.tuned(slot))
            }
            guard let info else { skipped.append("\(display) (cannot be opened)"); unusable.append(slot.family); continue }

            var all = (info["params"] as? [[String: Any]]) ?? []
            if let name = RackBuilder.sameUnit[display],
               let other = library?.plugins.first(where: { $0.display == name && $0.format == "VST3" && $0.status == "ok" }),
               let scale = (UADCheck.asleep(other) ? RackBuilder.cached(other) : readParams(other))?["params"] as? [[String: Any]] { all = RackBuilder.borrowScales(all, from: scale) }
            let params = RackBuilder.awake(all)
            var knobs: [(String, [String: Any], Double?)] = []
            var used = Set<UInt32>()
            // A loaded preset keeps its own values; only what the chain asks for explicitly is changed.
            let presetApplied = (info["preset"] as? [String: Any])?["applied"] as? Bool == true, mine = slot.own != nil
            var want = presetApplied ? [:] : RackBuilder.targets(role: slot.role, returns: returns)
            for (k, v) in slot.set { want[k] = v }
            // On a return the first effect is all wet; one behind it keeps the share the chain gives it.
            if returns, slot.role == "reverb" || slot.role == "delay", slot.set["Mix"] == nil || !roles.contains(where: { $0 == "reverb" || $0 == "delay" }) { want["Mix"] = (100, "%") }
            // The role's knobs, plus any knob the template asks for that the role does not list.
            let bands = presetApplied || mine ? [] : RackBuilder.openBands(all, role: slot.role, macros: slot.macros, set: slot.set)
            // A stand-in that lacks most of the named knobs gets the usual ones of its kind instead.
            let exact = slot.exact && 2 * slot.macros.filter { m in bands.contains { $0.label == m } || (RackBuilder.allSpecs[m].flatMap { RackBuilder.match(params, $0, []) }) != nil }.count >= slot.macros.count
            var specs = (RackBuilder.macroSpecs[slot.role] ?? []).filter { !exact || slot.macros.contains($0.0) || slot.set[$0.0] != nil }
            for label in slot.macros + slot.set.keys.sorted() where !specs.contains(where: { $0.0 == label }) {
                if let pats = RackBuilder.allSpecs[label] { specs.append((label, pats)) }
            }
            // Any other equalizer whose gains come with a frequency: the bands that reach them.
            let tuned = presetApplied || !bands.isEmpty || !RackBuilder.tuned(slot) ? (knobs: [], blocked: [], notes: []) : RackBuilder.tunedBands(all, set: slot.set)
            if !tuned.notes.isEmpty { slotNotes[String(slotIndex)] = tuned.notes }
            if !presetApplied {
                for b in bands + tuned.knobs {
                    used.insert(RackBuilder.pid(b.param))
                    knobs.append((b.label, b.param, b.target))
                    for a in b.also { used.insert(a.id) }
                    if !b.fixed.isEmpty || !b.also.isEmpty { opened.append((devices.count, RackBuilder.pid(b.param), b.fixed, b.also)) }
                }
            }
            for o in slot.own ?? [] {
                // by number; by name if a new version of the plugin has numbered them anew
                let same = all.first { RackBuilder.pid($0) == o.id && $0["title"] as? String == o.name }
                guard let prm = same ?? all.first(where: { $0["title"] as? String == o.name }), used.insert(RackBuilder.pid(prm)).inserted else { slotNotes[String(slotIndex), default: []].append("“\(o.name)” is not in this version of the plugin"); continue }
                knobs.append((RackBuilder.shortTitle(o.name, 32), prm, nil))
            }
            let hasLevels = slot.role == "reverb" || slot.role == "delay"
            // Where the bands are opened here, a band knob without one would only turn a filter that is off, or one channel.
            let banded = !bands.isEmpty && !knobs.isEmpty && slot.role != "multiband"
            // the frequencies and widths of those bands are set already; looked up by name they would land on another band
            let placed = banded || !tuned.knobs.isEmpty || !tuned.blocked.isEmpty
            for (label, patterns) in specs where !knobs.contains(where: { $0.0 == label }) && !(banded && RackBuilder.eqBands[label] != nil) && !tuned.blocked.contains(label) && !(placed && RackBuilder.bandKeys.contains(label)) {
                guard let prm = RackBuilder.match(params, patterns + (RackBuilder.more[label] ?? []) + (hasLevels && label == "Mix" ? RackBuilder.wetLevels : []), used,
                                                  stepped: RackBuilder.steppedOK.contains(label)) else { continue }
                used.insert(RackBuilder.pid(prm))
                // A limiter/clipper without a threshold knob uses its input gain instead: −3 dB threshold = +3 dB gain.
                var w = want[label]
                // a de-esser whose threshold stands at the very top does nothing until it is turned down
                if w == nil, !presetApplied, slot.role == "deess", label == "Thresh", ((prm["cur"] as? NSNumber)?.doubleValue ?? 0) > 0.99 { w = (-12, "dB") }
                if label == "Thresh", let v = w, v.1 == "dB", !((prm["title"] as? String ?? "").lowercased().contains("thresh")),
                   slot.role == "limiter" || slot.role == "clipper" { w = (-v.0, v.1) }
                var t = w.flatMap { RackBuilder.solve(prm, value: $0.0, unit: $0.1) }
                if hasLevels, label == "Mix", RackBuilder.isWetLevel(prm) {
                    // "8 %" is not the 8 of a knob from 0 to 10
                    if let v = w, v.1 == "%", !(prm["text"] as? String ?? "").contains("%") { t = RackBuilder.solveWet(prm, percent: v.0) }
                    if let dry = RackBuilder.dryLevel(params, returns: (w?.0 ?? 0) >= 100) { opened.append((devices.count, RackBuilder.pid(prm), [dry], [])) }
                }
                // a Fairchild has one switch for attack and release together: call it what it is
                let timeConst = label == "Release" && (prm["title"] as? String ?? "").range(of: #"time ?c(o)?nst"#, options: [.regularExpression, .caseInsensitive]) != nil
                knobs.append((timeConst ? "Time Const" : label, prm, t))
                let more = RackBuilder.followers(of: prm, in: params)
                if !more.isEmpty { opened.append((devices.count, RackBuilder.pid(prm), [], more.map { (RackBuilder.pid($0), ($0["pmin"] as? Double) ?? 0, ($0["pmax"] as? Double) ?? 1) })) }
            }
            // On a path of its own an effect is all wet and the path's level sets the blend: Mix is fixed instead of taking a macro.
            if !mine, !slot.path.isEmpty, slot.path != ">", !slot.macros.contains("Mix"), (want["Mix"]?.0 ?? 0) >= 100, let i = knobs.firstIndex(where: { $0.0 == "Mix" }), let t = knobs[i].2 {
                let prm = knobs[i].1, lo = (prm["pmin"] as? NSNumber)?.doubleValue ?? 0, hi = (prm["pmax"] as? NSNumber)?.doubleValue ?? 1
                var all = [(id: RackBuilder.pid(prm), value: RackBuilder.plain(prm, at: t) ?? (lo + t * (hi - lo)))]
                for k in opened.indices.reversed() where opened[k].d == devices.count && opened[k].knob == RackBuilder.pid(prm) { all += opened[k].fixed; opened.remove(at: k) }
                wet.append((devices.count, all))
                knobs.remove(at: i)
            }
            for i in knobs.indices {
                guard let r = slot.range[knobs[i].0] else { continue }
                let k = RackBuilder.limit(knobs[i].1, target: knobs[i].2, range: r)
                knobs[i].1 = k.param; knobs[i].2 = k.target
            }
            // Knobs the template leaves to taste come first (in its order), else the main knob;
            // then the knobs that carry a starting value, then the rest.
            slotKnobs[String(slotIndex)] = knobs.map { $0.0 }
            var first = slot.macros.compactMap { m in knobs.first { $0.0 == m || (m == "Release" && $0.0 == "Time Const") } }
            if mine { first = knobs } else if first.isEmpty, let head = knobs.first { first = [head] }
            // Compressors, limiters and clippers always get their working knob on a macro, ahead of everything else.
            if !exact, let main = RackBuilder.dynamicsKnob[slot.role], let k = knobs.first(where: { $0.0 == main }) {
                first.removeAll { $0.0 == main }
                first.insert(k, at: 0)
            }
            let rest = knobs.filter { k in !first.contains { $0.0 == k.0 } }
            found.append(first)
            later.append(rest.filter { $0.2 != nil } + rest.filter { $0.2 == nil })
            roles.append(slot.role)
            shorts.append(mine && slot.role == "suite" && !slot.label.contains("Master") ? "FX" : RackBuilder.roleShort[slot.role] ?? slot.role.capitalized)
            allParams.append(mine ? all : params)
            slotOf.append(slotIndex)
            exactOf.append(exact)
            devices.append(RackWriter.Device(
                cid: RackBuilder.bytes(info["cid"] as? String ?? ""),
                processorState: info["proc"] as? String ?? "",
                controllerState: info["ctrl"] as? String ?? "",
                params: [], instrument: isInstrument,
                // "Plugin · Preset", for the rack's chain name and info text
                name: presetApplied ? "\(display) · \(URL(fileURLWithPath: slot.preset ?? "").deletingPathExtension().lastPathComponent)" : ""))
        }

        guard !devices.isEmpty else {
            return ["ok": false, "msg": "None of these plugins can go into a rack as VST3.", "skipped": skipped, "unusable": unusable]
        }

        // Side by side: a path whose plugins all dropped out would be a second dry signal, so it goes too. A path meant to be dry stays.
        let named = Set(wanted.map(\.id) + [">"])
        for d in devices.indices { let p = slots[slotOf[d]].path; devices[d].path = named.contains(p) && slots[slotOf[d]].role != "inst" ? p : "" }
        var paths = wanted.filter { p in devices.contains { $0.path == p.id } || !slots.contains { $0.path == p.id } }
        if paths.count < 2 { paths = []; for d in devices.indices { devices[d].path = "" } }

        // Main knob of every module first, then second knobs, up to 16 macros.
        let shortCount = Dictionary(grouping: shorts, by: { $0 }).mapValues(\.count)
        var shortSeen: [String: Int] = [:]
        let prefixes: [String] = shorts.map { short in
            shortSeen[short, default: 0] += 1
            return shortCount[short]! > 1 ? "\(short)\(shortSeen[short]!)" : short
        }
        // Phase 1: every module's first-choice knobs, taking turns; phase 2: the remaining knobs, taking turns.
        var queue: [(d: Int, knob: (label: String, param: [String: Any], target: Double?))] = []
        // Phase 0: the working knob of every compressor / limiter / clipper, so none is left without a macro.
        var dyn: [[(label: String, param: [String: Any], target: Double?)]] = []
        for (d, knobs) in found.enumerated() {
            if slots[slotOf[d]].own != nil {
                // picked by hand: all of them, before anything PlugShelf adds
                dyn.append(knobs); found[d] = []; later[d] = []
            } else if roles[d] == "inst" {
                // the synth's own knobs (cutoff, resonance, envelope …) come before everything else, up to 6
                let all = knobs + later[d]
                dyn.append(Array(all.prefix(6)))
                found[d] = []
                later[d] = Array(all.dropFirst(6))
            } else if let main = RackBuilder.dynamicsKnob[roles[d]], let k = knobs.first, k.label == main {
                dyn.append([k]); found[d].removeFirst()
            } else { dyn.append([]) }
        }
        // Then every module's second knob (so each plugin has two before any gets a third), then the rest.
        var second: [[(label: String, param: [String: Any], target: Double?)]] = later.map { _ in [] }
        var wishes = second
        for d in later.indices {
            // what a chain wants beyond two knobs of one plugin comes after the second knob of the others
            wishes[d] = Array(found[d].dropFirst(max(0, 2 - dyn[d].count))); found[d].removeLast(wishes[d].count)
            let have = dyn[d].count + found[d].count
            if have < 2, !later[d].isEmpty { second[d] = Array(later[d].prefix(2 - have)); later[d].removeFirst(second[d].count) }
        }
        var laterQueue: [(d: Int, knob: (label: String, param: [String: Any], target: Double?))] = []
        for (k, phase) in [dyn, found, second, wishes, later].enumerated() {
            var round = 0
            while true {
                var any = false
                for (d, knobs) in phase.enumerated() where round < knobs.count { any = true; if k < 3 { queue.append((d, knobs[round])) } else { laterQueue.append((d, knobs[round])) } }
                if !any { break }
                round += 1
            }
        }
        // a plugin whose own knobs give fewer than two macros takes further knobs before the others get more
        var reserve = 0
        do {
            var have = [Int](repeating: 0, count: devices.count)
            for q in queue { have[q.d] += 1 }
            for d in devices.indices {
                let need = exactOf[d] ? 0 : devices[d].instrument ? 6 : 2     // a synth gets at least 6
                if have[d] < need { reserve += min(need - have[d], RackBuilder.extraKnobs(allParams[d]).count) }
            }
        }
        // Auto Gain takes the last macro if there is room beside the knobs the chain asks for; only fillers make way.
        // Before it goes into a rack, Live must have found the plugin – a plan shows it anyway.
        // The knobs keep the places the plan shows either way.
        let levelled = autoGain != nil && AutoGain.fits(roles: roles, returns: returns) && queue.count + reserve + wishes.reduce(0) { $0 + $1.count } + paths.count < 16
        var levelNote = "", levelReady = true
        if levelled {
            var st = AutoGain.status()
            if !dry, !st.installed || !st.current { _ = AutoGain.install(); st.ready = st.ready && st.installed }
            levelReady = st.ready
            if !st.ready { levelNote = "Auto Gain is missing in this rack: Live has not found it yet. Restart Live, then build the rack again" }
        }
        let room = (levelled ? 15 : 16) - paths.count      // every path has its level on a macro
        queue += laterQueue.prefix(max(0, room - queue.count - reserve))
        for (d, knob) in queue where macros.count < room {
            do {
                let (label, prm, target) = knob
                // Live maps a macro linearly onto the parameter's own units (e.g. -60…0 dB).
                let lo = (prm["pmin"] as? Double) ?? 0, hi = (prm["pmax"] as? Double) ?? 1
                let norm = target ?? (prm["cur"] as? Double ?? 0)
                let plain = RackBuilder.plain(prm, at: norm) ?? (lo + norm * (hi - lo))
                let pos = hi != lo ? max(0, min(1, (plain - lo) / (hi - lo))) : 0
                devices[d].params.append(RackWriter.Mapping(paramId: RackBuilder.pid(prm), macro: macros.count, min: lo, max: hi))
                macros.append(RackWriter.Macro(name: "\(prefixes[d]) \(label)", value: (pos * 127 * 1000).rounded() / 1000))
            }
        }

        // Every plugin gets at least 2 macros, and a rack at least 8: further useful knobs, taking turns across the modules.
        var used = devices.map { Set($0.params.map(\.paramId)) }
        for w in wet { used[w.d].formUnion(w.fixed.map(\.id)) }
        // the other channel of a knob that has a macro follows it (see twin) and needs none of its own
        for d in devices.indices {
            for prm in allParams[d] where used[d].contains(RackBuilder.pid(prm)) {
                if let t = RackBuilder.twin(of: prm, in: allParams[d]) { used[d].insert(RackBuilder.pid(t)) }
            }
        }
        // not the frequency or switch of an opened band: on a macro of its own it would start at the plugin's value again
        let picks = allParams.enumerated().map { d, ps in
            let held = Set(opened.filter { $0.d == d }.flatMap { $0.fixed.map(\.id) })
            return RackBuilder.extraKnobs(ps).filter { !held.contains(RackBuilder.pid($0)) }
        }
        func addExtra(_ d: Int) -> Bool {
            guard macros.count < room, let prm = picks[d].first(where: { !used[d].contains(RackBuilder.pid($0)) }) else { return false }
            used[d].insert(RackBuilder.pid(prm))
            var title = prm["title"] as? String ?? ""
            if let t = RackBuilder.twin(of: prm, in: allParams[d]) { used[d].insert(RackBuilder.pid(t)); title = RackBuilder.side(title)?.base ?? title }
            let lo = (prm["pmin"] as? Double) ?? 0, hi = (prm["pmax"] as? Double) ?? 1
            let norm = prm["cur"] as? Double ?? 0
            let plain = RackBuilder.plain(prm, at: norm) ?? (lo + norm * (hi - lo))
            let pos = hi != lo ? max(0, min(1, (plain - lo) / (hi - lo))) : 0
            devices[d].params.append(RackWriter.Mapping(paramId: RackBuilder.pid(prm), macro: macros.count, min: lo, max: hi))
            macros.append(RackWriter.Macro(name: "\(prefixes[d]) \(RackBuilder.shortTitle(title))",
                                           value: (pos * 127 * 1000).rounded() / 1000))
            return true
        }
        // a synth gets more (it is what you play): at least 6, an effect at least 2
        for d in devices.indices where !exactOf[d] { while devices[d].params.count < (devices[d].instrument ? 6 : 2), addExtra(d) {} }
        let least = RackBuilder.minMacros - (levelled ? 1 : 0) - paths.count
        while macros.count < least {
            var any = false
            for d in devices.indices where macros.count < least && slots[slotOf[d]].own == nil { if addExtra(d) { any = true } }
            if !any { break }
        }

        // Number the macros in the order of the modules, so the rack reads left to right like the chain.
        var ordered: [RackWriter.Macro] = []
        for d in devices.indices {
            for i in devices[d].params.indices {
                ordered.append(macros[devices[d].params[i].macro])
                devices[d].params[i].macro = ordered.count - 1
            }
        }
        macros = ordered
        for (d, dev) in devices.enumerated() where !slots[slotOf[d]].vals.isEmpty {
            for p in dev.params {
                let n = macros[p.macro].name, label = n.hasPrefix(prefixes[d] + " ") ? String(n.dropFirst(prefixes[d].count + 1)) : n
                if let v = slots[slotOf[d]].vals[label] { macros[p.macro].value = min(127, max(0, v)) }
            }
        }

        // per slot: the knob labels on macros (for the chain's description)
        var slotMacros: [String: [String]] = [:], slotNumbers: [String: [Int]] = [:]     // numbers: 1-16, as in Live
        for (d, dev) in devices.enumerated() {
            slotNumbers[String(slotOf[d])] = dev.params.map { $0.macro + 1 }
            slotMacros[String(slotOf[d])] = dev.params.map { m in
                let n = macros[m.macro].name, label = n.hasPrefix(prefixes[d] + " ") ? String(n.dropFirst(prefixes[d].count + 1)) : n
                let names = slots[slotOf[d]].names
                if !names.isEmpty, let mine = names[label] ?? names[allParams[d].first { RackBuilder.pid($0) == m.paramId }?["title"] as? String ?? label] { macros[m.macro].name = mine }
                return label
            }
        }
        // Units with separate left and right knobs: one macro moves both sides.
        for d in devices.indices where devices[d].stock == nil && slots[slotOf[d]].own == nil {
            for m in devices[d].params {
                guard let prm = allParams[d].first(where: { RackBuilder.pid($0) == m.paramId }), let t = RackBuilder.twin(of: prm, in: allParams[d]),
                      !devices[d].params.contains(where: { $0.paramId == RackBuilder.pid(t) }) else { continue }
                devices[d].params.append(RackWriter.Mapping(paramId: RackBuilder.pid(t), macro: m.macro, min: m.min, max: m.max))
            }
        }
        // The bands opened for a macro: switched on, with their shape and frequency (the same value at both ends).
        for o in opened {
            guard let macro = devices[o.d].params.first(where: { $0.paramId == o.knob })?.macro else { continue }
            for a in o.also { devices[o.d].params.append(RackWriter.Mapping(paramId: a.id, macro: macro, min: a.min, max: a.max)) }
            // bands may share a setting (the mid/side switch): it goes in once
            for f in o.fixed where !devices[o.d].params.contains(where: { $0.paramId == f.id }) { devices[o.d].params.append(RackWriter.Mapping(paramId: f.id, macro: macro, min: f.value, max: f.value)) }
        }
        for w in wet {
            guard let macro = devices[w.d].params.first?.macro else { continue }
            for f in w.fixed where !devices[w.d].params.contains(where: { $0.paramId == f.id }) { devices[w.d].params.append(RackWriter.Mapping(paramId: f.id, macro: macro, min: f.value, max: f.value)) }
        }
        // Some units start with their EQ or filters switched out: a macro on High would do nothing.
        for d in devices.indices where devices[d].stock == nil {
            for (sw, macro) in RackBuilder.sleeping(allParams[d], mapped: devices[d].params) {
                // the same value at both ends, so the switch stays in wherever the macro stands
                let on = (sw["pmax"] as? NSNumber)?.doubleValue ?? 1
                devices[d].params.append(RackWriter.Mapping(paramId: RackBuilder.pid(sw), macro: macro, min: on, max: on))
            }
            // the same for a band picked by hand that the plugin starts without
            guard slots[slotOf[d]].own != nil else { continue }
            let titles = Dictionary(allParams[d].map { (RackBuilder.pid($0), $0["title"] as? String ?? "") }, uniquingKeysWith: { a, _ in a })
            for o in RackBuilder.offBands(allParams[d]) where !devices[d].params.contains(where: { $0.paramId == RackBuilder.pid(o.sw) }) {
                guard let m = devices[d].params.first(where: { let t = titles[$0.paramId] ?? ""; return t.hasPrefix(o.head) && t.hasSuffix(o.tail) }) else { continue }
                let on = RackBuilder.onValue(o.sw)
                devices[d].params.append(RackWriter.Mapping(paramId: RackBuilder.pid(o.sw), macro: m.macro, min: on, max: on))
            }
        }
        for i in paths.indices {
            paths[i].macro = macros.count
            macros.append(RackWriter.Macro(name: "\(paths[i].name) Level", value: paths[i].position))
        }
        if levelled, levelReady || dry, let on = autoGain {
            devices = AutoGain.wrap(devices, macro: macros.count, on: on)
            macros.append(RackWriter.Macro(name: AutoGain.macro, value: on ? 127 : 0))
        }
        take?(devices, macros, prefixes)
        if dry { return ["ok": true, "slotNotes": slotNotes, "autoGain": levelled ? macros.count : 0, "levelReady": levelReady, "paths": Dictionary(uniqueKeysWithValues: paths.map { ($0.id, ($0.macro ?? -1) + 1) }), "macros": macros.map(\.name), "macroValues": macros.map(\.value), "slotMacros": slotMacros, "slotNumbers": slotNumbers, "slotKnobs": slotKnobs, "skipped": skipped, "unusable": unusable] }

        guard let lib = Ableton.userLibrary() else { return ["ok": false, "msg": "No Ableton User Library found"] }
        let instrument = devices.first?.instrument == true
        let folder = lib.appendingPathComponent(instrument ? "Presets/Instruments/Instrument Rack/PlugShelf Instruments"
                                                          : "Presets/Audio Effects/Audio Effect Rack/PlugShelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = RackBuilder.fileName(name)
        let file = folder.appendingPathComponent(safe + ".adg")
        // Plugins do not show a preset that comes with the rack, and Live ignores device titles in a rack preset:
        // the presets go into the chain's name (shown in the rack's chain list) and the rack's info text.
        let presetNames = devices.map(\.name).filter { !$0.isEmpty }
        let chainName = presetNames.joined(separator: "  |  ")
        let info = presetNames.isEmpty ? annotation : ([annotation] + ["Presets: " + presetNames.joined(separator: ", ")]).filter { !$0.isEmpty }.joined(separator: " – ")
        let xml = RackWriter.xml(name: name, annotation: info, devices: devices, macros: macros, instrument: instrument, chainName: chainName, paths: paths)
        guard let gz = RackWriter.gzip(Data(xml.utf8)), (try? gz.write(to: file, options: .atomic)) != nil else {
            return ["ok": false, "msg": "Cannot save the rack"]
        }

        var out: [String: Any] = ["ok": true, "slotNotes": slotNotes, "path": file.path, "name": safe, "macros": macros.map(\.name),
                                  "devices": slotOf.count, "autoGain": levelled && levelReady, "levelNote": levelNote, "skipped": skipped, "instrument": instrument, "slotMacros": slotMacros, "unusable": unusable]
        if let core, !instrument {
            // no instrument plug-in for this chain: one of Live's own Drum Racks goes first (e.g. a percussion kit)
            out["core"] = core
            if load {
                let c = Ableton.send(["op": "load_core", "root": "drums", "name": core, "instrument": true], timeout: 2)
                if c["ok"] as? Bool != true { out["coreMsg"] = c["msg"] ?? "Live did not load \(core)" }
            }
        }
        if load {
            let r = instrument ? RackBuilder.loadInstrumentIntoLive(safe) : RackBuilder.loadIntoLive(safe)
            out["loaded"] = r["ok"] as? Bool ?? false
            out["msg"] = r["msg"] ?? ""
            if r["offline"] as? Bool == true { out["offline"] = true }
        }
        return out
    }

    /// Asks the Live script to load the preset; Live needs a moment to notice a new file.
    static func loadIntoLive(_ name: String) -> [String: Any] {
        var r: [String: Any] = [:]
        for attempt in 0..<12 {
            r = Ableton.send(["op": "load_preset", "folder": "PlugShelf", "name": name], timeout: 1.5)
            if r["ok"] as? Bool == true || r["offline"] as? Bool == true || r["retry"] as? Bool != true { return r }
            if attempt == 3 { _ = Ableton.send(["op": "rescan_browser"], timeout: 1) }
            Thread.sleep(forTimeInterval: 0.8)
        }
        return r
    }

    /// An Instrument Rack goes onto a MIDI track without an instrument (a new one after the selected track if needed).
    static func loadInstrumentIntoLive(_ name: String, folder: String = "PlugShelf Instruments", instrument: Bool = true) -> [String: Any] {
        var r: [String: Any] = [:]
        for attempt in 0..<12 {
            r = Ableton.send(["op": "load_user", "folder": folder, "name": name + ".adg", "instrument": instrument], timeout: 1.5)
            if r["ok"] as? Bool == true || r["offline"] as? Bool == true { return r }
            if attempt == 3 { _ = Ableton.send(["op": "rescan_browser"], timeout: 1) }
            Thread.sleep(forTimeInterval: 0.8)
        }
        return r
    }

    static let minMacros = 8

    /// Further knobs worth a macro when a rack has fewer than 8: the musically useful ones first, then any
    /// other automatable, continuous knob – never bypass, mode or meter switches, MIDI learn and the like.
    static func extraKnobs(_ params: [[String: Any]]) -> [[String: Any]] {
        let skip = try! NSRegularExpression(pattern: #"\bcc ?#?\d|after ?touch|pitch ?bend|bypass|^on$|on/off|power|enable|active|midi|learn|program|preset|meter|oversampl|^parameter ?#|^param ?\d|mode$|^mode|select|link|solo|mute|polarity|invert|channel|zoom|page|^ui|display|undo|redo|^sync|panic|reset|random|lock|^hq|quality|latency|^tuning|voices|^poly|^unison voices|velocity|aftertouch|pitch ?bend|mod ?wheel|^bank"#, options: .caseInsensitive)
        let good = [#"^gain ?scale"#, #"^mix"#, #"dry ?/ ?wet|^wet"#, #"^amount"#, #"^drive|^satur"#, #"cutoff"#, #"^reso"#, #"^input"#, #"thresh"#, #"^attack"#, #"^release"#,
                    #"^decay"#, #"^time|delay time"#, #"^feedback"#, #"^size"#, #"pre.?delay"#, #"^width"#, #"^depth"#, #"^rate|^speed"#, #"^tone|^colou?r|^character"#,
                    #"^low|^bass"#, #"^high|^treble|^air"#, #"^mid"#, #"^freq"#, #"^macro|^timbre|^brightness"#, #"^output|^gain$|^level$|^volume"#]
        func title(_ p: [String: Any]) -> String { p["title"] as? String ?? "" }
        let ok = params.filter { p in
            let f = (p["flags"] as? Int) ?? 1
            let t = title(p)
            // automatable, not read-only / hidden / program change / bypass; continuous or with many steps
            guard f & 1 != 0, f & (2 | 16 | 32768 | 65536) == 0, !t.isEmpty else { return false }
            let steps = (p["steps"] as? Int) ?? 0
            guard steps == 0 || steps > 8 else { return false }
            return skip.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) == nil
        }
        var out: [[String: Any]] = []
        var seen = Set<UInt32>()
        for pat in good {
            for p in ok where !seen.contains(pid(p)) && title(p).range(of: pat, options: [.regularExpression, .caseInsensitive]) != nil {
                out.append(p); seen.insert(pid(p))
            }
        }
        for p in ok where !seen.contains(pid(p)) { out.append(p); seen.insert(pid(p)) }
        // a plugin with only stepped controls (e.g. Studio D Chorus: one mode selector) offers those
        if out.isEmpty {
            out = params.filter { p in
                let f = (p["flags"] as? Int) ?? 1, t = title(p), steps = (p["steps"] as? Int) ?? 0
                return f & 1 != 0 && f & (2 | 16 | 32768 | 65536) == 0 && steps >= 2 && !t.isEmpty
                    && t.range(of: #"\bcc ?#?\d|after ?touch|pitch ?bend|bypass|power|meter|midi|program|preset|oversampl|dither"#, options: [.regularExpression, .caseInsensitive]) == nil
            }
        }
        return out
    }

    /// "Left Lat Threshold" → left, "Threshold"; nil when the title names no channel.
    static func side(_ title: String) -> (left: Bool, base: String)? {
        // the two heads of a tape echo ("Volume A", "Volume B")
        if let m = title.range(of: #"^(volume|sustain) [ab]$"#, options: [.regularExpression, .caseInsensitive]) {
            return (title[m].last!.lowercased() == "a", String(title.dropLast(2)))
        }
        var left: Bool?
        var rest: [String] = []
        for w in title.split(separator: " ").map(String.init) {
            switch w.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "()[]-_:")) {
            case "l", "left": if left != nil { return nil }; left = true
            case "r", "right": if left != nil { return nil }; left = false
            case "lat", "vert", "lat/vert": continue       // the Fairchild's second name for the two channels
            default: rest.append(w)
            }
        }
        guard let left, !rest.isEmpty else { return nil }
        return (left, rest.joined(separator: " "))
    }

    /// The same knob for the other channel, when both have the same range and stand at the same value.
    /// Knobs set differently on purpose (the two times of a ping-pong delay) stay separate.
    static func twin(of p: [String: Any], in params: [[String: Any]]) -> [String: Any]? {
        guard let me = side(p["title"] as? String ?? ""), me.base.range(of: #"\bpan\b|balance"#, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        let hits = params.filter { q in
            guard pid(q) != pid(p), let s = side(q["title"] as? String ?? "") else { return false }
            return s.left != me.left && s.base.lowercased() == me.base.lowercased()
        }
        func n(_ q: [String: Any], _ k: String) -> Double { (q[k] as? NSNumber)?.doubleValue ?? -1 }
        guard hits.count == 1, let t = hits.first, n(t, "pmin") == n(p, "pmin"), n(t, "pmax") == n(p, "pmax"), n(t, "steps") == n(p, "steps"),
              abs(n(t, "cur") - n(p, "cur")) < 0.001 else { return nil }
        return t
    }

    /// A short macro label from a plugin's parameter title ("Amplifier Env Release" → "Amp Env Release").
    static func shortTitle(_ t: String, _ limit: Int = 16) -> String {
        var s = t.replacingOccurrences(of: "Amplifier", with: "Amp").replacingOccurrences(of: "Frequency", with: "Freq")
            .replacingOccurrences(of: #"^[A-Z]+: (Stereo/Main )?"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "Resonance", with: "Reso").replacingOccurrences(of: "Envelope", with: "Env")
        if s.count > limit { s = String(s.prefix(limit)).trimmingCharacters(in: .whitespaces) }
        return s
    }

    // MARK: helpers

    static func pid(_ p: [String: Any]) -> UInt32 {
        if let n = p["id"] as? NSNumber { return n.uint32Value }
        return 0
    }

    static func bytes(_ hex: String) -> [UInt8] {
        var out: [UInt8] = []
        var i = hex.startIndex
        while i < hex.endIndex, let j = hex.index(i, offsetBy: 2, limitedBy: hex.endIndex) {
            out.append(UInt8(hex[i..<j], radix: 16) ?? 0)
            i = j
        }
        return out
    }

    static func fileName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let cleaned = s.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "PlugShelf Rack" : String(cleaned.prefix(80))
    }

    /// First usable parameter whose title matches the patterns, tried in order.
    /// Knobs that may be stepped switches on vintage units (a 4-position ratio, a 6-position attack); never Mix, Width or Rate.
    static let steppedOK: Set<String> = ["Thresh", "Ratio", "Attack", "Release", "Time", "Drive", "Gain", "Output", "HPF", "Low", "High", "Presence", "Tone", "PreDly", "Decay", "Freq"]

    static func match(_ params: [[String: Any]], _ patterns: [String], _ used: Set<UInt32>, stepped allowStepped: Bool = false) -> [String: Any]? {
        let usable = params.filter { p in
            let f = (p["flags"] as? Int) ?? 0
            let steps = (p["steps"] as? Int) ?? 0
            // read-only, hidden, program change, bypass; and switches. Some makers (Softube, IK) give every knob
            // a step count (e.g. 60 or 238 positions) – those are knobs; real switches have a handful of positions.
            return f & (1 << 1) == 0 && f & (1 << 4) == 0 && f & (1 << 15) == 0 && f & (1 << 16) == 0 && (steps == 0 || steps >= 12)
                && !used.contains(pid(p))
        }
        for pat in patterns {
            guard let re = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else { continue }
            if let hit = usable.first(where: { p in
                let t = (p["title"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                return re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
            }) { return hit }
        }
        // Stepped knobs (attack, release, ratio of UAD/Neve/API units with 3–11 positions) when nothing continuous fits;
        // on/off switches (1 step) stay out.
        guard allowStepped else { return nil }
        let stepped = params.filter { p in
            let f = (p["flags"] as? Int) ?? 0
            let steps = (p["steps"] as? Int) ?? 0
            return f & (1 << 1) == 0 && f & (1 << 4) == 0 && f & (1 << 15) == 0 && f & (1 << 16) == 0 && steps >= 2 && steps < 12
                && !used.contains(pid(p))
        }
        for pat in patterns {
            guard let re = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else { continue }
            if let hit = stepped.first(where: { p in
                let t = (p["title"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                return re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
            }) { return hit }
        }
        return nil
    }

    private static let number = try! NSRegularExpression(pattern: #"[-+]?\d+(?:[.,]\d+)?"#)

    private static func parse(_ text: String, unit: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.lowercased().contains("inf") { return t.contains("-") ? -1000 : 1000 }
        guard let m = number.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let r = Range(m.range, in: t),
              var v = Double(t[r].replacingOccurrences(of: ",", with: ".")) else { return nil }
        let low = t.lowercased()
        if unit == "s" && low.contains("ms") { v /= 1000 }
        if unit == "ms" && low.range(of: #"\d\s*s\b"#, options: .regularExpression) != nil && !low.contains("ms") { v *= 1000 }
        return v
    }

    /// The parameter's plain value at a normalized position, from the sampled curve.
    static func plain(_ prm: [String: Any], at norm: Double) -> Double? {
        guard let samples = prm["samples"] as? [[Any]] else { return nil }
        let pts: [(Double, Double)] = samples.compactMap { s in
            guard s.count >= 3, let n = s[0] as? Double, let p = s[2] as? Double else { return nil }
            return (n, p)
        }
        guard pts.count >= 2 else { return nil }
        for k in 1..<pts.count where pts[k].0 >= norm {
            let (n0, p0) = pts[k - 1], (n1, p1) = pts[k]
            return n1 == n0 ? p0 : p0 + (norm - n0) / (n1 - n0) * (p1 - p0)
        }
        return pts.last?.1
    }

    /// The normalized value at which the plugin shows `value` (e.g. 25 %), from its sampled labels.
    static func solve(_ prm: [String: Any], value: Double, unit: String) -> Double? {
        guard let samples = prm["samples"] as? [[Any]] else { return nil }
        // "1 s" has no place on a decay knob that goes from 0 to 100 %
        if ["s", "ms", "hz", "khz", "db"].contains(unit.lowercased()), samples.contains(where: { $0.count > 1 && ($0[1] as? String ?? "").contains("%") }) { return nil }
        var pts: [(Double, Double)] = samples.compactMap { s in
            guard s.count >= 2, let n = s[0] as? Double, let t = s[1] as? String, let v = parse(t, unit: unit) else { return nil }
            return (n, v)
        }
        // A plugin that labels every position the same cannot tell us where a value sits.
        guard pts.count >= 2, Set(pts.map { ($0.1 * 1000).rounded() }).count >= 3 else { return nil }
        // A percentage shown as 0…1
        if unit == "%", (pts.map(\.1).max() ?? 0) <= 1.0001, !samples.contains(where: { ($0.last as? String ?? "").contains("%") }) {
            pts = pts.map { ($0.0, $0.1 * 100) }
        }
        for k in 1..<pts.count {
            let (n0, v0) = pts[k - 1], (n1, v1) = pts[k]
            if (v0 <= value && value <= v1) || (v1 <= value && value <= v0) {
                if v1 == v0 { return n0 }
                return n0 + (value - v0) / (v1 - v0) * (n1 - n0)
            }
        }
        return nil
    }

    /// Parameters and default state of a VST3 plugin, from cache or a helper process (two tries:
    /// the very first launch of a freshly installed app can be slowed down by macOS' checks).
    /// `bands`: with the scales of an equalizer's frequency and width knobs, which older caches lack.
    func readParams(_ p: Plugin, preset: String? = nil, bands: Bool = false) -> [String: Any]? {
        let start = Date()
        if let o = readParamsOnce(p, preset: preset, bands: bands) { return o }
        // once more after a crash; a plugin that hung (a licence window nobody can answer) would only hang again
        return Date().timeIntervalSince(start) > 20 ? nil : readParamsOnce(p, preset: preset, bands: bands)
    }

    /// How long a plugin that could not be opened is left alone. Not for ever: a licence can come back without the file changing.
    static let failedFor: TimeInterval = 3 * 86400
    static func failedRecently(_ mark: URL, now: Date = Date()) -> Bool {
        guard let t = try? FileManager.default.attributesOfItem(atPath: mark.path)[.modificationDate] as? Date else { return false }
        return now.timeIntervalSince(t) < failedFor
    }
    static func forgetFailure(_ p: Plugin) {
        try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent(cacheKey(p) + ".failed"))
    }
    /// The name of a plugin's file in the cache: it changes with the plugin.
    static func cacheKey(_ p: Plugin) -> String { Classify.stableId(p.path, p.liveName, String(Int(p.mtime))) }

    /// What is known of a plugin already, without opening it.
    static func cached(_ p: Plugin) -> [String: Any]? {
        (try? Data(contentsOf: cacheDir.appendingPathComponent(cacheKey(p) + ".json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    func readParamsOnce(_ p: Plugin, preset: String? = nil, bands: Bool = false) -> [String: Any]? {
        var key = RackBuilder.cacheKey(p)
        if let preset {
            let mt = (try? FileManager.default.attributesOfItem(atPath: preset)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            key = Classify.stableId(key, preset, String(Int(mt)))
        }
        let cache = RackBuilder.cacheDir.appendingPathComponent(key + ".json")
        var before: [String: Any]?          // an older cache without the scale of its EQ knobs: good enough if the plugin does not open now
        if let d = try? Data(contentsOf: cache), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            let v = (o["v"] as? NSNumber)?.intValue ?? 0
            let old = bands && v < 5 || v < 4 && ((o["params"] as? [[String: Any]]) ?? []).contains {
                $0["samples"] == nil && ($0["title"] as? String ?? "").range(of: ParamsMode.later, options: [.regularExpression, .caseInsensitive]) != nil
            }
            if !old { return o }
            before = o
        }
        // a plugin that crashed or refused to open is left alone for a while, or until it changes (the key holds its file date)
        let failed = RackBuilder.cacheDir.appendingPathComponent(key + ".failed")
        if RackBuilder.failedRecently(failed) { return before }

        let exe = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: exe)
        proc.arguments = ["--params", p.path, p.liveName, cache.path] + (preset.map { [$0] } ?? [])
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in done.signal() }
        do { try proc.run() } catch { return before }
        if done.wait(timeout: .now() + 30) == .timedOut {
            proc.terminate()
            // a plugin that hangs ignores the polite request
            if done.wait(timeout: .now() + 2) == .timedOut { kill(proc.processIdentifier, SIGKILL) }
            return before
        }
        guard let d = try? Data(contentsOf: cache), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            if let before { return before }
            // remembered only for a real failure of the helper (crash, licence error), not for a slow first start
            if proc.terminationReason == .uncaughtSignal || proc.terminationStatus != 0 { FileManager.default.createFile(atPath: failed.path, contents: nil) }
            return nil
        }
        // the plugin did not open this time and the older cache is still there: keep it, and do not try at every chain
        if before != nil, ((o["v"] as? NSNumber)?.intValue ?? 0) < 4 {
            var kept = o
            kept["v"] = 4
            if let d = try? JSONSerialization.data(withJSONObject: kept) { try? d.write(to: cache, options: .atomic) }
        }
        return o
    }
}
