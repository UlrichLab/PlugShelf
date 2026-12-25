import AppKit
import Carbon.HIToolbox

/// A keyboard shortcut that works in every app. Carbon's hot keys need no permission from the user, and only this one combination reaches PlugShelf.
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let fire: () -> Void
    private static let tag: OSType = 0x504C5348        // PLSH

    /// Key names as the page reports them (KeyboardEvent.code).
    static let codes: [String: Int] = {
        var m: [String: Int] = ["Space": kVK_Space, "Minus": kVK_ANSI_Minus, "Equal": kVK_ANSI_Equal, "Comma": kVK_ANSI_Comma, "Period": kVK_ANSI_Period, "Slash": kVK_ANSI_Slash,
                                "Semicolon": kVK_ANSI_Semicolon, "Quote": kVK_ANSI_Quote, "BracketLeft": kVK_ANSI_LeftBracket, "BracketRight": kVK_ANSI_RightBracket, "Backslash": kVK_ANSI_Backslash,
                                "Backquote": kVK_ANSI_Grave, "IntlBackslash": kVK_ISO_Section]
        for (l, k) in zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ", [kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M,
                                                         kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z]) { m["Key\(l)"] = k }
        for (i, k) in [kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9].enumerated() { m["Digit\(i)"] = k }
        for (i, k) in [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19].enumerated() { m["F\(i + 1)"] = k }
        return m
    }()
    static let mods: [(name: String, flag: Int, sign: String)] = [("ctrl", controlKey, "⌃"), ("alt", optionKey, "⌥"), ("shift", shiftKey, "⇧"), ("cmd", cmdKey, "⌘")]

    /// A key on its own (or with Shift) would be missing while typing in every app; only F-keys may stand alone.
    static func allowed(code: String, mods: [String]) -> Bool {
        codes[code] != nil && (mods.contains { ["ctrl", "alt", "cmd"].contains($0) } || code.range(of: #"^F\d+$"#, options: .regularExpression) != nil)
    }

    private let id: UInt32
    init(id: UInt32 = 1, fire: @escaping () -> Void) { self.id = id; self.fire = fire }

    func set(code: String, mods: [String]) -> Bool {
        clear()
        guard HotKey.allowed(code: code, mods: mods), let key = HotKey.codes[code] else { return false }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, event, me in
                var id = EventHotKeyID()
                guard let me, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == HotKey.tag else { return OSStatus(eventNotHandledErr) }
                let key = Unmanaged<HotKey>.fromOpaque(me).takeUnretainedValue()
                guard key.id == id.id else { return OSStatus(eventNotHandledErr) }
                key.fire()
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let flags = HotKey.mods.filter { mods.contains($0.name) }.reduce(0) { $0 | $1.flag }
        return RegisterEventHotKey(UInt32(key), UInt32(flags), EventHotKeyID(signature: HotKey.tag, id: id), GetEventDispatcherTarget(), 0, &ref) == noErr
    }
    func clear() { if let ref { UnregisterEventHotKey(ref) }; ref = nil }
    deinit { clear(); if let handler { RemoveEventHandler(handler) } }

    /// "⌃⌥P", with the letter this keyboard has on that key.
    static func label(code: String, mods: [String]) -> String {
        let signs = HotKey.mods.filter { mods.contains($0.name) }.map(\.sign).joined()
        if code == "Space" { return signs + "Space" }
        guard let key = codes[code], !code.hasPrefix("F") || code.count > 3 || Int(code.dropFirst()) == nil else { return signs + code }
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(), let p = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return signs + code.replacingOccurrences(of: "Key", with: "") }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        var dead: UInt32 = 0, n = 0, chars = [UniChar](repeating: 0, count: 4)
        let ok = data.withUnsafeBytes { UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &n, &chars) }
        return signs + (ok == noErr && n > 0 ? String(utf16CodeUnits: chars, count: n).uppercased() : code.replacingOccurrences(of: "Key", with: ""))
    }
}

/// The search strip over Live: type, press Return, and the plugin or chain is on the selected track. Live stays the active app.
/// What fits and how it is loaded is decided by the page, so favourites, usage and replacements are the same as in the window.
final class Strip: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    struct Hit: Equatable { var id: String, title: String, sub: String, tag: String }

    /// Asks the page: a function's name, one text, the answer as an object (nil: the page is not ready).
    var ask: (String, String, @escaping (Any?) -> Void) -> Void = { _, _, done in done(nil) }
    /// Builds and loads a rack from what the page prepared; reports progress and, at the end, (ok, message).
    var build: ([String: Any], @escaping (String) -> Void, @escaping (Bool, String) -> Void) -> Void = { _, _, done in done(false, "") }

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }
    private final class Row: NSTableRowView {
        override func drawSelection(in dirtyRect: NSRect) {
            NSColor(red: 1, green: 0.682, blue: 0.329, alpha: 0.24).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 1), xRadius: 7, yRadius: 7).fill()
        }
        override var isEmphasized: Bool { get { true } set {} }
    }

    static let width: CGFloat = 620, head: CGFloat = 54, rowHeight: CGFloat = 42, foot: CGFloat = 28, most = 8
    static let hint = "↩ load on the selected track    ⇧↩ load and keep open    esc close"
    let field = NSTextField(), table = NSTableView(), note = NSTextField(labelWithString: Strip.hint)
    private(set) var hits: [Hit] = []
    private(set) var busy = false
    private var turn = 0, waiting: Bool?, asking = false, wasHidden = false
    private lazy var panel: NSPanel = make()
    var isOpen: Bool { panel.isVisible }
    var content: NSView { panel.contentView! }

    func toggle() { isOpen ? close() : open() }

    func open() {
        wasHidden = NSApp.isHidden
        if wasHidden { NSApp.unhideWithoutActivation() }
        let mouse = NSEvent.mouseLocation
        let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
        field.stringValue = ""; hits = []; waiting = nil
        say(Strip.hint)
        table.reloadData()
        fit(top: NSPoint(x: screen.midX - Strip.width / 2, y: screen.maxY - screen.height * 0.2))
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        search()
    }
    func close() {
        turn += 1; waiting = nil
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        if wasHidden { NSApp.hide(nil) }
    }
    func windowDidResignKey(_ n: Notification) { if !busy { close() } }

    // MARK: search

    func controlTextDidChange(_ n: Notification) { search() }
    private func search() {
        turn += 1
        let mine = turn
        if !busy { say(Strip.hint) }
        // Return pressed before the answer is there belongs to what was typed, not to the old list
        hits = []; asking = true
        ask("stripSearch", field.stringValue) { [weak self] r in
            guard let self, mine == self.turn else { return }
            self.asking = false
            let keep = self.waiting; self.waiting = nil
            guard let l = r as? [[String: Any]] else { self.say("PlugShelf is still starting – try again in a moment.", bad: true); return }
            self.hits = l.prefix(Strip.most).compactMap { h in
                guard let id = h["id"] as? String, let t = h["title"] as? String else { return nil }
                return Hit(id: id, title: t, sub: h["sub"] as? String ?? "", tag: h["tag"] as? String ?? "")
            }
            self.table.reloadData()
            if !self.hits.isEmpty { self.select(0) } else if !self.field.stringValue.isEmpty { self.say("Nothing found. Setup in PlugShelf decides what is offered here.") }
            self.fit()
            if let keep { self.go(keep: keep) }
        }
    }

    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        switch s {
        case #selector(NSResponder.moveDown(_:)): select(table.selectedRow + 1)
        case #selector(NSResponder.moveUp(_:)): select(table.selectedRow - 1)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            go(keep: NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false)
        case #selector(NSResponder.cancelOperation(_:)): close()
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): break
        default: return false
        }
        return true
    }
    private func select(_ i: Int) {
        guard !hits.isEmpty else { return }
        let k = max(0, min(hits.count - 1, i))
        table.selectRowIndexes([k], byExtendingSelection: false)
        table.scrollRowToVisible(k)
    }

    // MARK: loading

    @objc private func clicked() { if table.clickedRow >= 0 { select(table.clickedRow); go(keep: false) } }

    func go(keep: Bool) {
        guard !busy else { return }
        guard hits.indices.contains(table.selectedRow) else { if asking { waiting = keep }; return }
        let hit = hits[table.selectedRow]
        busy = true
        say("Loading \(hit.title)…")
        ask("stripGo", hit.id) { [weak self] r in
            guard let self else { return }
            let o = r as? [String: Any] ?? [:]
            if let rack = o["rack"] as? [String: Any] {
                self.build(rack, { [weak self] in self?.say($0) }, { [weak self] ok, msg in self?.finished(ok, msg, keep) })
            } else { self.finished(o["ok"] as? Bool ?? false, o["msg"] as? String ?? "PlugShelf does not answer.", keep) }
        }
    }
    private func finished(_ ok: Bool, _ msg: String, _ keep: Bool) {
        busy = false
        say(msg.isEmpty ? (ok ? "Loaded" : "Loading failed") : msg, bad: !ok, good: ok)
        guard panel.isVisible else { return }
        if !panel.isKeyWindow { return close() }
        if ok && !keep { let t = turn; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in if self?.turn == t, self?.busy == false { self?.close() } } } else { field.selectText(nil) }
    }
    private func say(_ s: String, bad: Bool = false, good: Bool = false) {
        note.stringValue = s
        note.toolTip = s
        note.textColor = bad ? NSColor(red: 1, green: 0.47, blue: 0.42, alpha: 1) : good ? NSColor(red: 0.42, green: 0.86, blue: 0.56, alpha: 1) : NSColor(white: 0.56, alpha: 1)
    }

    // MARK: look

    private func fit(top: NSPoint? = nil) {
        let h = Strip.head + (hits.isEmpty ? 0 : CGFloat(hits.count) * Strip.rowHeight + 8) + Strip.foot
        let t = top ?? NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        panel.setFrame(NSRect(x: t.x, y: t.y - h, width: Strip.width, height: h), display: true)
    }

    private func make() -> NSPanel {
        let p = Panel(contentRect: NSRect(x: 0, y: 0, width: Strip.width, height: Strip.head + Strip.foot), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.appearance = NSAppearance(named: .darkAqua)
        p.title = "PlugShelf search"
        p.delegate = self

        let back = NSView()
        back.wantsLayer = true
        back.layer?.backgroundColor = NSColor(red: 0.106, green: 0.106, blue: 0.106, alpha: 0.985).cgColor
        back.layer?.cornerRadius = 13
        back.layer?.borderWidth = 1
        back.layer?.borderColor = NSColor(white: 1, alpha: 0.14).cgColor
        p.contentView = back

        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = .systemFont(ofSize: 20)
        field.textColor = NSColor(white: 0.95, alpha: 1)
        field.placeholderString = "Plugin, maker, or the sound you want"
        field.delegate = self
        field.setAccessibilityLabel("Search plugins and chains")
        table.headerView = nil
        table.backgroundColor = .clear
        table.rowHeight = Strip.rowHeight
        table.intercellSpacing = .zero
        table.style = .plain
        table.refusesFirstResponder = true
        table.addTableColumn(NSTableColumn(identifier: .init("hit")))
        table.dataSource = self; table.delegate = self
        table.target = self; table.action = #selector(clicked)
        table.setAccessibilityLabel("Results")
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.verticalScrollElasticity = .none
        note.font = .systemFont(ofSize: 11)
        note.lineBreakMode = .byTruncatingTail
        note.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for v in [field, scroll, note] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; back.addSubview(v) }
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: back.leadingAnchor, constant: 18), field.trailingAnchor.constraint(equalTo: back.trailingAnchor, constant: -18),
            field.centerYAnchor.constraint(equalTo: back.topAnchor, constant: Strip.head / 2),
            scroll.topAnchor.constraint(equalTo: back.topAnchor, constant: Strip.head), scroll.leadingAnchor.constraint(equalTo: back.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: back.bottomAnchor, constant: -Strip.foot),
            note.leadingAnchor.constraint(equalTo: back.leadingAnchor, constant: 18), note.trailingAnchor.constraint(equalTo: back.trailingAnchor, constant: -18),
            note.centerYAnchor.constraint(equalTo: back.bottomAnchor, constant: -Strip.foot / 2 - 1)])
        return p
    }

    func numberOfRows(in t: NSTableView) -> Int { hits.count }
    func tableView(_ t: NSTableView, rowViewForRow r: Int) -> NSTableRowView? { Row() }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row r: Int) -> NSView? {
        guard hits.indices.contains(r) else { return nil }
        let h = hits[r], v = NSTableCellView()
        let title = NSTextField(labelWithString: h.title), sub = NSTextField(labelWithString: h.sub), tag = NSTextField(labelWithString: h.tag)
        title.font = .systemFont(ofSize: 13, weight: .semibold); title.textColor = NSColor(white: 0.95, alpha: 1)
        sub.font = .systemFont(ofSize: 11); sub.textColor = NSColor(white: 0.6, alpha: 1)
        tag.font = .systemFont(ofSize: 10.5, weight: .medium); tag.textColor = h.tag == "Chain" ? NSColor(red: 1, green: 0.682, blue: 0.329, alpha: 1) : NSColor(white: 0.5, alpha: 1)
        for x in [title, sub] { x.lineBreakMode = .byTruncatingTail; x.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
        for x in [title, sub, tag] { x.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(x) }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 18), title.topAnchor.constraint(equalTo: v.topAnchor, constant: 5), title.trailingAnchor.constraint(lessThanOrEqualTo: tag.leadingAnchor, constant: -10),
            sub.leadingAnchor.constraint(equalTo: title.leadingAnchor), sub.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 1), sub.trailingAnchor.constraint(lessThanOrEqualTo: tag.leadingAnchor, constant: -10),
            tag.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -18), tag.centerYAnchor.constraint(equalTo: v.centerYAnchor)])
        return v
    }
}
