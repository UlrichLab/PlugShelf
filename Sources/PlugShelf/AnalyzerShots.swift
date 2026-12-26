import Foundation

/// A snapshot: the average and the highest level of every filter, for every side of the signal, with the numbers of that moment.
struct AnalyzerShot {
    let id: String, number: Int, name: String, date: Date, color: Int                    // the number is below zero: tracks count from one
    let energy: [Curves.Part: [Float]], hold: [Curves.Part: [Float]]                     // powers, as the curves have them
    let loud: Double?, range: Double?, peak: Double?

    private static func write(_ d: Date, _ f: String) -> String { let w = DateFormatter(); w.locale = Locale(identifier: "en_GB"); w.dateFormat = f; return w.string(from: d) }
    /// What it was taken of, and when.
    var title: String { name + " " + AnalyzerShot.write(date, Calendar.current.isDateInToday(date) ? "HH:mm:ss" : "d MMM HH:mm") }
    var note: String {
        [name, AnalyzerShot.write(date, "d MMMM yyyy, HH:mm:ss"), loud.map { AnalyzerView.number($0) + " LUFS integrated" }, range.map { "range " + AnalyzerView.number($0) + " LU" }, peak.map { "true peak " + AnalyzerView.number($0) + " dBTP" }].compactMap { $0 }.joined(separator: " · ")
    }
}

/// All snapshots, each in a file of its own, so that they are still there tomorrow.
final class AnalyzerShots {
    static let most = 40
    private struct File: Codable { var version = 1, name: String, date: Date, color: Int, loud: Double?, range: Double?, peak: Double?, energy: [String: Data], hold: [String: Data] }
    let folder: URL
    /// The oldest first.
    private(set) var all: [AnalyzerShot] = []
    private var next = -1

    init(_ folder: URL) {
        self.folder = folder
        let l = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
        let read = l.compactMap { u -> (String, File)? in (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(File.self, from: $0) }.map { (u.deletingPathExtension().lastPathComponent, $0) } }
        all = read.sorted { $0.1.date < $1.1.date }.compactMap { make($0.0, $0.1) }
    }
    private func make(_ id: String, _ f: File) -> AnalyzerShot? {
        func curves(_ d: [String: Data]) -> [Curves.Part: [Float]]? {
            var out: [Curves.Part: [Float]] = [:]
            for p in Curves.Part.allCases { guard let v = d["\(p)"].flatMap(AnalyzerShots.unpack) else { return nil }; out[p] = v }
            return out
        }
        guard let e = curves(f.energy), let h = curves(f.hold) else { return nil }
        defer { next -= 1 }
        return AnalyzerShot(id: id, number: next, name: f.name, date: f.date, color: f.color, energy: e, hold: h, loud: f.loud, range: f.range, peak: f.peak)
    }
    /// What has been measured so far, kept; nil when nothing has, or when the disk does not take it.
    func add(_ name: String, _ color: Int, _ c: Curves, _ l: Analyzer.Levels) -> AnalyzerShot? {
        guard c.seconds > 0 else { return nil }
        func all(_ f: (Curves.Part) -> [Float]) -> [String: Data] { Dictionary(uniqueKeysWithValues: Curves.Part.allCases.map { ("\($0)", AnalyzerShots.pack(f($0))) }) }
        let f = File(name: name, date: Date(), color: color, loud: l.integrated, range: l.range, peak: l.truePeak > 0.0003 ? 20 * log10(Double(l.truePeak)) : nil, energy: all(c.energy), hold: all(c.hold)), id = UUID().uuidString
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(f).write(to: folder.appendingPathComponent(id + ".json"), options: .atomic)
        } catch { return nil }
        guard let s = make(id, f) else { return nil }
        self.all.append(s)
        return s
    }
    func remove(_ number: Int) {
        guard let s = all.first(where: { $0.number == number }) else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(s.id + ".json"))
        all.removeAll { $0.number == number }
    }

    /// Hundredths of a dB: 4 KB for a curve.
    static func pack(_ x: [Float]) -> Data {
        x.map { Int16((1000 * log10(max(1e-15, min(1e9, $0)))).rounded()).littleEndian }.withUnsafeBytes { Data($0) }
    }
    static func unpack(_ d: Data) -> [Float]? {
        guard d.count == 2 * FilterBank.count else { return nil }
        let b = [UInt8](d)
        return (0..<FilterBank.count).map { let v = Int16(bitPattern: UInt16(b[2 * $0]) | UInt16(b[2 * $0 + 1]) << 8); return v <= -15000 ? 0 : pow(10, Float(v) / 1000) }
    }
}
