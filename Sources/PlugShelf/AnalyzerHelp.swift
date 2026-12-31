import AppKit

/// The small window behind the ⓘ button: one part of the analyzer at a time, how to read it and what it is good for.
final class AnalyzerHelp: NSViewController {
    /// A line or an area as it looks in the analyzer.
    enum Mark { case fill(NSColor), line(NSColor), dash(NSColor), tick(NSColor) }
    struct Page { let name: String, key: [(Mark, String)], read: [String], use: String }
    private static func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    // the colours of the analyzer
    private static let orange = c(1, 0.682, 0.329), ice = c(0.72, 0.80, 0.90), red = c(1, 0.30, 0.30), green = c(0.27, 0.88, 0.54), dark = c(0.09, 0.50, 0.29), pale = c(1, 0.86, 0.68), grey = c(0.86, 0.88, 0.92), kick = c(1, 0.46, 0.40), bass = c(0.36, 0.72, 1)
    /// In the order and with the names of the Layout menu; the 3D view comes after the curves it shows.
    static let pages = [
        Page(name: "Frequencies", key: [(.fill(orange.withAlphaComponent(0.55)), "This moment"), (.dash(orange), "**Energy**: the average since Clear"), (.line(orange), "**Hold**: the highest level since Clear"), (.fill(grey.withAlphaComponent(0.35)), "**Compare…**: a style or one of your references")],
             read: ["Point at a place to read its frequency, note and level. Click a peak to mark it.", "**Frequency zoom**: the slider below the curves, two fingers apart, or scroll with ⌘. Then drag to move along."],
             use: "Finding what sticks out or is missing. Judge the balance by the dashed line, not by single moments."),
        Page(name: "3D view", key: [(.fill(kick.withAlphaComponent(0.6)), "In front: the tracks, in their colours from Live"), (.line(NSColor(white: 0.85, alpha: 1)), "At the back: the master")],
             read: ["**Turn and tilt**: press beside the curves and drag.", "**Picture**: everything larger, also with two fingers apart. Then drag a curve to move it.", "**Depth**: the planes further apart. Or click, then use the wheel or two fingers up and down; sideways they turn it.", "**Double-click**: back to the start."],
             use: "Seeing which track fills which range when many curves lie on top of each other. For exact levels, **2D** is easier to read."),
        Page(name: "Stereo by frequency", key: [(.fill(ice.withAlphaComponent(0.55)), "This moment. The wider, the more stereo"), (.dash(ice), "The average since Clear"), (.fill(red), "Bass too wide, or it cancels out in mono")],
             read: ["Bass is at the bottom, treble at the top. If the shape leans to a side, the sound sits on that side."],
             use: "Finding the range that causes a stereo problem. If the dashed shape turns red, make that range narrower, or look for a chorus, widener or reverb on it. A short red flash is nothing to worry about."),
        Page(name: "Levels", key: [(.fill(green), "**RMS**: the average level"), (.fill(dark), "The peak of this moment"), (.line(green), "The highest peak, held for a moment")],
             read: ["**True peak**: the highest level since Clear, also between the samples. Red above 0 dBTP.", "**Crest**: how far the peaks stand above the RMS. A small number means strongly compressed or limited."],
             use: "Avoiding distortion, and seeing whether left and right are equally loud and how hard a limiter works."),
        Page(name: "Correlation", key: [(.tick(.white), "Now"), (.fill(green.withAlphaComponent(0.45)), "Where it was in the last three seconds"), (.fill(red), "Below 0: left and right work against each other"), (.fill(orange.withAlphaComponent(0.6)), "**Balance**: which side is louder")],
             read: ["**+1**: left and right are the same, mono. **0**: they have nothing in common, very wide."],
             use: "Checking that a mix survives in mono, on a phone or in a club. Short dips below 0 are normal. If it stays there, sounds get quieter or vanish in mono; **Stereo by frequency** shows where."),
        Page(name: "Scope", key: [(.line(orange), "The sound of this moment, the newest is brightest")],
             read: ["Leaning to **L** or **R**: that side is louder."],
             use: "Seeing the character of the stereo picture at a glance. In most mixes the cloud is higher than it is wide."),
        Page(name: "Polar meter", key: [(.fill(orange.withAlphaComponent(0.5)), "How much sound comes from each direction"), (.line(pale), "The highest levels since Clear")],
             read: ["Up is the middle, left and right are the sides, down is what cancels out in mono. The further from the centre, the louder."],
             use: "Seeing where instruments sit and whether one side is heavier. Much of it pointing down is a warning for mono."),
        Page(name: "Loudness", key: [(.fill(orange), "Up to your target"), (.fill(red), "Above your target"), (.line(red), "Your target, chosen under **•••**"), (.fill(orange.withAlphaComponent(0.5)), "The hill beside a bar: how often each loudness came up")],
             read: ["**Momentary**: the last 0.4 seconds. **Short term**: the last 3. **Integrated**: everything since Clear. **Range**: from quiet to loud parts."],
             use: "Comparing your song with a target. Press **Clear**, play the whole song and read **Integrated**."),
        Page(name: "Track list", key: [(.fill(kick.withAlphaComponent(0.6)), "A track, in its colour from Live"), (.line(NSColor(white: 0.85, alpha: 1)), "The master"), (.fill(red), "Here one track takes loudness from another")],
             read: ["**+ Track** adds single tracks. The camera keeps a snapshot, **Diff** in two lines shows the difference between them."],
             use: "Making room between kick and bass, and comparing before and after a change."),
    ]

    /// A small drawing: a part of the analyzer with everything it can show, or a line of the legend.
    private final class Sketch: NSView {
        var paint: ((CGRect) -> Void)? { didSet { needsDisplay = true } }
        override var isFlipped: Bool { true }
        override func draw(_ r: NSRect) { paint?(bounds) }
    }
    private static func path(_ l: [CGPoint], _ c: NSColor, _ w: CGFloat = 1.5, dash: Bool = false) {
        let p = NSBezierPath(); p.move(to: l[0]); for q in l.dropFirst() { p.line(to: q) }
        p.lineWidth = w; if dash { p.setLineDash([4, 3], count: 2, phase: 0) }; c.setStroke(); p.stroke()
    }
    private static func area(_ l: [CGPoint], _ c: NSColor) { let p = NSBezierPath(); p.move(to: l[0]); for q in l.dropFirst() { p.line(to: q) }; p.close(); c.setFill(); p.fill() }
    private static func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) { c.setFill(); NSRect(x: x, y: y, width: w, height: h).fill(using: .sourceOver) }
    private static func word(_ s: String, _ x: CGFloat, _ y: CGFloat, _ c: NSColor = NSColor(white: 0.62, alpha: 1)) {
        let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: c]); a.draw(at: CGPoint(x: x - a.size().width / 2, y: y))
    }
    static func swatch(_ m: Mark, _ r: CGRect) {
        let y = r.midY
        switch m {
        case .fill(let c): box(0, y - 4, r.width, 8, c)
        case .line(let c): path([CGPoint(x: 0, y: y), CGPoint(x: r.width, y: y)], c, 2)
        case .dash(let c): path([CGPoint(x: 0, y: y), CGPoint(x: r.width, y: y)], c, 2, dash: true)
        case .tick(let c): box(r.midX - 1.5, y - 5, 3, 10, c)
        }
    }
    private static func sketch(_ name: String, _ r: CGRect) {
        let w = r.width, h = r.height, mid = w / 2; box(0, 0, w, h, NSColor(white: 0.066, alpha: 1))
        func bell(_ x: CGFloat, _ at: CGFloat, _ wide: CGFloat) -> CGFloat { exp(-pow((x - at) / wide, 2)) }
        /// A curve over the width: `f` from 0, the bottom, to 1.
        func curve(_ foot: CGFloat, _ f: (CGFloat) -> CGFloat) -> [CGPoint] { stride(from: CGFloat(0), through: 1, by: 0.01).map { CGPoint(x: 8 + $0 * (w - 16), y: foot - f($0) * (foot - 8)) } }
        func filled(_ l: [CGPoint], _ foot: CGFloat, _ c: NSColor) { area([CGPoint(x: l[0].x, y: foot)] + l + [CGPoint(x: l.last!.x, y: foot)], c) }
        func ring(_ x: CGFloat, _ y: CGFloat, _ k: CGFloat) { NSColor(white: 1, alpha: 0.18).setStroke(); NSBezierPath(ovalIn: NSRect(x: x - k, y: y - k, width: 2 * k, height: 2 * k)).stroke() }
        /// The drawings are as high as the text beside them leaves room for.
        let q = h / 96
        switch name {
        case "3D view":
            let far = CGSize(width: w * 0.13, height: h * 0.17), wide = w - 24 - 2 * far.width
            for (k, (c, at, high, spread)) in [(NSColor(white: 0.85, alpha: 1), 0.4, 0.95, 0.3), (bass, 0.55, 0.6, 0.12), (kick, 0.2, 0.75, 0.09)].enumerated() {
                let z = CGFloat(2 - k), foot = h - 22 - z * far.height, x = { (t: CGFloat) in 10 + z * far.width + t * wide }, tall = foot - 6 - (2 - z) * far.height * 0.6
                let l = stride(from: CGFloat(0), through: 1, by: 0.01).map { CGPoint(x: x($0), y: foot - bell($0, CGFloat(at), CGFloat(spread)) * CGFloat(high) * tall) }
                filled(l, foot, c.withAlphaComponent(0.3)); path([CGPoint(x: x(0), y: foot), CGPoint(x: x(1), y: foot)], c.withAlphaComponent(0.6), 1); path(l, c); word(["Master", "Bass", "Kick"][k], x(1) - 18, foot + 3, c)
            }
        case "Frequencies":
            let foot = h - 19, base = { (x: CGFloat) in 0.62 - 0.38 * x + 0.12 * bell(x, 0.16, 0.08) + 0.07 * bell(x, 0.62, 0.1) }
            let band = curve(foot) { 0.60 - 0.30 * $0 }; area(band.map { CGPoint(x: $0.x, y: $0.y - 6) } + band.reversed().map { CGPoint(x: $0.x, y: $0.y + 6) }, grey.withAlphaComponent(0.28))
            filled(curve(foot) { base($0) - 0.16 + 0.09 * sin($0 * 34) }, foot, orange.withAlphaComponent(0.5)); path(curve(foot, base), orange, 2, dash: true); path(curve(foot) { base($0) + 0.17 + 0.03 * sin($0 * 27) }, orange)
            for (t, x) in [("Bass", 0.06), ("Middle", 0.5), ("Treble", 0.93)] { word(t, 8 + x * (w - 16), foot + 2) }
        case "Stereo by frequency":
            let wide = { (t: CGFloat, k: CGFloat) in (6 + 70 * pow(1 - t, 0.8) * (1 + 0.18 * sin(t * 21))) * k + 46 * k * bell(t, 0.86, 0.06) }, lines = stride(from: CGFloat(0), through: 1, by: 0.02).map { $0 }
            path([CGPoint(x: mid, y: 4), CGPoint(x: mid, y: h - 4)], NSColor(white: 1, alpha: 0.25), 1)
            for t in lines.dropLast() { let y = 6 + t * (h - 12), k = wide(t, 0.8), bad = t > 0.78 && t < 0.94; box(mid - k, y, 2 * k, (h - 12) * 0.02 + 0.3, bad ? red.withAlphaComponent(0.8) : ice.withAlphaComponent(0.5)) }
            for s in [-1.0, 1] as [CGFloat] { for (from, to, c) in [(0.0, 0.79, ice), (0.79, 0.94, red), (0.94, 1.0, ice)] as [(CGFloat, CGFloat, NSColor)] { path(lines.filter { $0 > from - 0.011 && $0 < to + 0.011 }.map { CGPoint(x: mid + s * wide($0, 1.15), y: 6 + $0 * (h - 12)) }, c, 1.2, dash: true) } }
            word("L", 12, h / 2 - 6); word("R", w - 12, h / 2 - 6); word("Treble", 32, 5); word("Bass", 28, h - 19)
        case "Levels":
            for (i, (rms, peak, held)) in [(0.52, 0.72, 0.88), (0.48, 0.66, 0.84)].enumerated() {
                let x = mid - 42 + CGFloat(i) * 46, y = { (v: Double) in h - 19 - CGFloat(v) * (h - 22) }
                box(x, y(peak), 38, h - 19 - y(peak), dark); box(x, y(rms), 38, h - 19 - y(rms), green); box(x, y(held), 38, 2, green); word(i == 0 ? "L" : "R", x + 19, h - 17)
            }
        case "Correlation":
            for (k, (a, n, b)) in [("L", "Balance", "R"), ("−1", "Correlation", "+1")].enumerated() {
                let y = (26 + CGFloat(k) * 42) * q, x = { (v: CGFloat) in mid + v * (mid - 24) }
                box(x(-1), y, x(1) - x(-1), 5, NSColor(white: 1, alpha: 0.12)); word(a, x(-1), y - 19); word(b, x(1), y - 19); word(n, mid, y - 19); box(mid - 0.5, y - 3, 1, 11, NSColor(white: 1, alpha: 0.5))
                if k == 0 { box(x(-0.04), y, x(0.16) - x(-0.04), 5, orange.withAlphaComponent(0.6)); box(x(0.06) - 1.5, y - 3, 3, 11, .white) }
                else { box(x(-1), y, x(0) - x(-1), 5, red.withAlphaComponent(0.75)); box(x(0.3), y, x(0.78) - x(0.3), 5, green.withAlphaComponent(0.6)); box(x(0.6) - 1.5, y - 3, 3, 11, .white); word("0", mid, y + 9); word("problem in mono", x(-0.5), y + 9, red); word("good", x(0.5), y + 9, green) }
            }
        case "Scope":
            for (i, (name, wide, high)) in [("Mono", 0.0, 1.0), ("Healthy stereo", 0.5, 0.95), ("Cancels in mono", 1.0, 0.22)].enumerated() {
                let x = w * (CGFloat(i) * 2 + 1) / 6, y = h / 2 - 8, k = min(h / 2 - 14, w / 6 - 8); ring(x, y, k)
                path(stride(from: 0.0, through: 60, by: 0.12).map { t in let a = sin(t * 1.9) * cos(t * 0.31), b = sin(t * 1.37 + 1) * cos(t * 0.23); return CGPoint(x: x + CGFloat(b * wide) * k, y: y + CGFloat(a * high) * k) }, orange.withAlphaComponent(0.75), 0.9)
                word(name, x, h - 17, i == 2 ? red : NSColor(white: 0.75, alpha: 1))
            }
        case "Polar meter":
            let k = h / 2 - 18, y = h / 2; for q in [0.5, 1.0] as [CGFloat] { ring(mid, y, k * q) }
            let edge = { (up: CGFloat, side: CGFloat, low: CGFloat) in (0...72).map { i -> CGPoint in let a = CGFloat(i) / 36 * .pi, s = cos(a), v = 0.12 + (s > 0 ? up * pow(s, 3) : low * pow(-s, 3)) + side * abs(sin(a)); return CGPoint(x: mid + sin(a) * v * k, y: y - cos(a) * v * k) } }
            let now = edge(0.62, 0.3, 0.06); area(now, orange.withAlphaComponent(0.45)); path(now, orange); path(edge(0.82, 0.48, 0.18), pale)
            word("Middle", mid, 0); word("L", mid - k - 9, y - 8); word("R", mid + k + 9, y - 8); word("Cancels in mono", mid, h - 15, red)
        case "Loudness":
            let foot = h - 19, target = 36 * q, step = (w - 24) / 4
            for (i, (n, top)) in [("Momentary", 18.0), ("Short term", 28), ("Integrated", 42)].enumerated() {
                let x = 12 + CGFloat(i) * step + 8, t = CGFloat(top) * q; box(x, max(t, target), 22, foot - max(t, target), orange); if t < target { box(x, t, 22, target - t, red) }
                if i < 2 { for (a, b, c) in [(target, foot, orange), (14, target, red)] { area([CGPoint(x: x + 24, y: a), CGPoint(x: x + 24, y: b)] + stride(from: b, through: a, by: -1).map { CGPoint(x: x + 24 + 20 * bell($0, 48 * q, 14 * q), y: $0) }, c.withAlphaComponent(0.55)) } }
                word(n, x + 20, foot + 2)
            }
            let x = 12 + 3 * step + 10; path([CGPoint(x: x, y: 26 * q), CGPoint(x: x + 20, y: 26 * q), CGPoint(x: x + 20, y: 62 * q), CGPoint(x: x, y: 62 * q)], NSColor(white: 0.86, alpha: 1)); word("Range", x + 14, foot + 2)
            path([CGPoint(x: 8, y: target), CGPoint(x: w - 8, y: target)], red, 1.2)
        default:
            let foot = h - 19, a = curve(foot) { 0.72 * bell($0, 0.22, 0.13) + 0.2 * bell($0, 0.6, 0.12) }, b = curve(foot) { 0.58 * bell($0, 0.38, 0.17) + 0.12 * bell($0, 0.75, 0.1) }
            filled(b, foot, bass.withAlphaComponent(0.45)); filled(a, foot, kick.withAlphaComponent(0.45)); path(b, bass); path(a, kick); path(curve(foot) { 0.9 * bell($0, 0.27, 0.2) + 0.42 * bell($0, 0.68, 0.3) }, NSColor(white: 0.85, alpha: 1))
            box(8 + 0.2 * (w - 16), foot - 5, 0.22 * (w - 16), 5, red); word("Kick", 8 + 0.2 * (w - 16), foot + 2, kick); word("Bass", 8 + 0.43 * (w - 16), foot + 2, bass)
        }
    }
    private static var last = "Correlation"
    private let head = NSTextField(labelWithString: ""), read = NSTextField(wrappingLabelWithString: ""), use = NSTextField(wrappingLabelWithString: "")
    private let picture = Sketch(), key = NSStackView()
    private static let wide: CGFloat = 350, least: CGFloat = 96
    private lazy var tall = picture.heightAnchor.constraint(equalToConstant: Self.least)
    private var words = NSStackView(), high: CGFloat = 0
    private var chips: [AnalyzerWindow.Chip] = []

    override func loadView() {
        chips = Self.pages.map { p in AnalyzerWindow.Chip(p.name, "") { [weak self] _ in self?.show(p) } }
        let names = NSStackView(views: chips); names.orientation = .vertical; names.alignment = .leading; names.spacing = 3
        let title = NSTextField(labelWithString: "Good for"); title.font = .systemFont(ofSize: 13, weight: .semibold); title.textColor = NSColor(red: 1, green: 0.682, blue: 0.329, alpha: 1)
        head.font = .systemFont(ofSize: 17, weight: .semibold)
        words = NSStackView(views: [head, picture, key, read, title, use]); words.orientation = .vertical; words.alignment = .leading; words.spacing = 8; words.setCustomSpacing(12, after: key); words.setCustomSpacing(12, after: read); words.setCustomSpacing(3, after: title)
        key.orientation = .vertical; key.alignment = .leading; key.spacing = 4
        picture.widthAnchor.constraint(equalToConstant: Self.wide).isActive = true; tall.isActive = true
        let v = NSView()
        for s in [names, words] as [NSView] { s.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(s) }
        for c in chips { c.font = .systemFont(ofSize: 12, weight: .medium); c.widthAnchor.constraint(equalToConstant: 146).isActive = true; c.heightAnchor.constraint(equalToConstant: 26).isActive = true }
        for t in [read, use] { t.widthAnchor.constraint(equalToConstant: Self.wide).isActive = true; t.preferredMaxLayoutWidth = Self.wide }
        NSLayoutConstraint.activate([
            names.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 14), names.topAnchor.constraint(equalTo: v.topAnchor, constant: 14), names.bottomAnchor.constraint(lessThanOrEqualTo: v.bottomAnchor, constant: -14),
            words.leadingAnchor.constraint(equalTo: names.trailingAnchor, constant: 16), words.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -16), words.topAnchor.constraint(equalTo: v.topAnchor, constant: 14), words.bottomAnchor.constraint(lessThanOrEqualTo: v.bottomAnchor, constant: -16),
        ])
        view = v
        // as high as the longest text, so that nothing jumps when another part is chosen
        high = Self.pages.map { p -> CGFloat in fill(p); v.layoutSubtreeIfNeeded(); return max(names.fittingSize.height, words.fittingSize.height) }.max() ?? 300
        show(Self.pages.first { $0.name == Self.last } ?? Self.pages[0])
        preferredContentSize = NSSize(width: 14 + 146 + 16 + Self.wide + 16, height: high + 30)
    }
    private func show(_ p: Page) {
        Self.last = p.name; for c in chips { c.on = c.title == p.name }
        fill(p); tall.constant = Self.least; view.layoutSubtreeIfNeeded()
        // a short text leaves its room to the drawing
        tall.constant = min(200, Self.least + max(0, high - words.fittingSize.height))
    }
    private func fill(_ p: Page) {
        head.stringValue = p.name; picture.paint = { Self.sketch(p.name, $0) }
        picture.setAccessibilityElement(true); picture.setAccessibilityRole(.image); picture.setAccessibilityLabel("Drawing of \(p.name), explained by the lines below")
        for old in key.arrangedSubviews { old.removeFromSuperview() }
        for (m, t) in p.key {
            let mark = Sketch(), says = NSTextField(wrappingLabelWithString: ""); mark.paint = { Self.swatch(m, $0) }; says.attributedStringValue = Self.text([t]); says.preferredMaxLayoutWidth = Self.wide - 32
            mark.widthAnchor.constraint(equalToConstant: 24).isActive = true; mark.heightAnchor.constraint(equalToConstant: 14).isActive = true; says.widthAnchor.constraint(lessThanOrEqualToConstant: Self.wide - 32).isActive = true
            let row = NSStackView(views: [mark, says]); row.spacing = 8; row.alignment = .centerY; key.addArrangedSubview(row)
        }
        read.attributedStringValue = Self.text(p.read); use.attributedStringValue = Self.text([p.use]) }
    private static func text(_ l: [String]) -> NSAttributedString {
        let out = NSMutableAttributedString(), gap = NSMutableParagraphStyle(); gap.paragraphSpacing = 6; gap.lineSpacing = 1.5
        for (i, s) in l.enumerated() {
            for (k, part) in (s + (i < l.count - 1 ? "\n" : "")).components(separatedBy: "**").enumerated() {
                out.append(NSAttributedString(string: part, attributes: [.font: NSFont.systemFont(ofSize: 14, weight: k % 2 == 1 ? .semibold : .regular), .foregroundColor: NSColor(white: k % 2 == 1 ? 0.96 : 0.80, alpha: 1), .paragraphStyle: gap]))
            }
        }
        return out
    }
}
