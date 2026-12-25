import AppKit

/// The window that leads to the Accessibility switch. macOS shows its own question only once and then stays silent, so PlugShelf explains
/// it itself: when it starts, when the view over Live needs it, and until the switch is on. The switch is the user's.
final class TrustGuide: NSObject, NSWindowDelegate {
    static let shared = TrustGuide()
    private static let later = "trustLater"
    private var panel: NSPanel?, timer: Timer?, asked = false
    /// Since macOS 27.3 an app can ask for one other app only, and macOS shows its question for that one.
    private static var onlyLive: Bool { Dock.target != nil }
    private let head = NSTextField(labelWithString: ""), text = NSTextField(wrappingLabelWithString: ""), hint = NSTextField(wrappingLabelWithString: "")
    private let go = NSButton(title: "Allow…", target: nil, action: nil), no = NSButton(title: "Not now", target: nil, action: nil)

    /// Whether the start has to show it: not when it is allowed, and only once for each version after "Not now".
    static func due(trusted: Bool, version: String, waved: String?) -> Bool { !trusted && waved != version }

    func atStart() {
        guard Self.due(trusted: Dock.trusted, version: Updater.current, waved: UserDefaults.standard.string(forKey: Self.later)) else { return }
        show()
    }

    func show() {
        guard !Dock.trusted else { return }
        let p = panel ?? make()
        asked = false
        head.stringValue = Self.onlyLive ? "Allow PlugShelf to see Ableton Live" : "Allow PlugShelf under Accessibility"
        text.stringValue = "Over Live’s browser, PlugShelf has to see how wide and high that browser is. macOS allows this only with your OK.\n\n" + (Self.onlyLive ? "1.  Click “Allow…”.\n2.  Say yes to Ableton Live when macOS asks." : "1.  Click “Allow…”.\n2.  Switch PlugShelf on in the list.")
        hint.stringValue = "PlugShelf uses it only for the place of Live’s window and browser. Everything else works without it."
        go.title = "Allow…"; go.isHidden = false; no.isHidden = false
        fit(p)
        if !p.isVisible { p.center() }
        p.orderFrontRegardless()
        timer?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in if Dock.trusted { self?.done() } }
        RunLoop.main.add(t, forMode: .common); timer = t
    }

    @objc private func open() {
        // puts PlugShelf in the list; where macOS asks by itself, the list is only the second way
        Dock.askForTrust()
        guard asked || !Self.onlyLive else {
            asked = true
            text.stringValue = "macOS asks whether PlugShelf may control Ableton Live. Say yes, and this window closes by itself."
            hint.stringValue = "No question from macOS? Click “Open System Settings”."
            go.title = "Open System Settings"
            if let p = panel { fit(p); aside(p) }
            return
        }
        if let u = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
        guard let p = panel else { return }
        head.stringValue = Self.onlyLive ? "Choose Ableton Live for PlugShelf" : "Switch PlugShelf on in the list"
        text.stringValue = (Self.onlyLive ? "Click ⓘ beside PlugShelf in the list, then + and choose Ableton Live. If PlugShelf is missing, add it with + first." : "Privacy & Security → Accessibility → PlugShelf.") + " This window closes by itself as soon as it is on."
        hint.stringValue = "Is it on already and this window stays? Then the entry belongs to an older version: select PlugShelf, remove it with −, and click the button again."
        fit(p)
        aside(p)
    }
    /// Out of the way of what macOS shows.
    private func aside(_ p: NSPanel) {
        if let s = p.screen?.visibleFrame { p.setFrameOrigin(NSPoint(x: s.maxX - p.frame.width - 20, y: s.minY + 20)) }
    }
    @objc private func wave() { UserDefaults.standard.set(Updater.current, forKey: Self.later); close() }
    private func done() {
        timer?.invalidate(); timer = nil
        guard let p = panel else { return }
        head.stringValue = "Done"
        text.stringValue = "PlugShelf now always matches the size of Live’s browser."
        hint.stringValue = ""; go.isHidden = true; no.isHidden = true
        fit(p)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.close() }
    }
    private func close() { timer?.invalidate(); timer = nil; panel?.orderOut(nil) }
    func windowShouldClose(_ sender: NSWindow) -> Bool { wave(); return false }

    private func fit(_ p: NSPanel) {
        hint.isHidden = hint.stringValue.isEmpty
        p.contentView?.layoutSubtreeIfNeeded()
        let h = p.contentView?.fittingSize.height ?? 220
        var f = p.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 420, height: h))
        f.origin = NSPoint(x: p.frame.minX, y: p.frame.maxY - f.height)
        p.setFrame(f, display: true)
    }
    private func make() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 230), styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false; p.level = .floating; p.delegate = self
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.title = "PlugShelf"; p.titleVisibility = .hidden; p.titlebarAppearsTransparent = true; p.isMovableByWindowBackground = true
        p.appearance = NSAppearance(named: .darkAqua)
        p.backgroundColor = NSColor(red: 0.141, green: 0.141, blue: 0.141, alpha: 1)
        let icon = NSImageView(image: NSApp.applicationIconImage)
        head.font = .systemFont(ofSize: 15, weight: .semibold)
        text.font = .systemFont(ofSize: 12.5); text.textColor = NSColor(white: 0.85, alpha: 1)
        hint.font = .systemFont(ofSize: 11); hint.textColor = NSColor(white: 0.6, alpha: 1)
        go.target = self; go.action = #selector(open); go.keyEquivalent = "\r"; go.bezelColor = NSColor(red: 1, green: 0.682, blue: 0.329, alpha: 1)
        no.target = self; no.action = #selector(wave)
        let buttons = NSStackView(views: [no, go]); buttons.spacing = 8
        let words = NSStackView(views: [head, text, hint, buttons])
        words.orientation = .vertical; words.alignment = .leading; words.spacing = 10
        words.setCustomSpacing(14, after: hint)
        let v = NSView()
        for x in [icon, words] as [NSView] { x.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(x) }
        NSLayoutConstraint.activate([
            v.widthAnchor.constraint(equalToConstant: 420),
            icon.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 18), icon.topAnchor.constraint(equalTo: v.topAnchor, constant: 32),
            icon.widthAnchor.constraint(equalToConstant: 48), icon.heightAnchor.constraint(equalToConstant: 48),
            words.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 14), words.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -20),
            words.topAnchor.constraint(equalTo: v.topAnchor, constant: 34), words.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -18),
            text.widthAnchor.constraint(equalTo: words.widthAnchor), hint.widthAnchor.constraint(equalTo: words.widthAnchor),
        ])
        p.contentView = v
        panel = p
        return p
    }
}
