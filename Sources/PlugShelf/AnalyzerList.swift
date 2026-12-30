import AppKit

/// The list under the picture: the master and the tracks chosen, each with its colour, and what can be done with it.
final class AnalyzerList: NSView {
    typealias Chip = AnalyzerWindow.Chip
    struct Row: Equatable { var number: Int, name: String, tint: NSColor, on: Bool, solo: Bool, offset: Double, smooth = 0.0, sides = AnalyzerLook.Sides.both, diff = false
        /// A snapshot: when it was taken with all its numbers, and the two that stand in the line.
        var note = "", peak: Double?, loud: Double?
        /// Live plays nothing of the track, so there is no curve.
        var silent: String?
        var isMaster: Bool { number == 0 }; var isStill: Bool { number < 0 } }
    enum Act { case show, solo, offset(Double), smooth(Double), sides(Chip), diff, snap, remove(Chip) }
    static let line: CGFloat = 22, foot: CGFloat = 28
    /// So many lines at once; the others are scrolled to.
    var most = 5
    var act: ((Int, Act) -> Void)?

    /// A field to drag in, like the ones in Live: how smooth a curve is. All of it is one octave.
    final class Slide: NSView {
        var value = 0.0 { didSet { if value != oldValue { needsDisplay = true } } }
        private let act: (Double) -> Void
        init(_ what: String, _ act: @escaping (Double) -> Void) {
            self.act = act; super.init(frame: .zero)
            toolTip = "Smooths the curves of \(what): drag to the right, double-click for off. 100 % is one octave."
            setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel("Smoothing of \(what)")
        }
        required init?(coder: NSCoder) { fatalError() }
        var text: String { value > 0 ? "Smooth \(Int((value * 100).rounded())) %" : "Smooth off" }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        private func set(_ v: Double) { let n = (min(1, max(0, v)) * 100).rounded() / 100; guard n != value else { return }; value = n; act(n) }
        private func drag(_ e: NSEvent) { set(Double(convert(e.locationInWindow, from: nil).x - 3) / Double(max(1, bounds.width - 6))) }
        override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { set(0) } else { drag(e) } }
        override func mouseDragged(with e: NSEvent) { drag(e) }
        override func accessibilityValue() -> Any? { Int((value * 100).rounded()) }
        override func accessibilityPerformIncrement() -> Bool { set(value + 0.05); return true }
        override func accessibilityPerformDecrement() -> Bool { set(value - 0.05); return true }
        override func draw(_ r: NSRect) {
            NSColor(white: 0.17, alpha: 1).setFill(); bounds.fill()
            NSColor(red: 1, green: 0.682, blue: 0.329, alpha: 0.42).setFill(); CGRect(x: 0, y: 0, width: bounds.width * value, height: bounds.height).fill()
            let a = NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: NSColor(white: value > 0 ? 0.92 : 0.62, alpha: 1)]), z = a.size()
            a.draw(at: NSPoint(x: (bounds.width - z.width) / 2, y: (bounds.height - z.height) / 2))
        }
    }
    /// One line; what does not fit goes, from the least important on.
    final class Line: NSView {
        private let show: Chip, solo: Chip, less: Chip, more: Chip, out: Chip, sides: Chip, diff: Chip, snap: Chip, smooth: Slide, name = NSTextField(labelWithString: ""), move = NSTextField(labelWithString: ""), peak = NSTextField(labelWithString: ""), loud = NSTextField(labelWithString: "")
        private(set) var row: Row
        override var isFlipped: Bool { true }
        init(_ r: Row, _ act: @escaping (Act) -> Void) {
            row = r
            let what = r.isMaster ? "the master" : r.name
            show = Chip("", "Shows or hides \(what)") { _ in act(.show) }
            solo = Chip("S", "Shows only \(what) in the picture; what you hear stays the same") { _ in act(.solo) }
            less = Chip("−", "Moves the curve of \(what) down by 1 dB, only in the picture") { _ in act(.offset(-1)) }
            more = Chip("+", "Moves the curve of \(what) up by 1 dB, only in the picture") { _ in act(.offset(1)) }
            out = Chip("×", r.isStill ? "Deletes the snapshot \(what)" : "Takes PlugShelf Track off \(what) again") { c in act(.remove(c)) }
            diff = Chip("Diff", "Choose two lines: the picture shows how much louder one is than the other. One alone is compared with the curve under Compare…, or its middle with its sides, its left with its right.") { _ in act(.diff) }
            snap = Chip("", "Keeps Energy and Hold of \(what) as a snapshot, a line of its own") { _ in act(.snap) }; snap.symbol = "camera.fill"
            sides = Chip("Stereo", "What the curve of \(what) shows: stereo, mid, side, left, right, or two of them at once") { c in act(.sides(c)) }
            smooth = Slide(what) { v in act(.smooth(v)) }
            super.init(frame: .zero)
            show.setAccessibilityLabel("Show \(what)"); solo.setAccessibilityLabel("Only \(what)"); out.setAccessibilityLabel("Remove \(what)"); sides.setAccessibilityLabel("Channel of \(what)"); diff.setAccessibilityLabel("Difference with \(what)"); snap.setAccessibilityLabel("Snapshot of \(what)")
            for l in [name, move, peak, loud] { l.font = .monospacedDigitSystemFont(ofSize: 11, weight: l === name ? .medium : .regular); l.textColor = NSColor(white: l === name ? 0.88 : 0.62, alpha: 1); l.lineBreakMode = .byTruncatingTail; l.alignment = l === name ? .left : l === move ? .center : .right }
            for v in [show, solo, less, more, out, sides, diff, snap, smooth, name, move, peak, loud] as [NSView] { addSubview(v) }
            put(r)
        }
        required init?(coder: NSCoder) { fatalError() }
        func put(_ r: Row) {
            row = r
            show.tint = r.tint; show.on = r.on; solo.on = r.solo; diff.on = r.diff; name.stringValue = r.silent.map { r.name + " · " + $0 } ?? r.name; name.textColor = NSColor(white: r.silent == nil ? 0.88 : 0.5, alpha: 1); name.toolTip = r.silent != nil ? name.stringValue : r.note.isEmpty ? r.name : r.note; name.lineBreakMode = r.isStill ? .byTruncatingMiddle : .byTruncatingTail; peak.toolTip = r.isStill ? "Highest true peak when the snapshot was taken" : "Peak of this moment"; loud.toolTip = r.isStill ? "Integrated loudness when the snapshot was taken" : "Short term loudness"; name.alphaValue = r.on ? 1 : 0.5; smooth.value = r.smooth; sides.title = r.sides.name
            move.stringValue = r.offset == 0 ? "0 dB" : AnalyzerView.number(r.offset, 0) + " dB"
        }
        func levels(_ l: Analyzer.Levels?) {
            if row.isStill { peak.stringValue = row.peak.map { AnalyzerView.number($0) + " dB" } ?? "–"; loud.stringValue = row.loud.map { AnalyzerView.number($0) + " LUFS" } ?? "–"; return }
            let p = l.map { Double(max($0.peak[0], $0.peak[1])) } ?? 0, s = l?.short ?? -70
            peak.stringValue = p > 0.0003 ? AnalyzerView.number(20 * log10(p)) + " dB" : "–"; loud.stringValue = s > -69 ? AnalyzerView.number(s) + " LUFS" : "–"
        }
        override func layout() {
            super.layout()
            let w = bounds.width, h: CGFloat = 18, y: CGFloat = 2
            show.frame = CGRect(x: 6, y: y + 2, width: 14, height: 14); solo.frame = CGRect(x: 26, y: y, width: 20, height: h)
            var x = w - 6
            // the master cannot be moved or taken off, but its place stays free: what belongs together stands in one column
            func right(_ v: NSView, _ wide: CGFloat, _ gap: CGFloat, _ room: Bool = true, _ yes: Bool = true) { v.isHidden = !(room && yes); if room { let text = v is NSTextField; x -= wide; v.frame = CGRect(x: x, y: text ? y + 1 : y, width: wide, height: text ? 16 : h); x -= gap } }
            right(out, 20, 8, true, !row.isMaster); right(loud, 74, 8); right(peak, 62, 14, w >= 430)
            right(more, 20, 2, w >= 660, !row.isMaster); right(move, 44, 2, w >= 660, !row.isMaster); right(less, 20, 12, w >= 660, !row.isMaster)
            right(smooth, 96, 6, w >= 540); right(sides, 50, 6, w >= 430); right(diff, 36, 6, w >= 500); right(snap, 26, 12, w >= 430, !row.isStill)
            name.frame = CGRect(x: 54, y: y + 1, width: max(20, x - 54 + (row.isStill && !snap.frame.isEmpty && w >= 430 ? 32 : 0)), height: 16)
        }
        override func draw(_ r: NSRect) { NSColor(white: 1, alpha: 0.05).setFill(); CGRect(x: 0, y: 0, width: bounds.width, height: 1).fill() }
    }

    private let scroll = NSScrollView(), inside = Flat(), plus: Chip, says = NSTextField(labelWithString: "")
    private final class Flat: NSView { override var isFlipped: Bool { true } }
    private var lines: [Line] = [], until = Date.distantPast
    override var isFlipped: Bool { true }

    init(_ add: @escaping (Chip) -> Void) {
        plus = Chip("+ Track", "Lays a track of Live, such as kick or bass, into the picture", add)
        super.init(frame: .zero)
        wantsLayer = true; layer?.backgroundColor = NSColor(white: 0.066, alpha: 1).cgColor
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true; scroll.documentView = inside
        says.font = .systemFont(ofSize: 11); says.lineBreakMode = .byTruncatingTail
        for v in [scroll, plus, says] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// How much room it wants.
    var height: CGFloat { CGFloat(min(most, lines.count)) * AnalyzerList.line + AnalyzerList.foot }
    func put(_ rows: [Row]) {
        if rows.map(\.number) == lines.map(\.row.number), zip(rows, lines).allSatisfy({ $0.name == $1.row.name }) { for (r, l) in zip(rows, lines) { l.put(r) }; return }
        lines.forEach { $0.removeFromSuperview() }
        lines = rows.map { r in Line(r) { [weak self] a in self?.act?(r.number, a) } }
        lines.forEach { inside.addSubview($0) }
        needsLayout = true
    }
    /// Down to the newest line.
    func end() { layoutSubtreeIfNeeded(); inside.scroll(NSPoint(x: 0, y: max(0, inside.frame.height - scroll.contentView.bounds.height))) }
    func levels(_ of: (Int) -> Analyzer.Levels?) { for l in lines { l.levels(of(l.row.number)) } }
    /// A message stays for a while; `overlap` fills the place in between.
    func say(_ s: String) { until = s.isEmpty ? .distantPast : Date().addingTimeInterval(12); says.stringValue = s; says.toolTip = s; says.textColor = NSColor(red: 1, green: 0.682, blue: 0.329, alpha: 1) }
    func idle(_ s: String, _ warm: Bool) { guard until < Date(), says.stringValue != s else { return }; says.stringValue = s; says.toolTip = s; says.textColor = warm ? NSColor(red: 1, green: 0.50, blue: 0.47, alpha: 1) : NSColor(white: 0.5, alpha: 1) }
    var text: String { says.stringValue }

    override func layout() {
        super.layout()
        let h = CGFloat(min(most, lines.count)) * AnalyzerList.line, w = bounds.width
        scroll.frame = CGRect(x: 0, y: 0, width: w, height: h)
        inside.frame = CGRect(x: 0, y: 0, width: w, height: CGFloat(lines.count) * AnalyzerList.line)
        for (i, l) in lines.enumerated() { l.frame = CGRect(x: 0, y: CGFloat(i) * AnalyzerList.line, width: w, height: AnalyzerList.line) }
        let z = plus.intrinsicContentSize.width
        plus.frame = CGRect(x: 6, y: h + 4, width: z, height: 20); says.frame = CGRect(x: z + 16, y: h + 6, width: max(0, w - z - 24), height: 16)
    }
}
