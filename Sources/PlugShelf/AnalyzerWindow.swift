import AppKit
import Metal

/// The analyzer with its buttons. It lies in the Analysis tab, at the place the page keeps free for it, or in a window of its own that
/// floats over Live without taking the keyboard from it, so the space bar still plays.
/// It listens after Start until Stop; with "Always on" by itself as long as PlugShelf runs.
final class AnalyzerWindow: NSObject, NSWindowDelegate {
    private final class Panel: NSPanel { override var canBecomeKey: Bool { true } }
    /// A flat button like Live's: lit orange when it is on.
    final class Chip: NSButton {
        var on = false { didSet { needsDisplay = true } }
        var strong = false { didSet { needsDisplay = true } }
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
            let orange = NSColor(red: 1, green: 0.682, blue: 0.329, alpha: 1), full = strong || on
            (full ? orange : NSColor(white: over ? 0.24 : 0.17, alpha: 1)).setFill(); bounds.fill()
            let a = NSAttributedString(string: title, attributes: [.font: font!, .foregroundColor: full ? NSColor(white: 0.05, alpha: 1) : NSColor(white: isEnabled ? 0.82 : 0.4, alpha: 1)]), z = a.size()
            a.draw(at: NSPoint(x: (bounds.width - z.width) / 2, y: (bounds.height - z.height) / 2))
        }
    }

    private let engine = Analyzer(), store: UserDefaults
    private var panel: Panel?, box: NSView?, view: AnalyzerView?, bar = NSStackView(), left: NSLayoutConstraint?, spot: CGRect?, listening = false, look: AnalyzerLook, always: Bool
    private var references: [AnalyzerReference] = [], snapshot: AnalyzerReference?
    private var start: Chip!, alwaysChip: Chip!, sides: [Chip] = [], energy: Chip!, hold: Chip!, compare: Chip!, freeze: Chip!, window: Chip!, status = NSTextField(labelWithString: "")
    /// The page; the analyzer lies on top of it.
    weak var host: NSView?
    /// Told to the page: opened, closed, always on or not.
    var changed: (([String: Any]) -> Void)?

    init(store: UserDefaults = .standard) {
        self.store = store
        look = store.data(forKey: "analyzerLook").flatMap { try? JSONDecoder().decode(AnalyzerLook.self, from: $0) } ?? AnalyzerLook()
        always = store.bool(forKey: "analyzerAlways")
        super.init()
        // behind something else nothing has to be drawn; measuring goes on
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] n in
            guard let v = self?.view, let w = v.window, w === n.object as? NSWindow else { return }
            if w.occlusionState.contains(.visible) { v.stir() } else { v.isPaused = true }
        }
        engine.changed = { [weak self] in DispatchQueue.main.async { self?.refresh(); self?.view?.stir() } }
    }
    var state: [String: Any] { ["open": isOpen, "always": always, "able": MTLCreateSystemDefaultDevice() != nil, "listening": listening] }

    var isOpen: Bool { panel?.isVisible ?? false }
    func atStart() {
        guard always else { return }
        listen(true)
        if store.bool(forKey: "analyzerOpen") { open() }
    }
    /// Into a window of its own.
    func open() {
        guard let box = make() else { return }
        let p = panel ?? makePanel(); panel = p
        if p.contentView !== box { box.removeFromSuperview(); p.contentView = box; left?.constant = 32 }
        p.orderFrontRegardless(); store.set(true, forKey: "analyzerOpen")
        refresh(); fit(); view?.stir(); changed?(state)
    }
    /// Back into the tab. The window is only put away: closing it would stop the drawing of a view in it for good.
    func close() {
        guard isOpen, let panel else { return }
        box?.removeFromSuperview(); panel.contentView = NSView(); panel.orderOut(nil)
        store.set(false, forKey: "analyzerOpen")
        place(spot); refresh(); changed?(state)
    }
    /// Where the page keeps room for it, from the top left; nil while another tab is open.
    func place(_ r: CGRect?) {
        spot = r
        guard !isOpen, let host else { return }
        guard let r, let box = make() else { box?.removeFromSuperview(); return }
        box.autoresizingMask = []; box.translatesAutoresizingMaskIntoConstraints = true; left?.constant = 6
        if box.superview !== host { host.addSubview(box) }
        box.frame = host.isFlipped ? r : CGRect(x: r.minX, y: host.bounds.height - r.maxY, width: r.width, height: r.height)
        refresh(); fit(); view?.stir()
    }
    func set(always on: Bool) {
        always = on; store.set(on, forKey: "analyzerAlways")
        if on && !listening { listen(true) } else { refresh() }
        changed?(state)
    }
    func use(_ l: [AnalyzerReference]) { references = l; pickReference() }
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
    private func make() -> NSView? {
        if let box { return box }
        guard let painter = AnalyzerRenderer() else { return nil }
        let v = AnalyzerView(engine, painter), box = NSView(frame: NSRect(x: 0, y: 0, width: 1060, height: 470)); v.look = look
        box.wantsLayer = true; box.layer?.backgroundColor = NSColor(red: 0.106, green: 0.106, blue: 0.106, alpha: 1).cgColor

        start = Chip("Start", "Listens to what Live’s master plays. The sound itself does not change.") { [weak self] _ in guard let self else { return }; self.listen(!self.listening) }
        alwaysChip = Chip("Always on", "Listens by itself as long as PlugShelf runs, whichever tab is open") { [weak self] _ in guard let self else { return }; self.set(always: !self.always) }
        sides = [(AnalyzerLook.Sides.both, "Stereo", "Left and right together"), (.ms, "M/S", "Middle orange, sides blue"), (.lr, "L/R", "Left orange, right blue")].map { s, n, t in
            let c = Chip(n, t) { [weak self] _ in self?.edit { $0.sides = s } }; c.identifier = .init(s.rawValue); return c
        }
        energy = Chip("Energy", "Dashed: where the most sound is, averaged since the last Clear") { [weak self] _ in self?.edit { $0.energy.toggle() } }
        hold = Chip("Hold", "Solid: the highest level every frequency has reached since the last Clear") { [weak self] _ in self?.edit { $0.hold.toggle() } }
        compare = Chip("Compare…", "A style, one of your references or a snapshot behind the curves") { [weak self] c in self?.show(self?.compareMenu(), c) }
        let clear = Chip("Clear", "Starts Energy, Hold and the loudness anew") { [weak self] _ in self?.engine.clear(); self?.view?.stir() }
        freeze = Chip("Freeze", "Holds the picture, the measurement goes on") { [weak self] c in guard let v = self?.view else { return }; v.frozen.toggle(); c.on = v.frozen }
        window = Chip("Own window", "Floats over Live, next to everything else. Closed, it is back in this tab.") { [weak self] _ in self?.open() }
        let more = Chip("•••", "Resolution, slope, range and what is shown") { [weak self] c in self?.show(self?.moreMenu(), c) }
        status.font = .systemFont(ofSize: 11); status.textColor = NSColor(white: 0.55, alpha: 1); status.lineBreakMode = .byTruncatingTail; status.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal); gap.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        bar = NSStackView(views: [start, alwaysChip] + sides + [energy, hold, compare, clear, freeze, gap, status, window, more])
        bar.spacing = 4; bar.orientation = .horizontal; bar.alignment = .centerY
        for c in [start!, energy!, compare!] { bar.setCustomSpacing(4, after: c) }
        bar.setCustomSpacing(12, after: alwaysChip); bar.setCustomSpacing(12, after: sides[2]); bar.setCustomSpacing(12, after: compare); bar.setCustomSpacing(8, after: status)
        for s in [v, bar] as [NSView] { s.translatesAutoresizingMaskIntoConstraints = false; box.addSubview(s) }
        let lead = bar.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 32); left = lead
        NSLayoutConstraint.activate([lead, bar.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -6), bar.topAnchor.constraint(equalTo: box.topAnchor, constant: 3), bar.heightAnchor.constraint(equalToConstant: 24),
                                     v.leadingAnchor.constraint(equalTo: box.leadingAnchor), v.trailingAnchor.constraint(equalTo: box.trailingAnchor), v.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: -1), v.bottomAnchor.constraint(equalTo: box.bottomAnchor)])
        self.box = box; view = v
        engine.use(FilterBank.Detail(rawValue: look.detail) ?? .high); engine.autoClear = look.autoClear
        pickReference()
        return box
    }
    /// A small window keeps what matters most; the rest stays in the menu.
    private func fit() {
        guard let w = box?.frame.width else { return }
        let parts: [(NSView, CGFloat)] = [(status, 980), (freeze, 640), (alwaysChip, 740)] + sides.map { ($0, 560) }
        for (v, least) in parts { v.isHidden = w < least }
        window.isHidden = isOpen || w < 840
    }
    private func edit(_ f: (inout AnalyzerLook) -> Void) {
        let old = look; f(&look); guard look != old else { return }
        store.set(try? JSONEncoder().encode(look), forKey: "analyzerLook")
        view?.look = look; engine.autoClear = look.autoClear
        if look.detail != old.detail { engine.use(FilterBank.Detail(rawValue: look.detail) ?? .high) }
        if look.reference != old.reference { pickReference() }
        if look.source != old.source && listening { engine.clear(); listen(true) }
        refresh()
    }
    private func pickReference() { view?.reference = look.reference == "*snapshot" ? snapshot : references.first { $0.name == look.reference }; refresh() }

    private func refresh() {
        guard let view else { return }
        panel?.level = look.onTop ? .floating : .normal
        start.title = listening ? "Stop" : "Start"; start.strong = !listening; start.invalidateIntrinsicContentSize(); alwaysChip.on = always
        for c in sides { c.on = c.identifier?.rawValue == look.sides.rawValue }
        energy.on = look.energy; hold.on = look.hold; compare.on = view.reference != nil
        let who = look.source == "mac" ? "This Mac" : "Live · Master", waits = look.source == "mac" ? "Play something." : "Press play in Live."
        switch engine.state {
        case .off: status.stringValue = ""; view.note = "Start listens to what Live’s master plays."
        case .closed: status.stringValue = "Live is not open"; view.note = "Live is not open. The analyzer connects by itself as soon as it is."
        case .waiting: status.stringValue = who; view.note = "\(waits)\nNothing arrives although it plays? Allow PlugShelf in System Settings › Privacy & Security › Screen & System Audio Recording."
        case .playing: status.stringValue = who; view.note = ""
        case .quiet: status.stringValue = who + " · pause"; view.note = ""
        case .trouble(let t): status.stringValue = "No sound"; view.note = t
        }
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
        m.addItem(.separator())
        if snapshot != nil { m.addItem(Item("Snapshot", look.reference == "*snapshot") { [weak self] in self?.edit { $0.reference = "*snapshot" } }) }
        let take = Item("Take a snapshot of Energy") { [weak self] in guard let self, let s = self.view?.snapshot else { return }; self.snapshot = s; if self.look.reference == "*snapshot" { self.pickReference() } else { self.edit { $0.reference = "*snapshot" } } }
        take.isEnabled = view?.snapshot != nil; m.addItem(take)
        return m
    }
    func moreMenu() -> NSMenu {
        let m = NSMenu(), l = look
        func group<T: Equatable>(_ name: String, _ now: T, _ all: [(String, T)], _ set: @escaping (inout AnalyzerLook, T) -> Void) {
            let i = NSMenuItem(title: name, action: nil, keyEquivalent: ""), s = NSMenu()
            for (n, v) in all { s.addItem(Item(n, v == now) { [weak self] in self?.edit { set(&$0, v) } }) }
            i.submenu = s; m.addItem(i)
        }
        group("Resolution", l.detail, [("Fast – 1/12 octave", "fast"), ("High – 1/24 octave", "high"), ("Ultra – 1/48 octave, the bass reacts slower", "ultra")]) { $0.detail = $1 }
        group("Smoothing", l.smooth, [("Off", 0), ("1/12 octave", 1 / 12.0), ("1/6 octave", 1 / 6.0), ("1/3 octave", 1 / 3.0)]) { $0.smooth = $1 }
        group("Slope", l.slope, [("Pink noise is flat", 0), ("Music is about flat", 1.5), ("White noise is flat", -3)]) { $0.slope = $1 }
        group("Fall", l.fall, [("Fast", 0.07), ("Medium", 0.15), ("Slow", 0.4)]) { $0.fall = $1 }
        group("Range", l.range, [("60 dB", 60), ("80 dB", 80), ("100 dB", 100)]) { $0.range = $1 }
        group("Colours", l.rainbow, [("Rainbow", true), ("Orange", false)]) { $0.rainbow = $1 }
        m.addItem(.separator())
        for (n, k) in [("Show peaks", \AnalyzerLook.peaks), ("Show stereo by frequency", \.stereo), ("Show levels", \.meters), ("Show scope", \.scope)] { m.addItem(Item(n, l[keyPath: k]) { [weak self] in self?.edit { $0[keyPath: k].toggle() } }) }
        m.addItem(Item("Whole range (double-click)") { [weak self] in self?.view?.whole() })
        m.addItem(.separator())
        group("Listen to", l.source, [("Live’s master", "live"), ("Everything this Mac plays", "mac")]) { $0.source = $1 }
        m.addItem(isOpen ? Item("Back into PlugShelf") { [weak self] in self?.close() } : Item("Own window") { [weak self] in self?.open() })
        m.addItem(Item("Always on", always) { [weak self] in guard let self else { return }; self.set(always: !self.always) })
        m.addItem(Item("Clear when playback starts", l.autoClear) { [weak self] in self?.edit { $0.autoClear.toggle() } })
        if isOpen { m.addItem(Item("Keep on top", l.onTop) { [weak self] in self?.edit { $0.onTop.toggle() } }) }
        return m
    }
}
