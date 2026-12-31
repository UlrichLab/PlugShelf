import AppKit
import WebKit
import Metal

/// The analyzer with its buttons. It lies in the Analysis tab, at the place the page keeps free for it, or in a window of its own that
/// floats over Live without taking the keyboard from it, so the space bar still plays.
/// It listens while it is to be seen, and stops when another tab is opened; on request it goes on there.
final class AnalyzerWindow: NSObject, NSWindowDelegate {
    private final class Panel: NSPanel { override var canBecomeKey: Bool { true } }
    /// A flat button like Live's: lit orange when it is on.
    final class Chip: NSButton {
        var on = false { didSet { needsDisplay = true } }
        /// A small field in the colour of a track instead of orange.
        var tint: NSColor? { didSet { needsDisplay = true } }
        /// A picture instead of a word.
        var symbol: String?
        private var act: ((Chip) -> Void)?, over = false
        convenience init(_ title: String, _ tip: String, _ act: @escaping (Chip) -> Void) {
            self.init(title: title, target: nil, action: nil)
            self.act = act; toolTip = tip; target = self; action = #selector(go); isBordered = false; font = .systemFont(ofSize: 11, weight: .medium)
            setAccessibilityLabel(title)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        @objc private func go() { act?(self) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override var intrinsicContentSize: NSSize { NSSize(width: ceil((title as NSString).size(withAttributes: [.font: font!]).width) + 18, height: 22) }
        override func mouseEntered(with event: NSEvent) { over = true; needsDisplay = true }
        override func mouseExited(with event: NSEvent) { over = false; needsDisplay = true }
        override func draw(_ r: NSRect) {
            if let tint {
                if on { tint.setFill(); bounds.fill() } else { tint.withAlphaComponent(0.7).setStroke(); let b = NSBezierPath(rect: bounds.insetBy(dx: 0.75, dy: 0.75)); b.lineWidth = 1.5; b.stroke() }
                return
            }
            let orange = NSColor(red: 1, green: 0.682, blue: 0.329, alpha: 1), full = on
            (full ? orange : NSColor(white: over ? 0.24 : 0.17, alpha: 1)).setFill(); bounds.fill()
            if let symbol, let i = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 15, weight: .semibold).applying(.init(paletteColors: [NSColor(white: 0.96, alpha: 1)]))) {
                i.draw(in: NSRect(x: (bounds.width - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height)); return
            }
            let a = NSAttributedString(string: title, attributes: [.font: font!, .foregroundColor: full ? NSColor(white: 0.05, alpha: 1) : NSColor(white: isEnabled ? 0.82 : 0.4, alpha: 1)]), z = a.size()
            a.draw(at: NSPoint(x: (bounds.width - z.width) / 2, y: (bounds.height - z.height) / 2))
        }
    }

    let engine: Analyzer; private let store: UserDefaults
    private var panel: Panel?, box: NSView?, view: AnalyzerView?, bar = NSStackView(), left: NSLayoutConstraint?, spot: CGRect?, listening = false, look: AnalyzerLook, always: Bool
    private var references: [AnalyzerReference] = [], diff: [Int] = []
    private let folder: URL
    private lazy var shots: AnalyzerShots = {
        let s = AnalyzerShots(folder), saved = store.dictionary(forKey: "analyzerShots") as? [String: [String: Any]] ?? [:]
        for one in s.all { if let l = saved[one.id] { choice(one.number, l) } }
        return s
    }()
    private var sides: [Chip] = [], energy: Chip!, hold: Chip!, compare: Chip!, freeze: Chip!, pick: Chip!, flat: Chip!, solid: Chip!, window: Chip!, layout: Chip!, status = NSTextField(labelWithString: "")
    private var list: AnalyzerList?, room: NSLayoutConstraint?, leave: DispatchWorkItem?
    // what the user has chosen for the tracks, by their number
    private var hidden: Set<Int> = [], solo: Set<Int> = [], offsets: [Int: Double] = [:], smooths: [Int: Double] = [:], channels: [Int: AnalyzerLook.Sides] = [:], masterOn = true
    /// The page; the analyzer lies on top of it.
    weak var host: WKWebView?
    /// Told to the page: opened, closed, always on or not.
    var changed: (([String: Any]) -> Void)?

    init(store: UserDefaults = .standard, engine: Analyzer = Analyzer(), folder: URL = Paths.support.appendingPathComponent("analyzer-snapshots", isDirectory: true)) {
        self.store = store; self.engine = engine; self.folder = folder
        look = AnalyzerLook.read(store.data(forKey: "analyzerLook")); if look.reference == "*snapshot" { look.reference = "" }
        always = store.bool(forKey: "analyzerAlways")
        super.init()
        // behind something else nothing has to be drawn; measuring goes on
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] n in
            guard let v = self?.view, let w = v.window, w === n.object as? NSWindow else { return }
            if w.occlusionState.contains(.visible) { v.stir() } else { v.isPaused = true }
        }
        engine.tracks.changed = { [weak self] in DispatchQueue.main.async { self?.pickTracks(); self?.view?.stir() } }
        engine.changed = { [weak self] in DispatchQueue.main.async { self?.refresh(); self?.view?.stir() } }
    }
    var state: [String: Any] { ["open": isOpen, "always": always, "able": MTLCreateSystemDefaultDevice() != nil, "listening": listening] }

    var isOpen: Bool { panel?.isVisible ?? false }
    func atStart() {
        guard always else { return }
        sync()
        if store.bool(forKey: "analyzerOpen") { open() }
    }
    /// Into a window of its own.
    func open() {
        guard let box = make() else { return }
        let p = panel ?? makePanel(); panel = p
        if p.contentView !== box { box.removeFromSuperview(); p.contentView = box; left?.constant = 32 }
        if let s = (p.screen ?? NSScreen.main)?.visibleFrame { p.setFrame(AnalyzerWindow.inside(p.frame, s), display: false) }
        p.orderFrontRegardless(); store.set(true, forKey: "analyzerOpen")
        sync(); refresh(); fit(); view?.stir(); changed?(state)
    }
    /// Whole on the screen: what hung over its edge, the track list at the bottom first of all, was cut off.
    static func inside(_ f: NSRect, _ s: NSRect) -> NSRect {
        let w = min(f.width, s.width), h = min(f.height, s.height)
        return NSRect(x: min(max(f.minX, s.minX), s.maxX - w), y: min(max(f.minY, s.minY), s.maxY - h), width: w, height: h)
    }
    /// Back into the tab. The window is only put away: closing it would stop the drawing of a view in it for good.
    func close() {
        guard isOpen, let panel else { return }
        box?.removeFromSuperview(); panel.contentView = NSView(); panel.orderOut(nil)
        store.set(false, forKey: "analyzerOpen")
        place(spot); sync(); refresh(); changed?(state)
    }
    /// Where the page keeps room for it, from the top left; nil while another tab is open.
    func place(_ r: CGRect?) {
        spot = r; defer { sync() }
        guard !isOpen, let host else { return }
        // the page counts in its own points, which are smaller while it is drawn smaller
        guard let r = r.map({ $0.applying(CGAffineTransform(scaleX: host.pageZoom, y: host.pageZoom)) }), let box = make() else { box?.removeFromSuperview(); return }
        box.autoresizingMask = []; box.translatesAutoresizingMaskIntoConstraints = true; left?.constant = 6
        if box.superview !== host { host.addSubview(box) }
        box.frame = host.isFlipped ? r : CGRect(x: r.minX, y: host.bounds.height - r.maxY, width: r.width, height: r.height)
        refresh(); fit(); view?.stir()
    }
    func set(always on: Bool) {
        always = on; store.set(on, forKey: "analyzerAlways")
        sync(); changed?(state)
    }
    func use(_ l: [AnalyzerReference]) { references = l; pickReference() }

    // MARK: for a program next to PlugShelf (GroovePilot)

    private var before: (solo: Set<Int>, diff: [Int])?
    var soloed: Set<Int> { solo }
    private func number(_ name: String) -> Int? { name.isEmpty ? 0 : engine.tracks.all.first { $0.info.name.caseInsensitiveCompare(name) == .orderedSame }?.number }
    /// Only this track in the picture, or only the master for an empty name; nil: everything as it was. False when the track has no PlugShelf Track: then it is the master.
    @discardableResult
    func alone(_ name: String?) -> Bool {
        defer { pickTracks(); view?.stir() }
        guard let name else { if let b = before { solo = b.solo; diff = b.diff; before = nil }; return true }
        if before == nil { before = (solo, diff) }
        let n = number(name); solo = [n ?? 0]; diff = []
        return n != nil
    }
    func clear() { engine.clear() }
    /// What has been measured since the last Clear: 120 levels from 20 Hz, twelve to an octave, as Song Analysis has them (white noise is flat), and the meters.
    func values(_ name: String) -> [String: Any]? {
        guard let n = number(name), let s = n == 0 ? engine.strand : engine.tracks.all.first(where: { $0.number == n })?.strand, s.curves.seconds > 0 else { return nil }
        return AnalyzerWindow.values(s)
    }
    static func values(_ s: Strand) -> [String: Any] {
        let e = s.curves.energy(.all), per = FilterBank.perOctave / 12, l = s.levels
        let curve = (0..<e.count / per).map { i -> Double in
            let p = Double(e[i * per..<(i + 1) * per].reduce(0, +)) / Double(per), f = FilterBank.hz((Double(i) + 0.5) * Double(per))
            return max(-160, 10 * log10(max(p, 1e-16)) - 10 * log10(f / 1000))
        }
        var o: [String: Any] = ["average": curve, "seconds": s.curves.seconds, "truePeak": Double(l.truePeak), "short": l.short, "correlation": l.correlation]
        if let i = l.integrated { o["integrated"] = i }
        return o
    }
    /// Seen, it listens; there is no button for it. A dialog that covers it for a moment, or a quick look at another tab, does not end the measurement.
    private func sync() {
        leave?.cancel(); leave = nil
        if isOpen || spot != nil || always { if !listening { listen(true) }; return }
        guard listening else { return }
        let w = DispatchWorkItem { [weak self] in self?.listen(false) }; leave = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    }
    private func listen(_ on: Bool) {
        listening = on
        if on { engine.start(Analyzer.Source(rawValue: look.source) ?? .live) } else { engine.stop() }
        refresh(); view?.stir(); changed?(state)
    }

    func windowShouldClose(_ w: NSWindow) -> Bool { close(); return false }
    func windowDidResize(_ n: Notification) { fit() }

    // MARK: building

    private func makePanel() -> Panel {
        let p = Panel(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 470), styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        p.title = "PlugShelf Analyzer"; p.titleVisibility = .hidden; p.titlebarAppearsTransparent = true; p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false
        p.animationBehavior = .none; p.becomesKeyOnlyIfNeeded = true; p.isMovableByWindowBackground = false
        p.collectionBehavior = [.fullScreenAuxiliary, .managed]
        p.appearance = NSAppearance(named: .darkAqua); p.backgroundColor = NSColor(red: 0.106, green: 0.106, blue: 0.106, alpha: 1)
        p.minSize = NSSize(width: 480, height: 240); p.delegate = self
        for b in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { p.standardWindowButton(b)?.isHidden = true }
        p.setFrameAutosaveName("PlugShelfAnalyzer")
        if !p.setFrameUsingName("PlugShelfAnalyzer") { p.center() }
        return p
    }
    /// The analyzer itself, once.
    func make() -> NSView? {
        if let box { return box }
        guard let painter = AnalyzerRenderer() else { return nil }
        let v = AnalyzerView(engine, painter), box = NSView(frame: NSRect(x: 0, y: 0, width: 1060, height: 470)); v.look = look
        box.wantsLayer = true; box.layer?.backgroundColor = NSColor(red: 0.106, green: 0.106, blue: 0.106, alpha: 1).cgColor

        sides = [(AnalyzerLook.Sides.both, "Stereo", "All curves: left and right together"), (.ms, "M/S", "All curves: middle and sides. The master in orange and blue, tracks in their colour and a paler one."), (.lr, "L/R", "All curves: left and right. The master in orange and blue, tracks in their colour and a paler one.")].map { s, n, t in
            let c = Chip(n, t) { [weak self] _ in self?.sidesAll(s) }; c.identifier = .init(s.rawValue); return c
        }
        energy = Chip("Energy", "Dashed: where the most sound is, averaged since the last Clear") { [weak self] _ in self?.edit { $0.energy.toggle() } }
        hold = Chip("Hold", "Solid: the highest level every frequency has reached since the last Clear") { [weak self] _ in self?.edit { $0.hold.toggle() } }
        compare = Chip("Compare…", "A style or one of your references behind the curves") { [weak self] c in self?.show(self?.compareMenu(), c) }
        let clear = Chip("Clear", "Starts Energy, Hold and the loudness anew") { [weak self] _ in self?.engine.clear(); self?.view?.stir() }
        layout = Chip("Layout", "What is shown. Drag the gaps between the parts to change their width.") { [weak self] c in self?.show(self?.layoutMenu(), c) }
        freeze = Chip("Freeze", "Holds the picture, the measurement goes on") { [weak self] c in guard let v = self?.view else { return }; v.frozen.toggle(); c.on = v.frozen }
        pick = Chip("Pick", "Then click a curve: it is held as it is now, with its strongest frequencies; everything goes on. A click beside it lets it go. Switched off, a click marks a peak.") { [weak self] _ in self?.edit { $0.pick.toggle() } }
        window = Chip("Own window", "Floats over Live, next to everything else. Closed, it is back in this tab.") { [weak self] _ in self?.open() }
        let more = Chip("•••", "Resolution, slope, range, loudness target") { [weak self] c in self?.show(self?.moreMenu(), c) }
        flat = Chip("2D", "All curves in one plane") { [weak self] _ in self?.edit { $0.solid = false } }
        // where the 2D half has no room, a second click leads back
        solid = Chip("3D", "Every line on a plane of its own. Beside the curves press and drag to turn it. After a click the wheel, or two fingers up and down, moves the planes apart; two fingers sideways turn it. Double-click: as at the start.") { [weak self] _ in self?.edit { $0.solid = !$0.solid || self?.flat.isHidden == false } }
        let info = Chip("", "How to read each part, and what it is good for") { c in
            let p = NSPopover(); p.behavior = .transient; p.appearance = NSAppearance(named: .darkAqua); p.contentViewController = AnalyzerHelp()
            p.show(relativeTo: c.bounds, of: c, preferredEdge: c.isFlipped ? .maxY : .minY)
        }
        info.symbol = "info.circle"; info.setAccessibilityLabel("How to read the analyzer"); info.widthAnchor.constraint(equalToConstant: 26).isActive = true
        status.font = .systemFont(ofSize: 11); status.textColor = NSColor(white: 0.55, alpha: 1); status.lineBreakMode = .byTruncatingTail; status.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let gaps = [NSView(), NSView()]; for g in gaps { g.setContentHuggingPriority(.init(1), for: .horizontal); g.setContentCompressionResistancePriority(.init(1), for: .horizontal) }
        bar = NSStackView(views: sides + [energy, hold, compare, clear, pick, freeze, gaps[0], flat, solid, gaps[1], status, layout, window, more, info])
        gaps[0].widthAnchor.constraint(equalTo: gaps[1].widthAnchor).isActive = true
        bar.spacing = 4; bar.orientation = .horizontal; bar.alignment = .centerY
        bar.setCustomSpacing(12, after: sides[2]); bar.setCustomSpacing(8, after: compare); bar.setCustomSpacing(8, after: status); bar.setCustomSpacing(0, after: flat)
        let l = AnalyzerList { [weak self] c in self?.choose(c) }; l.act = { [weak self] n, a in self?.act(n, a) }; list = l
        v.resized = { [weak self] l in self?.edit { $0 = l } }
        v.beat = { [weak self] in self?.pulse() }
        let h = l.heightAnchor.constraint(equalToConstant: 50); room = h
        for s in [v, bar, l] as [NSView] { s.translatesAutoresizingMaskIntoConstraints = false; box.addSubview(s) }
        let lead = bar.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 32); left = lead
        NSLayoutConstraint.activate([lead, bar.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -6), bar.topAnchor.constraint(equalTo: box.topAnchor, constant: 3), bar.heightAnchor.constraint(equalToConstant: 24),
                                     v.leadingAnchor.constraint(equalTo: box.leadingAnchor), v.trailingAnchor.constraint(equalTo: box.trailingAnchor), v.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: -1), v.bottomAnchor.constraint(equalTo: l.topAnchor),
                                     l.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 6), l.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -6), l.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -6), h])
        self.box = box; view = v
        engine.use(FilterBank.Detail(rawValue: look.detail) ?? .high); engine.autoClear = look.autoClear
        pickReference(); pickTracks()
        return box
    }
    /// A small window keeps what matters most; the rest stays in the menu.
    func fit() {
        guard let w = box?.frame.width else { return }
        let few = 452 + (left?.constant ?? 6)
        let parts: [(NSView, CGFloat)] = [(status, 1020), (freeze, 750), (energy, few), (hold, few), (flat, few)] + sides.map { ($0, 690) }
        for (v, least) in parts { v.isHidden = w < least }
        window.isHidden = isOpen || w < 880
        bar.spacing = w < 380 ? 1 : 4; bar.setCustomSpacing(w < 380 ? 1 : 8, after: compare)
        // no list where the picture would become too small
        let high = box?.frame.height ?? 0, tall = look.list && high > 260; list?.most = high > 560 ? 8 : 5; list?.needsLayout = true
        list?.isHidden = !tall; room?.constant = tall ? list?.height ?? 0 : 0
    }

    // MARK: tracks

    private static let palette: [NSColor] = [(1, 0.42, 0.38), (0.36, 0.72, 1), (0.42, 0.88, 0.52), (1, 0.80, 0.33), (0.76, 0.56, 1), (0.36, 0.88, 0.86), (1, 0.56, 0.80), (0.72, 0.76, 0.82)].map { NSColor(red: $0.0, green: $0.1, blue: $0.2, alpha: 1) }
    /// The colours the tracks have in Live, light enough for the dark ground; two that look alike get another one,
    /// and so does one that looks like the light grey of the master next to them.
    static func colours(_ l: [Int]) -> [NSColor] {
        func far(_ a: NSColor, _ b: NSColor) -> CGFloat { abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent) }
        let own = l.map { c -> NSColor in
            var r = CGFloat(c >> 16 & 255) / 255, g = CGFloat(c >> 8 & 255) / 255, b = CGFloat(c & 255) / 255
            let light = max(r, g, b); if light < 0.8 { let k = 0.8 / max(0.05, light); r = min(1, r * k + 0.05); g = min(1, g * k + 0.05); b = min(1, b * k + 0.05) }
            return NSColor(red: r, green: g, blue: b, alpha: 1)
        }
        var out = [NSColor?](repeating: nil, count: l.count)
        let free = { (x: NSColor) in !(out.compactMap { $0 } + [NSColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1)]).contains { far($0, x) < 0.46 } }
        // first those that can keep their own, so that a substitute does not take it from them
        for i in own.indices where free(own[i]) { out[i] = own[i] }
        for i in own.indices where out[i] == nil { out[i] = palette.first(where: free) ?? own[i] }
        return out.map { $0! }
    }
    private func pickTracks() {
        guard let view, let list else { return }
        let all = engine.tracks.all, silent = engine.tracks.silent, stills = shots.all, colours = AnalyzerWindow.colours(all.map(\.info.color) + stills.map(\.color)), tints = Array(colours.prefix(all.count)), known = Set(all.map(\.number) + stills.map(\.number))
        diff.removeAll { $0 != 0 && !known.contains($0) }
        hidden.formIntersection(known); solo.formIntersection(known.union([0]))
        // more than the graphics chip should do at once stay in the list, switched off
        let on = all.filter { !hidden.contains($0.number) }; for t in on.dropFirst(Tracks.most) { hidden.insert(t.number) }
        engine.tracks.on = AnalyzerWindow.heard(all.map(\.number), hidden: hidden, solo: solo.union(diff))
        // a new track is as smooth as the master, and then goes its own way
        smooths = smooths.filter { known.contains($0.key) }; for n in known where smooths[n] == nil { smooths[n] = look.smooth }
        channels = channels.filter { known.contains($0.key) }; for n in known where channels[n] == nil { channels[n] = look.sides }
        let seen = { (n: Int) in self.solo.isEmpty ? (n == 0 ? self.masterOn : !self.hidden.contains(n)) : self.solo.contains(n) }
        view.layers = zip(all, tints).filter { seen($0.0.number) }.map { t, c in AnalyzerLayer(number: t.number, name: t.info.name, tint: SIMD4(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), 1), strand: t.strand, offset: offsets[t.number] ?? 0, smooth: smooths[t.number] ?? 0, sides: channels[t.number] ?? .both, id: t.info.id, above: t.info.above) }
        view.master = seen(0)
        func light(_ c: NSColor) -> SIMD4<Float> { SIMD4(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), 1) }
        let marked = zip(stills, colours.dropFirst(all.count))
        view.stills = marked.filter { seen($0.0.number) }.map { s, c in let p = (channels[s.number] ?? .both).parts; return AnalyzerStill(number: s.number, name: s.title, tint: light(c), energy: p.map { s.energy[$0] ?? [] }, hold: p.map { s.hold[$0] ?? [] }, offset: offsets[s.number] ?? 0, smooth: smooths[s.number] ?? 0) }
        view.diff = diff.compactMap { n in
            if n == 0 { let c = engine.curves; return AnalyzerSide(number: 0, name: look.source == "mac" ? "This Mac" : "Master", tint: AnalyzerView.orange, sides: look.sides, offset: 0, smooth: look.smooth) { c.energy($0) } }
            if let (t, c) = zip(all, tints).first(where: { $0.0.number == n }) { let e = t.strand.curves; return AnalyzerSide(number: n, name: t.info.name, tint: light(c), sides: channels[n] ?? .both, offset: offsets[n] ?? 0, smooth: smooths[n] ?? 0) { e.energy($0) } }
            return marked.first { $0.0.number == n }.map { s, c in AnalyzerSide(number: n, name: s.title, tint: light(c), sides: channels[n] ?? .both, offset: offsets[n] ?? 0, smooth: smooths[n] ?? 0) { s.energy[$0] ?? [] } }
        }
        store.set(Dictionary(uniqueKeysWithValues: stills.map { s in (s.id, ["on": !hidden.contains(s.number), "offset": offsets[s.number] ?? 0, "smooth": smooths[s.number] ?? 0, "sides": (channels[s.number] ?? .both).rawValue] as [String: Any]) }), forKey: "analyzerShots")
        let first = AnalyzerList.Row(number: 0, name: look.source == "mac" ? "This Mac" : "Master", tint: view.layers.isEmpty && !(look.rainbow && look.sides.parts.count == 1) ? NSColor(srgbRed: 1, green: 0.682, blue: 0.329, alpha: 1) : NSColor(srgbRed: 0.85, green: 0.85, blue: 0.85, alpha: 1), on: seen(0), solo: solo.contains(0), offset: 0, smooth: look.smooth, sides: look.sides, diff: diff.contains(0))
        list.put([first] + zip(all, tints).map { t, c in .init(number: t.number, name: t.info.name, tint: c, on: seen(t.number), solo: solo.contains(t.number), offset: offsets[t.number] ?? 0, smooth: smooths[t.number] ?? 0, sides: channels[t.number] ?? .both, diff: diff.contains(t.number), silent: silent[t.number]) }
            + marked.map { s, c in .init(number: s.number, name: s.title, tint: c, on: seen(s.number), solo: solo.contains(s.number), offset: offsets[s.number] ?? 0, smooth: smooths[s.number] ?? 0, sides: channels[s.number] ?? .both, diff: diff.contains(s.number), note: s.note, peak: s.peak, loud: s.loud) })
        fit(); refresh(); pulse()
    }
    /// Which tracks are calculated: what is shown, and what is looked at alone even if it is switched off otherwise. That one comes first where it gets too much.
    static func heard(_ all: [Int], hidden: Set<Int>, solo: Set<Int>) -> Set<Int> { Set((all.filter { solo.contains($0) } + all.filter { !solo.contains($0) && !hidden.contains($0) }).prefix(Tracks.most)) }
    /// What the user has chosen for a snapshot, as it was before the last start.
    private func choice(_ n: Int, _ l: [String: Any]) {
        if l["on"] as? Bool == false { hidden.insert(n) }
        offsets[n] = l["offset"] as? Double; smooths[n] = l["smooth"] as? Double; channels[n] = (l["sides"] as? String).flatMap(AnalyzerLook.Sides.init)
    }
    /// Energy and Hold of a track, or of the master, 0, as they are now: a line of its own that stays.
    private func shoot(_ n: Int) {
        guard let s = n == 0 ? engine.strand : engine.tracks.all.first(where: { $0.number == n })?.strand else { return }
        guard s.curves.seconds > 0 else { list?.say("Nothing has been measured yet. Play first, then take the snapshot."); return }
        guard shots.all.count < AnalyzerShots.most else { list?.say("\(AnalyzerShots.most) snapshots are kept. Delete one first."); return }
        // a colour none of the lines has yet
        let used = AnalyzerWindow.colours(engine.tracks.all.map(\.info.color) + shots.all.map(\.color)), free = { (x: NSColor) in !used.contains { abs($0.redComponent - x.redComponent) + abs($0.greenComponent - x.greenComponent) + abs($0.blueComponent - x.blueComponent) < 0.45 } }
        let c = AnalyzerWindow.palette.first(where: free) ?? AnalyzerWindow.palette[shots.all.count % AnalyzerWindow.palette.count], hex = { (v: CGFloat) in Int((v * 255).rounded()) }
        let name = n == 0 ? (look.source == "mac" ? "This Mac" : "Master") : engine.tracks.all.first { $0.number == n }?.info.name ?? "Track"
        guard let one = shots.add(name, hex(c.redComponent) << 16 | hex(c.greenComponent) << 8 | hex(c.blueComponent), s.curves, s.levels) else { list?.say("The snapshot could not be saved."); return }
        // it looks like the line it comes from
        offsets[one.number] = offsets[n]; smooths[one.number] = n == 0 ? look.smooth : smooths[n]; channels[one.number] = n == 0 ? look.sides : channels[n]
        list?.say("Snapshot kept. Diff in two lines shows what has changed.")
        DispatchQueue.main.async { [weak self] in self?.list?.end() }
    }
    private func act(_ n: Int, _ a: AnalyzerList.Act) {
        switch a {
        case .show:
            if !solo.isEmpty { solo = [] }                            // what is seen is what the fields say
            else if n == 0 { masterOn.toggle() }
            else if hidden.contains(n) { if engine.tracks.on.count >= Tracks.most { list?.say("Up to \(Tracks.most) tracks at once. Switch another one off first.") } else { hidden.remove(n) } }
            else { hidden.insert(n) }
        case .solo: if solo.contains(n) { solo.remove(n) } else { solo.insert(n) }           // afterwards everything is as it was
        case .offset(let d): offsets[n] = max(-24, min(24, (offsets[n] ?? 0) + d))
        case .smooth(let v): if n == 0 { return edit { $0.smooth = v } }; smooths[n] = v
        case .sides(let c): return show(channelMenu(n), c)
        case .diff: list?.say(""); if let i = diff.firstIndex(of: n) { diff.remove(at: i) } else { diff = diff.prefix(1) + [n] }
        case .snap: shoot(n)
        case .remove(let c):
            if n < 0 { return show(shotMenu(n), c) }
            guard let t = engine.tracks.all.first(where: { $0.number == n }) else { return }
            engine.tracks.remove(t.info.id) { [weak self] e in DispatchQueue.main.async { self?.list?.say(e ?? "PlugShelf Track is off \(t.info.name) again.") } }
        }
        pickTracks(); view?.stir()
    }
    /// One more click before a snapshot is gone.
    func shotMenu(_ n: Int) -> NSMenu {
        let m = NSMenu(); m.autoenablesItems = false
        m.addItem(Item("Delete this snapshot") { [weak self] in self?.shots.remove(n); self?.pickTracks(); self?.view?.stir() })
        return m
    }
    /// What the curve of one track, or of the master, 0, shows.
    func channelMenu(_ n: Int) -> NSMenu {
        let m = NSMenu(), now = n == 0 ? look.sides : channels[n] ?? .both; m.autoenablesItems = false
        for s in AnalyzerLook.Sides.allCases {
            if s == .ms { m.addItem(.separator()) }
            m.addItem(Item(s.name, s == now) { [weak self] in guard let self else { return }; if n == 0 { self.edit { $0.sides = s } } else { self.channels[n] = s; self.pickTracks(); self.view?.stir() } })
        }
        return m
    }
    private func sidesAll(_ s: AnalyzerLook.Sides) { for k in channels.keys { channels[k] = s }; edit { $0.sides = s }; pickTracks(); view?.stir() }
    private func pulse() {
        guard let list, let view, !list.isHidden else { return }
        let all = engine.tracks.all
        list.levels { n in n == 0 ? engine.levels : all.first { $0.number == n && engine.tracks.on.contains(n) }?.strand.levels }
        let hz = { (f: Double) in f < 1000 ? "\(Int(f.rounded()))" : String(format: "%.1fk", f / 1000) }, o = view.hides, name = { (k: Int) in view.layers.indices.contains(k) ? String(view.layers[k].name.prefix(16)) : "" }
        if !diff.isEmpty {
            let c = view.compared
            return list.idle(c.count == 2 ? "\(c[0]) minus \(c[1]), on average since Clear" : diff.count == 1 ? "Now choose Diff in a second line, or a curve under Compare…" : "One of the two has not been measured yet", false)
        }
        let silent = engine.tracks.silent, heard = view.layers.filter { silent[$0.number] == nil }.count
        list.idle(all.isEmpty ? "Add kick and bass to see where one hides the other" : heard > 1 && view.averages ? (o.isEmpty ? "No track hides another" : "Hidden  " + o.map { "\(name($0.who)) by \(name($0.by)) \(hz($0.from))–\(hz($0.to)) Hz" }.joined(separator: "  ·  ")) : "", !o.isEmpty)
    }
    /// "+ Track": the tracks of the set, or first the small plugin that hears them.
    private func choose(_ c: Chip) {
        let p = Tracks.plugin, have = p.here
        guard have.installed else {
            let m = NSMenu(); m.autoenablesItems = false
            for s in ["To hear a single track, PlugShelf puts a small plugin of its own at the end of it.", "The sound goes through unchanged. It is needed once, then Live has to be restarted."] { let i = NSMenuItem(title: s, action: nil, keyEquivalent: ""); i.isEnabled = false; m.addItem(i) }
            m.addItem(.separator())
            m.addItem(Item("Install PlugShelf Track") { [weak self] in self?.list?.say(p.install()["msg"] as? String ?? "") })
            return show(m, c)
        }
        if !have.current { _ = p.install() }
        list?.say("Asking Live for its tracks …")
        engine.tracks.list { [weak self] l, why in DispatchQueue.main.async {
            guard let self else { return }
            guard let l else { self.list?.say(why); return }
            self.list?.say("")
            let there = Set(self.engine.tracks.all.map(\.info.id)), m = NSMenu(); m.autoenablesItems = false
            if l.isEmpty { m.addItem(Item("This set has no track with sound") {}) }
            for t in l {
                let i = Item(t.name, there.contains(t.id)) { [weak self] in self?.add(t) }
                i.isEnabled = !there.contains(t.id); i.image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { r in NSColor(red: CGFloat(t.color >> 16 & 255) / 255, green: CGFloat(t.color >> 8 & 255) / 255, blue: CGFloat(t.color & 255) / 255, alpha: 1).setFill(); r.fill(); return true }
                m.addItem(i)
            }
            m.addItem(.separator())
            m.addItem(Item("Take PlugShelf Track off all tracks") { [weak self] in self?.engine.tracks.takeOff { ok in DispatchQueue.main.async { self?.list?.say(ok ? "PlugShelf Track is off all tracks." : "Live does not answer") } } })
            self.show(m, c)
        } }
    }
    private func add(_ t: Tracks.Info) {
        list?.say("Putting PlugShelf Track at the end of \(t.name) …")
        engine.tracks.add(t.id) { [weak self] e in DispatchQueue.main.async { self?.list?.say(e ?? "\(t.name) is in the picture.") } }
    }

    // MARK: settings

    private func edit(_ f: (inout AnalyzerLook) -> Void) {
        let old = look; if let c = view?.look.camera { look.camera = c }; f(&look); guard look != old else { return }
        store.set(try? JSONEncoder().encode(look), forKey: "analyzerLook")
        view?.look = look; engine.autoClear = look.autoClear
        if look.detail != old.detail { engine.use(FilterBank.Detail(rawValue: look.detail) ?? .high) }
        if look.reference != old.reference { pickReference() }
        if look.source != old.source && listening { engine.clear(); listen(true) }
        pickTracks(); fit(); refresh()
    }
    private func pickReference() { view?.reference = references.first { $0.name == look.reference }; refresh() }

    private func refresh() {
        guard let view else { return }
        panel?.level = look.onTop ? .floating : .normal
        for c in sides { c.on = c.identifier?.rawValue == look.sides.rawValue && channels.values.allSatisfy { $0 == look.sides } }
        energy.on = look.energy; hold.on = look.hold; pick.on = look.pick; solid.on = look.solid; flat.on = !look.solid; compare.on = view.reference != nil
        let who = look.source == "mac" ? "This Mac" : "Live · Master", waits = look.source == "mac" ? "Play something." : "Press play in Live."
        switch engine.state {
        case .off: status.stringValue = ""; view.note = ""
        case .closed: status.stringValue = "Live is not open"; view.note = "Live is not open. The analyzer connects by itself as soon as it is."
        case .waiting: status.stringValue = who; view.note = "\(waits)\nNothing arrives although it plays? Allow PlugShelf in System Settings › Privacy & Security › Screen & System Audio Recording."
        case .playing: status.stringValue = who; view.note = ""
        case .quiet: status.stringValue = who + " · pause"; view.note = ""
        case .trouble(let t): status.stringValue = "No sound"; view.note = t
        }
        if engine.tracks.playing { view.note = "" }
        // snapshots can be looked at without music
        if [.closed, .waiting].contains(engine.state), !view.stills.isEmpty || !diff.isEmpty { view.note = "" }
    }

    // MARK: menus

    private final class Item: NSMenuItem {
        private var act: (() -> Void)?
        convenience init(_ t: String, _ on: Bool = false, _ act: @escaping () -> Void) { self.init(title: t, action: #selector(go), keyEquivalent: ""); self.act = act; target = self; state = on ? .on : .off }
        @objc private func go() { act?() }
    }
    private func show(_ m: NSMenu?, _ c: NSView) { m?.popUp(positioning: nil, at: NSPoint(x: 0, y: c.isFlipped ? c.bounds.maxY + 4 : -4), in: c) }
    func compareMenu() -> NSMenu {
        let m = NSMenu(); m.autoenablesItems = false
        m.addItem(Item("Nothing", look.reference.isEmpty) { [weak self] in self?.edit { $0.reference = "" } })
        let own = references.filter(\.own), styles = references.filter { !$0.own }
        for (name, l) in [("Your references", own), ("Styles", styles)] where !l.isEmpty {
            m.addItem(.separator()); let h = NSMenuItem(title: name, action: nil, keyEquivalent: ""); h.isEnabled = false; m.addItem(h)
            for r in l { m.addItem(Item(r.name, look.reference == r.name) { [weak self] in self?.edit { $0.reference = r.name } }) }
        }
        return m
    }
    static let parts: [(String, WritableKeyPath<AnalyzerLook, Bool>)] = [("Frequencies", \.plot), ("Stereo by frequency", \.stereo), ("Levels", \.meters), ("Correlation", \.corr), ("Scope", \.scope), ("Polar meter", \.polar), ("Loudness", \.loudness), ("Track list", \.list)]
    func layoutMenu() -> NSMenu {
        let m = NSMenu(); m.autoenablesItems = false
        for (n, k) in AnalyzerWindow.parts { m.addItem(Item(n, look[keyPath: k]) { [weak self] in self?.edit { $0[keyPath: k].toggle() } }) }
        m.addItem(.separator())
        let hint = NSMenuItem(title: "Drag the gaps to change the widths", action: nil, keyEquivalent: ""); hint.isEnabled = false; m.addItem(hint)
        m.addItem(Item("Reset layout") { [weak self] in self?.edit { l in
            let d = AnalyzerLook(); for (_, k) in AnalyzerWindow.parts { l[keyPath: k] = d[keyPath: k] }
            for p in AnalyzerPanes.Pane.allCases { l[keyPath: AnalyzerPanes.key(p)] = d[keyPath: AnalyzerPanes.key(p)] }; l.low = d.low
        } })
        return m
    }
    private func smoothAll(_ v: Double) { for k in smooths.keys { smooths[k] = v }; pickTracks(); view?.stir() }
    func moreMenu() -> NSMenu {
        let m = NSMenu(), l = look
        // what a narrow window has no room for
        for (c, k) in [(energy, \.energy), (hold, \.hold)] as [(Chip?, WritableKeyPath<AnalyzerLook, Bool>)] { if let c, c.isHidden { m.addItem(Item(c.title, l[keyPath: k]) { [weak self] in self?.edit { $0[keyPath: k].toggle() } }) } }
        if !m.items.isEmpty { m.addItem(.separator()) }
        func group<T: Equatable>(_ name: String, _ now: T, _ all: [(String, T)], also: ((T) -> Void)? = nil, _ set: @escaping (inout AnalyzerLook, T) -> Void) {
            let i = NSMenuItem(title: name, action: nil, keyEquivalent: ""), s = NSMenu()
            for (n, v) in all { s.addItem(Item(n, v == now) { [weak self] in self?.edit { set(&$0, v) }; also?(v) }) }
            i.submenu = s; m.addItem(i)
        }
        group("Resolution", l.detail, [("Fast – 1/12 octave", "fast"), ("High – 1/24 octave", "high"), ("Ultra – 1/48 octave, the bass reacts slower", "ultra")]) { $0.detail = $1 }
        // for all curves at once, also where the list has no room for it
        let wide: [(String, Double)] = [("Off", 0), ("1/12 octave", 1.0 / 12), ("1/6 octave", 1.0 / 6), ("1/3 octave", 1.0 / 3), ("2/3 octave", 2.0 / 3), ("1 octave", 1)]
        group("Smoothing of all curves", l.smooth, wide, also: { [weak self] v in self?.smoothAll(v) }) { $0.smooth = $1 }
        group("Slope", l.slope, [("Pink noise is flat", 0), ("Music is about flat", 1.5), ("White noise is flat", -3)]) { $0.slope = $1 }
        group("Fall", l.fall, [("Fast", 0.07), ("Medium", 0.15), ("Slow", 0.4)]) { $0.fall = $1 }
        group("Range", l.range, [("60 dB", 60), ("80 dB", 80), ("100 dB", 100)]) { $0.range = $1 }
        group("Loudness target", l.target, [("None", 0), ("−8 LUFS", -8), ("−9 LUFS", -9), ("−11 LUFS", -11), ("−14 LUFS", -14), ("−16 LUFS", -16), ("−23 LUFS (EBU R 128)", -23)]) { $0.target = $1 }
        group("Loudness scale", l.loudScale, [("Fits the music", "fit"), ("Close to the target, 18 LU", "near"), ("Whole, 0 to −60", "whole")]) { $0.loudScale = $1 }
        group("Colours", l.rainbow, [("Rainbow", true), ("Orange", false)]) { $0.rainbow = $1 }
        m.addItem(.separator())
        group("Mark peaks", l.peaks ? l.peaksNow ? "now" : "average" : "off", [("Now, on the moving curve", "now"), ("On average", "average"), ("Off", "off")]) { $0.peaks = $1 != "off"; if $1 != "off" { $0.peaksNow = $1 == "now" } }
        if let v = view, !v.pins.isEmpty { m.addItem(Item(v.pins.count == 1 ? "Remove your mark" : "Remove your \(v.pins.count) marks") { [weak self] in self?.view?.unpin() }) }
        else { let hint = NSMenuItem(title: "Click a peak or a dip to mark it", action: nil, keyEquivalent: ""); hint.isEnabled = false; m.addItem(hint) }
        m.addItem(Item("Whole range (double-click)") { [weak self] in self?.view?.whole() })
        m.addItem(.separator())
        group("Listen to", l.source, [("Live’s master", "live"), ("Everything this Mac plays", "mac")]) { $0.source = $1 }
        m.addItem(isOpen ? Item("Back into PlugShelf") { [weak self] in self?.close() } : Item("Own window") { [weak self] in self?.open() })
        m.addItem(Item("Keep listening in other tabs", always) { [weak self] in guard let self else { return }; self.set(always: !self.always) })
        m.addItem(Item("Clear when playback starts", l.autoClear) { [weak self] in self?.edit { $0.autoClear.toggle() } })
        if isOpen { m.addItem(Item("Keep on top", l.onTop) { [weak self] in self?.edit { $0.onTop.toggle() } }) }
        return m
    }
}
