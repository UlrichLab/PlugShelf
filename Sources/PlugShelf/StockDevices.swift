import AppKit
import Foundation

/// Live's own devices inside a rack PlugShelf builds.
///
/// Nothing of Ableton's is shipped: the device's XML comes from a preset in the Core Library of the Live
/// installed on this Mac. PlugShelf sets the chain's starting values in it and puts knobs on the rack's macros.
///
/// A mapping is a `KeyMidi` element in the parameter (channel 16, note = macro index) and its `MidiControllerRange`
/// in the parameter's own units. How a macro position becomes a value differs per parameter; the curves below were
/// measured on the racks in Live 12.4's Core Library.
enum StockDevices {
    enum Curve {
        case lin, log
        case pow(Double, Double, Double)      // exponent over the parameter's full range
        case inverse                          // compressor ratio: even steps in 1/ratio
        case fader                            // compressor threshold: like Live's volume fader

        func norm(_ v: Double) -> Double {
            switch self {
            case .lin: return v
            case .log: return Foundation.log(max(v, 1e-9))
            case .pow(let e, let a, let b): return Foundation.pow(max(0, (v - a) / (b - a)), 1 / e)
            case .inverse: return -1 / max(v, 1)
            case .fader:
                let d = 20 * log10(max(v, 1e-9))
                if d >= -18 { return (d + 34) / 40 }
                let t: [(Double, Double)] = [(-70, 0), (-66, 0.0115), (-50, 0.0915), (-40, 0.157), (-36, 0.187), (-35, 0.195), (-30, 0.2384), (-28.01, 0.2575), (-27.25, 0.266), (-25, 0.2905), (-24.26, 0.2992), (-20, 0.355), (-18, 0.4)]
                for k in 1..<t.count where d <= t[k].0 {
                    return max(0, t[k - 1].1 + (d - t[k - 1].0) / (t[k].0 - t[k - 1].0) * (t[k].1 - t[k - 1].1))
                }
                return 0.4
            }
        }
    }

    /// How the value a chain asks for ("-12 dB", "25 %", "1.8 s") is stored in the preset.
    enum Scale {
        case same, percent, gain, ms
        case negativeRatio                    // multiband: 2:1 is stored as -0.5
        case steps([Double])                  // a switch: the position of the nearest value

        func store(_ v: Double, _ unit: String) -> Double {
            switch self {
            case .same: return v
            case .percent: return v / 100
            case .gain: return Foundation.pow(10, v / 20)
            case .ms: return unit == "s" ? v * 1000 : v
            case .negativeRatio: return -(1 - 1 / max(v, 1))
            case .steps(let l): return Double(l.indices.min { abs(l[$0] - v) < abs(l[$1] - v) } ?? 0)
            }
        }
    }

    struct Knob {
        var label: String
        var path: String                      // element below the device, "/" between levels
        var scale: Scale = .same
        var curve: Curve? = nil               // nil: can be set, but does not go on a macro
        var lo = 0.0, hi = 1.0                // the macro's range, as stored
        var switchOn: String? = nil           // only offered when the chain sets it; this switch goes on with it
        var ask = false                       // only offered when the chain names it
    }

    struct Spec {
        var short: String                     // in front of the macro names
        var base: String                      // preset used as the starting point when Live ships no default preset
        var knobs: [Knob]                     // main one first
        var neutral: [(String, Double)] = []  // brings the base preset to a neutral state
    }

    private static func k(_ l: String, _ p: String, _ s: Scale, _ c: Curve?, _ lo: Double = 0, _ hi: Double = 1, on: String? = nil) -> Knob {
        Knob(label: l, path: p, scale: s, curve: c, lo: lo, hi: hi, switchOn: on)
    }
    private static func dB(_ v: Double) -> Double { Foundation.pow(10, v / 20) }
    private static func band(_ i: Int, _ p: String) -> String { "Bands.\(i)/ParameterA/\(p)" }
    private static func sideBand(_ i: Int, _ p: String) -> String { "Bands.\(i)/ParameterB/\(p)" }

    /// EQ Eight in mid/side mode: its A curve is the middle, its B curve the sides.
    static let midSide = Spec(short: "EQ", base: "Master", knobs: [
        k("Side Low Cut", sideBand(0, "Freq"), .same, .log, 20, 300), k("Side Presence", sideBand(3, "Gain"), .same, .lin, -3, 3), k("Side Air", sideBand(4, "Gain"), .same, .lin, -3, 3),
        k("Mid Low", band(1, "Gain"), .same, .lin, -3, 3), k("Mid Mud", band(2, "Gain"), .same, .lin, -3, 3), k("Mid Presence", band(3, "Gain"), .same, .lin, -3, 3), k("Mid Air", band(4, "Gain"), .same, .lin, -3, 3)],
        neutral: [("Mode", 2), ("GlobalGain", 0), ("Scale", 1)] + [band, sideBand].enumerated().flatMap { side, b -> [(String, Double)] in
            // low cut (on the sides), low shelf, two bells, high shelf; the rest off
            [(b(0, "IsOn"), side == 1 ? 1 : 0), (b(0, "Mode"), 1), (b(0, "Freq"), 20), (b(1, "IsOn"), 1), (b(1, "Mode"), 2), (b(1, "Freq"), 80), (b(1, "Gain"), 0),
             (b(2, "IsOn"), 1), (b(2, "Mode"), 3), (b(2, "Freq"), 300), (b(2, "Gain"), 0), (b(2, "Q"), 1), (b(3, "IsOn"), 1), (b(3, "Mode"), 3), (b(3, "Freq"), 3000), (b(3, "Gain"), 0), (b(3, "Q"), 0.7),
             (b(4, "IsOn"), 1), (b(4, "Mode"), 5), (b(4, "Freq"), 10000), (b(4, "Gain"), 0), (b(5, "IsOn"), 0), (b(6, "IsOn"), 0), (b(7, "IsOn"), 0)]
        })

    static let specs: [String: Spec] = [
        "Compressor": Spec(short: "Comp", base: "Basic Peak Compressor", knobs: [
            k("Thresh", "Threshold", .gain, .fader, 0.0003162277571, 1.99526238), k("Ratio", "Ratio", .same, .inverse, 1, 3.4028232636e38),
            k("Mix", "DryWet", .percent, .lin), k("Attack", "Attack", .ms, .log, 0.01, 1000), k("Output", "Gain", .same, .lin, -12, 24),
            k("Release", "Release", .ms, nil), k("Knee", "Knee", .same, nil)],
            neutral: [("Threshold", 0.1258925), ("Ratio", 3), ("Attack", 10), ("Release", 100), ("Gain", 0), ("DryWet", 1), ("Model", 0), ("Knee", 6), ("LookAhead", 0),
                      ("GainCompensation", 0), ("AutoReleaseControlOnOff", 0), ("SideChainEq_On", 0)]),
        "Glue Compressor": Spec(short: "Glue", base: "Mastering - Gentle Limiter", knobs: [
            k("Thresh", "Threshold", .same, .lin, -40, 0), k("Output", "Makeup", .same, .lin, 0, 20), k("Mix", "DryWet", .percent, .lin),
            k("Ratio", "Ratio", .steps([2, 4, 10]), nil), k("Attack", "Attack", .steps([0.01, 0.1, 0.3, 1, 3, 10, 30]), nil),
            k("Release", "Release", .steps([100, 200, 400, 600, 800, 1200]), nil)],
            neutral: [("Threshold", -10), ("Range", 70), ("Makeup", 0), ("Attack", 5), ("Ratio", 0), ("Release", 6), ("DryWet", 1), ("PeakClipIn", 0), ("SideChainEq/On", 0)]),
        "Multiband Dynamics": Spec(short: "MB", base: "A Standard Multiband Comp", knobs: [
            k("Depth", "GlobalAmount", .percent, .lin), k("LowThresh", "AboveThresholdLow", .same, .lin, -60, 0, on: "ActiveLow"),
            k("Output", "OutputGain", .same, .lin, -12, 12), k("Low", "GainLow", .same, .lin, -12, 12), k("High", "GainHigh", .same, .lin, -12, 12),
            k("Time", "GlobalTime", .percent, nil), k("LowRatio", "AboveRatioLow", .negativeRatio, nil), k("LowSplit", "SplitLowMid", .same, nil),
            k("MidThresh", "AboveThresholdMid", .same, .lin, -60, 0, on: "ActiveMid"), k("HighThresh", "AboveThresholdHigh", .same, .lin, -60, 0, on: "ActiveHigh"),
            k("MidRatio", "AboveRatioMid", .negativeRatio, nil), k("HighRatio", "AboveRatioHigh", .negativeRatio, nil), k("HighSplit", "SplitMidHigh", .same, nil)]),
        "Limiter": Spec(short: "Limit", base: "Fast", knobs: [
            k("Gain", "Gain", .same, .lin, 0, 24), k("Ceiling", "Ceiling", .same, .lin, -12, 0), k("Release", "Release", .ms, nil)],
            neutral: [("Gain", 0), ("Ceiling", -1), ("AutoRelease", 1)]),
        "EQ Eight": Spec(short: "EQ", base: "Master", knobs: [
            k("Low", band(1, "Gain"), .same, .lin, -12, 12), k("High", band(4, "Gain"), .same, .lin, -12, 12), k("HPF", band(0, "Freq"), .same, .log, 10, 1000),
            k("Presence", band(3, "Gain"), .same, .lin, -12, 12), k("Mud", band(2, "Gain"), .same, .lin, -12, 12),
            k("Tone", band(7, "Freq"), .same, .log, 500, 22000, on: band(7, "IsOn")), k("Output", "GlobalGain", .same, .lin, -12, 12),
            k("LowFreq", band(1, "Freq"), .same, nil), k("HighFreq", band(4, "Freq"), .same, nil), k("PresFreq", band(3, "Freq"), .same, nil), k("MudFreq", band(2, "Freq"), .same, nil),
            k("MudQ", band(2, "Q"), .same, nil), k("PresQ", band(3, "Q"), .same, nil)],
            // low cut, low shelf, two bells, high shelf and (off) high cut – all flat
            neutral: [(band(0, "IsOn"), 1), (band(0, "Mode"), 1), (band(0, "Freq"), 10), (band(1, "IsOn"), 1), (band(1, "Mode"), 2), (band(1, "Freq"), 100), (band(1, "Gain"), 0),
                      (band(2, "IsOn"), 1), (band(2, "Mode"), 3), (band(2, "Freq"), 300), (band(2, "Gain"), 0), (band(2, "Q"), 1), (band(3, "IsOn"), 1), (band(3, "Mode"), 3), (band(3, "Freq"), 3000),
                      (band(3, "Gain"), 0), (band(4, "IsOn"), 1), (band(4, "Mode"), 5), (band(4, "Freq"), 10000), (band(4, "Gain"), 0), (band(5, "IsOn"), 0), (band(6, "IsOn"), 0),
                      (band(7, "IsOn"), 0), (band(7, "Mode"), 6), (band(7, "Freq"), 22000), ("GlobalGain", 0), ("Scale", 1)]),
        "Channel EQ": Spec(short: "EQ", base: "Vocal Curve", knobs: [
            k("Low", "LowShelfGain", .gain, .log, 0.1800000072, 5.600001), k("Presence", "MidGain", .gain, .log, 0.25, 4), k("High", "HighShelfGain", .gain, .log, 0.1800000072, 5.600001),
            k("PresFreq", "MidFrequency", .same, .log, 120, 7500), k("Output", "Gain", .gain, .log, 0.25, 4)],
            neutral: [("HighpassOn", 1), ("LowShelfGain", 1), ("MidGain", 1), ("MidFrequency", 1500), ("HighShelfGain", 1), ("Gain", 1)]),
        "Utility": Spec(short: "Util", base: "Narrow Stereo", knobs: [
            k("Gain", "Gain", .gain, .log, 0.1258925, 7.943282), k("Width", "StereoWidth", .percent, .pow(2, 0, 4), 0, 2), k("BassMono", "BassMonoFrequency", .same, .log, 50, 500, on: "BassMono"),
            Knob(label: "Mono Check", path: "Mono", curve: .lin, ask: true)],
            neutral: [("PhaseInvertL", 0), ("PhaseInvertR", 0), ("ChannelMode", 1), ("StereoWidth", 1), ("MidSideBalance", 1), ("Mono", 0), ("BassMono", 0), ("Balance", 0), ("Gain", 1), ("Mute", 0), ("DcFilter", 0)]),
        "Saturator": Spec(short: "Sat", base: "A Bit Warmer", knobs: [
            k("Drive", "PreDrive", .same, .lin, 0, 24), k("Mix", "DryWet", .percent, .lin), k("Output", "PostDrive", .same, .lin, -24, 0)]),
        "Drum Buss": Spec(short: "Drum", base: "Transient Shaping Enhance", knobs: [
            k("Drive", "DriveAmount", .percent, .lin), k("Transients", "TransientShaping", .percent, .lin, -1, 1), k("Boom", "BoomAmount", .percent, .lin), k("Crunch", "CrunchAmount", .percent, .lin),
            k("Mix", "DryWet", .percent, .lin), k("Tone", "DampingFrequency", .same, .log, 500, 20000), k("Output", "OutputGain", .gain, .log, 0.1258925, 1.412537), k("BoomFreq", "BoomFrequency", .same, .log, 30, 90)],
            neutral: [("EnableCompression", 0), ("DriveAmount", 0), ("DriveType", 0), ("CrunchAmount", 0), ("DampingFrequency", 20000), ("TransientShaping", 0), ("BoomFrequency", 50), ("BoomAmount", 0),
                      ("BoomDecay", 1), ("BoomAudition", 0), ("InputTrim", 1), ("OutputGain", 1), ("DryWet", 1)]),
        "Dynamic Tube": Spec(short: "Tube", base: "Warm Tube", knobs: [
            k("Drive", "PreDrive", .same, .lin, -15, 15), k("Mix", "DryWet", .percent, .lin), k("Tone", "Tone", .percent, .lin, -1, 1), k("Output", "PostDrive", .same, .lin, -15, 15)]),
        "Overdrive": Spec(short: "Drive", base: "Overdrive", knobs: [
            k("Drive", "Drive", .same, .lin, 0, 100), k("Mix", "DryWet", .same, .lin, 0, 100), k("Tone", "Tone", .same, .lin, 0, 100), k("Freq", "MidFreq", .same, .log, 50, 20000)],
            neutral: [("MidFreq", 1250), ("BandWidth", 6.5), ("Drive", 30), ("DryWet", 50), ("Tone", 50), ("PreserveDynamics", 0.5)]),
        "Pedal": Spec(short: "Pedal", base: "Little Drive", knobs: [
            k("Drive", "Gain", .percent, .lin), k("Mix", "DryWet", .percent, .lin), k("Low", "Bass", .percent, .lin, -1, 1), k("High", "Treble", .percent, .lin, -1, 1), k("Output", "Output", .same, .lin, -20, 20)],
            neutral: [("Type", 0), ("Gain", 0.3), ("Output", 0), ("Bass", 0), ("Mid", 0), ("Treble", 0), ("Sub", 0), ("DryWet", 0.5)]),
        "Roar": Spec(short: "Roar", base: "Mix Glue", knobs: [
            k("Drive", "Stage1_Shaper_Amount", .percent, .lin), k("Mix", "Output_DryWet", .percent, .lin), k("Tone", "Input_ToneAmount", .percent, .lin, -1, 1), k("Output", "Output_OutputGain", .gain, .log, 0.1258925, 3.981072)]),
        "Amp": Spec(short: "Amp", base: "Clean", knobs: [
            k("Gain", "Gain", .same, .lin, 0, 10), k("Low", "Bass", .same, .lin, 0, 10), k("High", "Treble", .same, .lin, 0, 10), k("Presence", "Presence", .same, .lin, 0, 10),
            k("Volume", "Volume", .same, .lin, 0, 10), k("Mix", "DryWet", .percent, .lin)]),
        "Cabinet": Spec(short: "Cab", base: "2x12 Cab", knobs: [k("Mix", "DryWet", .percent, .lin), k("Mic", "MicrophonePosition", .same, .lin, 0, 2)]),
        "Redux": Spec(short: "Redux", base: "Dirt & Grit", knobs: [
            k("Rate", "SampleRate", .same, .pow(3.33, 20, 40000), 500, 40000), k("Mix", "DryWet", .percent, .lin), k("Bits", "BitDepth", .same, .lin, 1, 16)],
            neutral: [("SampleRate", 20000), ("Jitter", 0), ("BitDepth", 12), ("QuantizerShape", 0), ("EnablePreFilter", 0), ("EnablePostFilter", 1), ("PostFilterValue", 0), ("DryWet", 0.3)]),
        "Vinyl Distortion": Spec(short: "Vinyl", base: "Dubplate", knobs: [k("Drive", "Drive", .percent, .lin), k("Noise", "CracleVolume", .percent, .lin), k("Density", "CracleDensity", .same, .lin, 0, 50)]),
        "Reverb": Spec(short: "Verb", base: "Default", knobs: [
            k("Mix", "MixDirect", .percent, .lin), k("Decay", "DecayTime", .ms, .log, 200, 20000), k("PreDly", "PreDelay", .ms, .log, 0.5, 250), k("Size", "RoomSize", .same, .log, 1, 500)],
            neutral: [("MixDirect", 0.2)]),
        "Hybrid Reverb": Spec(short: "Hybrid", base: "Default", knobs: [
            k("Mix", "DryWet", .percent, .lin), k("Size", "Algorithm_Size", .percent, .lin), k("Blend", "ConvoAlgoBlend", .percent, .lin), k("Width", "StereoWidth", .percent, .lin, 0, 2),
            k("Decay", "Algorithm_Decay", .same, nil), k("PreDly", "PreDelay_Time", .percent, nil)],
            neutral: [("DryWet", 0.2)]),
        "Delay": Spec(short: "Delay", base: "Default", knobs: [
            k("Mix", "DryWet", .percent, .lin), k("Feedback", "Feedback", .percent, .lin, 0, 0.9499999881), k("Tone", "Filter_Frequency", .same, .log, 50, 18000)],
            neutral: [("DryWet", 0.2), ("Feedback", 0.3)]),
        "Echo": Spec(short: "Echo", base: "Simple Long Digi Delay", knobs: [
            k("Mix", "DryWet", .percent, .lin), k("Feedback", "Feedback", .percent, .lin, 0, 1), k("Space", "Reverb_Level", .percent, .lin), k("Tone", "Filter_LowPassFrequency", .same, .log, 500, 20000),
            k("HPF", "Filter_HighPassFrequency", .same, .log, 20, 2000), k("Mod", "Modulation_AmountDelay", .percent, .lin),
            k("Wow", "Wobble_Amount", .percent, .lin, on: "Wobble_On"), k("Noise", "Noise_Amount", .percent, .lin, on: "Noise_On")],
            neutral: [("Delay_SyncL", 1), ("Delay_SyncR", 1), ("Delay_SyncedDivisionL", -3), ("Delay_SyncedDivisionR", -3), ("Delay_SyncModeL", 0), ("Delay_SyncModeR", 0), ("Delay_OffsetL", 0), ("Delay_OffsetR", 0),
                      ("Delay_TimeLink", 1), ("Feedback", 0.35), ("FeedbackInvert", 0), ("ChannelMode", 0), ("InputGain", 0), ("OutputGain", 1), ("Clipper_Dry", 0), ("Gate_On", 0), ("Ducking_On", 0), ("Filter_On", 1),
                      ("Filter_HighPassFrequency", 200), ("Filter_LowPassFrequency", 6000), ("Filter_HighPassResonance", 0), ("Filter_LowPassResonance", 0), ("Modulation_AmountDelay", 0), ("Modulation_AmountFilter", 0),
                      ("Reverb_Level", 0), ("Noise_On", 0), ("Wobble_On", 0), ("StereoWidth", 1), ("DryWet", 0.2)]),
        "Chorus-Ensemble": Spec(short: "Chorus", base: "Default", knobs: [
            k("Mix", "DryWet", .percent, .lin), k("Depth", "Amount", .percent, .lin), k("Rate", "Rate", .same, .pow(3.33, 0.1, 15), 0.1, 15), k("Feedback", "Feedback", .percent, .lin, 0, 0.9900000095), k("Width", "Width", .percent, .lin, 0, 2)],
            neutral: [("DryWet", 0.4)]),
        "Phaser-Flanger": Spec(short: "Phaser", base: "Default", knobs: [
            k("Mix", "DryWet", .percent, .lin), k("Rate", "Modulation_Frequency", .same, .log, 0.05, 10), k("Depth", "Modulation_Amount", .percent, .lin), k("Feedback", "Feedback", .percent, .lin, 0, 0.9900000095),
            k("Freq", "CenterFrequency", .same, .log, 70, 18500)], neutral: [("DryWet", 0.4)]),
        "Auto Filter": Spec(short: "Filter", base: "Default", knobs: [
            k("Cutoff", "Filter_Frequency", .same, .log, 20, 20000), k("Reso", "Filter_Resonance", .percent, .lin), k("LFO", "Lfo_Amount", .percent, .lin), k("Drive", "Filter_Drive", .percent, .lin), k("Mix", "DryWet", .percent, .lin)]),
        "Auto Pan-Tremolo": Spec(short: "Pan", base: "Trem Soft Eights", knobs: [k("Depth", "Modulation_Amount", .percent, .lin), k("Shape", "TremoloWaveformShape", .percent, .lin, -1, 1)]),
        "Auto Shift": Spec(short: "Tune", base: "Tune Gentle", knobs: [k("Amount", "Quantizer_Amount", .percent, .lin), k("Mix", "Global_DryWet", .percent, .lin), k("Formant", "PitchShift_FormantShift", .percent, .lin, -1, 1)]),
    ]

    // MARK: the presets on this Mac

    private static let lock = NSLock()
    private static var cache: [String: (xml: String, header: String)] = [:]

    /// The Core Library of the running Live, else of the newest installed Live (a beta only when there is nothing else).
    /// Live 13 keeps its devices elsewhere and in a new format; it opens racks in the format of Live 12, so then an installed Live 12 is asked.
    static func coreLibrary() -> URL? {
        let rel = "Contents/App-Resources/Core Library"
        func has(_ app: URL) -> Bool { FileManager.default.fileExists(atPath: app.appendingPathComponent(rel + "/Devices/Audio Effects").path) }
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier?.hasPrefix("com.ableton.live") == true })?.bundleURL, has(running) {
            return running.appendingPathComponent(rel)
        }
        let apps = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: "/Applications"), includingPropertiesForKeys: nil)) ?? []
        let lives = apps.filter { $0.lastPathComponent.hasPrefix("Ableton Live") && $0.pathExtension == "app" && has($0) }
        func beta(_ u: URL) -> Bool { u.lastPathComponent.localizedCaseInsensitiveContains("beta") }
        return lives.sorted { beta($0) != beta($1) ? !beta($0) : $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }
            .first?.appendingPathComponent(rel)
    }

    /// The device's XML from a preset: the one asked for, else Live's default preset, else the table's base, else any.
    private static func template(_ device: String, base: String?) -> (xml: String, header: String, asked: Bool)? {
        guard let lib = coreLibrary(), let spec = specs[device] else { return nil }
        let folder = lib.appendingPathComponent("Devices/Audio Effects/\(device)")
        let all = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "adv" }.sorted { $0.path < $1.path }
        func named(_ n: String) -> URL? { all.first { $0.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespaces) == n } }
        let asked = base.flatMap(named)
        let standard = lib.appendingPathComponent("Defaults/Audio Effects/\(device).adv")
        guard let file = asked ?? (FileManager.default.fileExists(atPath: standard.path) ? standard : nil) ?? named(spec.base) ?? all.first else { return nil }
        lock.lock(); let hit = cache[file.path]; lock.unlock()
        if let hit { return (hit.xml, hit.header, asked != nil) }
        guard let d = try? Data(contentsOf: file), let s = RackInfo.gunzipString(d),
              let a = s.range(of: "<Ableton "), let b = s.range(of: ">", range: a.upperBound..<s.endIndex), let c = s.range(of: "</Ableton>", options: .backwards) else { return nil }
        let found = (xml: String(s[b.upperBound..<c.lowerBound]), header: String(s[a.lowerBound..<b.upperBound]))
        lock.lock(); cache[file.path] = found; lock.unlock()
        return (found.xml, found.header, asked != nil)
    }

    // MARK: one device in a rack

    final class Unit {
        let name: String, short: String, header: String
        private(set) var knobs: [Knob] = []          // those that can go on a macro here
        private(set) var asked = Set<String>()       // labels the chain sets
        private let doc: XMLDocument

        init?(name: String, set: [String: (Double, String)], raw: [String: Double], base: String?, title: String, wet: Bool, macros: [String] = [], range: [String: (Double, Double, String)] = [:]) {
            let named = macros + set.keys
            let spec = name == "EQ Eight" && named.contains(where: RackBuilder.isMidSide) ? StockDevices.midSide : StockDevices.specs[name]
            guard let spec, let t = StockDevices.template(name, base: base),
                  let doc = try? XMLDocument(xmlString: t.xml, options: []), let root = doc.rootElement() else { return nil }
            self.name = name; self.short = spec.short; self.header = t.header; self.doc = doc
            root.setAttributesWith(["Id": "0"])
            // a preset of Live's is used as it is; otherwise the device starts neutral
            if !t.asked { for (p, v) in spec.neutral { put(p, v) } }
            var want = set
            if wet, spec.knobs.contains(where: { $0.label == "Mix" }) { want["Mix"] = (100, "%") }
            // a limiter threshold of -3 dB is 3 dB of gain into Live's Limiter
            if name == "Limiter", want["Gain"] == nil, let th = want["Thresh"] { want["Gain"] = (-th.0, "dB") }
            for var knob in spec.knobs {
                if knob.ask, !named.contains(knob.label) { continue }
                if let r = range[knob.label] { knob.lo = knob.scale.store(r.0, r.2); knob.hi = knob.scale.store(r.1, r.2) }
                if let w = want[knob.label] {
                    asked.insert(knob.label)
                    put(knob.path, knob.scale.store(w.0, w.1))
                    if let s = knob.switchOn { put(s, 1) }
                } else if knob.switchOn != nil { continue }
                if knob.curve != nil, let e = element(knob.path), !(e.elements(forName: "MidiControllerRange") + e.elements(forName: "MidiCCOnOffThresholds")).isEmpty { knobs.append(knob) }
            }
            for (p, v) in raw { put(p, v) }
            root.elements(forName: "UserName").first?.setAttributesWith(["Value": title])
            root.elements(forName: "LastPresetRef").first?.setChildren([XMLElement(name: "Value")])
            root.elements(forName: "IsFolded").first?.setAttributesWith(["Value": "false"])
        }

        private func element(_ path: String) -> XMLElement? {
            var e = doc.rootElement()
            for p in path.split(separator: "/") { e = e?.elements(forName: String(p)).first }
            return e
        }
        private func manual(_ path: String) -> XMLNode? { element(path)?.elements(forName: "Manual").first?.attribute(forName: "Value") }

        static func text(_ d: Double) -> String { d == d.rounded() && abs(d) < 1e9 ? String(Int(d)) : String(format: "%.10g", d) }

        @discardableResult private func put(_ path: String, _ v: Double) -> Bool {
            // a few settings (EQ Eight's mode) are plain values without automation
            guard let a = manual(path) ?? element(path)?.attribute(forName: "Value") else { return false }
            let bool = a.stringValue == "true" || a.stringValue == "false"
            a.stringValue = bool ? (v != 0 ? "true" : "false") : Unit.text(v)
            return true
        }

        func value(_ path: String) -> String? { manual(path)?.stringValue }

        /// Where the knob's macro stands for the value that is set, 0...1.
        func position(_ i: Int) -> Double {
            let k = knobs[i]
            guard let c = k.curve, let v = Double(manual(k.path)?.stringValue ?? "") else { return 0 }
            let a = c.norm(k.lo), b = c.norm(k.hi)
            return b == a ? 0 : max(0, min(1, (c.norm(v) - a) / (b - a)))
        }

        /// The mapping of a parameter to a macro.
        static func key(_ macro: Int) -> XMLElement {
            let key = XMLElement(name: "KeyMidi")
            for (n, v) in [("PersistentKeyString", ""), ("IsNote", "false"), ("Channel", "16"), ("NoteOrController", String(macro)),
                           ("LowerRangeNote", "-1"), ("UpperRangeNote", "-1"), ("ControllerMapMode", "0")] {
                let c = XMLElement(name: n); c.setAttributesWith(["Value": v]); key.addChild(c)
            }
            return key
        }

        /// The device for the rack, its knobs on the given macros (knob index → macro 0...15).
        func xml(index: Int, macros: [Int: Int]) -> String {
            guard let copy = doc.copy() as? XMLDocument, let root = copy.rootElement() else { return "" }
            for (i, macro) in macros where knobs.indices.contains(i) {
                let k = knobs[i]
                var e: XMLElement? = root
                for p in k.path.split(separator: "/") { e = e?.elements(forName: String(p)).first }
                guard let e, let man = e.elements(forName: "Manual").first else { continue }
                let range = e.elements(forName: "MidiControllerRange").first        // a switch has none: it turns on in the upper half
                e.elements(forName: "KeyMidi").forEach { $0.detach() }
                e.insertChild(Unit.key(macro), at: man.index)
                range?.elements(forName: "Min").first?.setAttributesWith(["Value": Unit.text(k.lo)])
                range?.elements(forName: "Max").first?.setAttributesWith(["Value": k.hi > 1e30 ? "340282326356119256160033759537265639424" : Unit.text(k.hi)])
            }
            return "<AbletonDevicePreset Id=\"\(index)\"><OverwriteProtectionNumber Value=\"3076\" /><Device>\(root.xmlString(options: .nodeCompactEmptyElement))</Device><PresetRef /></AbletonDevicePreset>"
        }
    }
}
