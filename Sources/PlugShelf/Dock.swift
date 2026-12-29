import AppKit
import WebKit

/// PlugShelf over Live's browser: the same page, in a panel without a frame that lies exactly on the browser and goes where it goes.
/// Live has no way to put a page into its own window, so nothing of Live is changed: the panel follows Live's window from outside.
/// Where the browser is, Live tells the accessibility interface (needs the user's permission). Without it the last known place
/// inside Live's window counts, and the edges can be dragged.
final class Dock: NSObject, NSWindowDelegate {
    /// The browser's place inside Live's window: distances from its left, top and bottom edge, and the width.
    struct Place: Codable, Equatable {
        var left: CGFloat = 12, top: CGFloat = 72, bottom: CGFloat = 313, width: CGFloat = 420
        /// Where the panel goes in a window (both with the origin at the top left).
        func frame(in w: CGRect) -> CGRect {
            let wide = min(max(width, Dock.least.width), max(Dock.least.width, w.width - left))
            return CGRect(x: w.minX + left, y: w.minY + top, width: wide, height: max(Dock.least.height, w.height - top - bottom))
        }
        init() {}
        init(_ r: CGRect, in w: CGRect) { left = r.minX - w.minX; top = r.minY - w.minY; bottom = w.maxY - r.maxY; width = r.width }
    }
    enum Seen: Equatable { case away, closed, at(CGRect) }

    static let least = CGSize(width: 260, height: 160)
    /// Live's browser can be narrower than the page can get: then the whole page is drawn smaller, and nothing is cut off.
    static func zoom(_ width: CGFloat) -> CGFloat { min(1, max(0.4, width / least.width)) }
    static let live = "com.ableton.live"

    /// Screen coordinates of the window list (origin at the top left of the first screen) to AppKit's and back.
    static func flip(_ r: CGRect, height: CGFloat) -> CGRect { CGRect(x: r.minX, y: height - r.maxY, width: r.width, height: r.height) }
    /// Another window of Live (its settings, a dialog) in front of the main one and over the panel: then the panel makes way.
    static func covered(_ frame: CGRect, by ahead: [CGRect]) -> Bool {
        ahead.contains { let o = $0.intersection(frame); return !o.isNull && o.width > 60 && o.height > 40 }
    }

    /// Whose window a click at this place goes to; nil when something small lies above all windows there (the Dock, a menu).
    struct Pane { var pid: pid_t, layer: Int, frame: CGRect }
    static func hit(_ at: CGPoint, _ panes: [Pane], me: pid_t, screen: CGSize) -> pid_t? {
        for p in panes where p.pid != me && p.frame.contains(at) {
            if p.layer == 0 { return p.pid }
            if p.layer > 0, p.frame.width < screen.width * 0.9 || p.frame.height < screen.height * 0.9 { return nil }
        }
        return nil
    }

    private final class Panel: NSPanel {
        var typing = false
        // Live keeps the keyboard (space starts and stops it) until a text field of the page is in use
        override var canBecomeKey: Bool { typing }
        override var canBecomeMain: Bool { false }
    }

    private let web: WKWebView, window: NSWindow
    private(set) var on = false
    private(set) var inPanel = false
    private var seen = Seen.away, place: Place, following = false, dragging = false
    private var timer: Timer?, looking = false, fastUntil = Date.distantPast
    private lazy var panel: Panel = make()
    private lazy var back: Panel = makeBack()
    /// Live's own browser is wanted for a moment: the panel is gone, a small button on the browser brings it back.
    private(set) var aside = false
    private let eye = Eye()
    /// Until then the panel is not brought back: Live stays in front for a moment after PlugShelf's window was asked for.
    private var rest = Date.distantPast
    /// Live has said that something in its window came or went: looked at right away, a few times, because its browser takes a moment to stand.
    private var again = false, heard = Date.distantPast
    /// Another app is in front: the panel is no longer above everything, but lies on Live's window like a part of it, and what covers Live covers it too.
    private var sunk = false, guessed = Date.distantPast, lazy = Date.distantPast
    /// While Live's window is being dragged: a look at its place alone, once per picture on screen.
    private var glide: DispatchSourceTimer?, mouse: Any?, grabbed: (window: CGRect, panel: CGRect)?, lead: Lead?, held: CGWindowID = 0
    /// Tells the page which of the two views it is in.
    var changed: (Bool) -> Void = { _ in }

    init(web: WKWebView, window: NSWindow) {
        self.web = web; self.window = window
        place = UserDefaults.standard.data(forKey: "dockPlace").flatMap { try? JSONDecoder().decode(Place.self, from: $0) } ?? Place()
        super.init()
        eye.told = { [weak self] gone in self?.told(gone) }
        let c = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            c.addObserver(forName: n, object: nil, queue: .main) { [weak self] e in
                if e.name == NSWorkspace.didLaunchApplicationNotification || e.name == NSWorkspace.didTerminateApplicationNotification { Dock.forget() }
                self?.settle(sure: true); self?.look()
            }
        }
    }

    /// Did the mouse take hold of the window where it moves or resizes: its bars at the top, or an edge?
    static func grabs(_ p: CGPoint, _ w: CGRect) -> Bool {
        w.insetBy(dx: -8, dy: -8).contains(p) && (p.y < w.minY + 60 || !w.insetBy(dx: 8, dy: 8).contains(p))
    }
    /// Where the panel belongs once the window has gone from one place to another.
    static func moved(_ panel: CGRect, from a: CGRect, to b: CGRect) -> CGRect {
        CGRect(x: panel.minX + b.minX - a.minX, y: panel.minY + b.minY - a.minY, width: panel.width, height: max(least.height, panel.height + b.height - a.height))
    }

    static var app: NSRunningApplication? {
        let l = lives
        guard l.count > 1 else { return l.first?.app }
        // two versions of Live at once: only one of them has the connection, and plugins would land in that one
        return pick(l.map(\.pid), answering: owner).flatMap { p in l.first { $0.pid == p }?.app }
    }
    /// Every question about another app goes through macOS and back, also the one for its number. So it is asked when an app starts or ends, and else now and then.
    private static var known: [(app: NSRunningApplication, pid: pid_t)] = [], knownAt = Date.distantPast
    private static let lock = NSLock()
    private static var lives: [(app: NSRunningApplication, pid: pid_t)] {
        lock.lock(); defer { lock.unlock() }
        if knownAt.timeIntervalSinceNow < -10 {
            known = NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.hasPrefix(Dock.live) == true ? ($0, $0.processIdentifier) : nil }; knownAt = Date()
        }
        // still there? The kernel answers that by itself
        return known.filter { $0.pid > 0 && (kill($0.pid, 0) == 0 || errno == EPERM) }
    }
    private static func forget() { lock.lock(); knownAt = .distantPast; lock.unlock() }
    /// The Live whose script answers; asked for only while more than one runs.
    private static var owner: pid_t?, ownerAsked = Date.distantPast
    static func pick(_ running: [pid_t], answering: pid_t?) -> pid_t? { running.count > 1 ? running.first { $0 == answering } : running.first }
    private static func findOwner() {
        guard ownerAsked.timeIntervalSinceNow < -2, lives.count > 1 else { return }
        ownerAsked = Date()
        DispatchQueue.global(qos: .userInitiated).async {
            let p = (Ableton.send(["op": "ping"], timeout: 1)["pid"] as? Int).map(pid_t.init)
            DispatchQueue.main.async { owner = p }
        }
    }
    /// May PlugShelf read Live's window? Since macOS 27.3 this can be allowed for Live alone, and more is not needed.
    static var trusted: Bool { check(ask: false) }
    /// The system's key for "this app only" (kAXTrustedCheckOptionTargetBundleIdentifier), looked up so that older tools can build PlugShelf too.
    static let target: String? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "kAXTrustedCheckOptionTargetBundleIdentifier")
        .flatMap { $0.assumingMemoryBound(to: CFString?.self).pointee as String? }
    private static func check(ask: Bool) -> Bool {
        var o: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: ask]
        if let key = target { o[key] = app?.bundleIdentifier ?? live }
        return AXIsProcessTrustedWithOptions(o as CFDictionary)
    }
    /// macOS shows its own question; the switch is the user's.
    static func askForTrust() { _ = check(ask: true) }

    var state: [String: Any] {
        ["ok": true, "on": on, "docked": inPanel, "live": Dock.app != nil, "trusted": Dock.trusted, "browser": seen != .closed, "aside": aside]
    }

    // MARK: switching

    func set(_ want: Bool, front: Bool) {
        on = want
        aside = false; back.orderOut(nil)
        if want {
            start()
            if front { Dock.app?.activate(options: []) }
            look()
        } else {
            timer?.invalidate(); timer = nil
            endGlide(); if let mouse { NSEvent.removeMonitor(mouse) }; mouse = nil
            toWindow()
            if front { NSApp.activate(ignoringOtherApps: true) }
        }
    }
    /// Opened by hand while Live is running: straight over its browser, if that is to be seen. Once; a page loaded anew stays where it is.
    func open() {
        guard !opened else { return }
        opened = true; opening = true
        look()
    }
    private var opened = false, opening = false
    func stepAside(_ yes: Bool) {
        guard on, inPanel else { return }
        aside = yes
        stopTyping()
        if case .at(let r) = seen { place(r) }
    }
    @objc private func comeBack() { stepAside(false) }

    /// The Dock icon or Cmd-Tab: the user wants PlugShelf itself, so it comes as a window; the next visit to Live puts it back.
    func cameForward() {
        guard on, inPanel, NSApp.modalWindow == nil else { return }
        // Live is still in front for a moment: that must not fetch the panel back at once
        rest = Date(timeIntervalSinceNow: 0.6)
        toWindow()
    }

    private func toWindow() {
        if inPanel {
            inPanel = false
            aside = false; back.orderOut(nil)
            stopTyping()
            panel.orderOut(nil)
            panel.contentView = NSView()
            window.contentView = web
            web.pageZoom = 1
            changed(false)
        }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(web)
    }
    private func toPanel() {
        guard !inPanel else { return }
        inPanel = true
        window.orderOut(nil)
        window.contentView = NSView()
        panel.contentView = web
        changed(true)
    }

    /// The page says whether one of its text fields is in use.
    func typing(_ yes: Bool) {
        guard inPanel, yes != panel.typing else { return }
        if yes { panel.typing = true; panel.makeKey(); panel.makeFirstResponder(web) } else { stopTyping() }
    }
    private func stopTyping() {
        let had = panel.isKeyWindow
        panel.typing = false
        // only a window that leaves the screen hands the keyboard back to the app in front
        if had && panel.isVisible { panel.orderOut(nil); if inPanel { bring(panel) } }
    }

    // MARK: above or on Live's window

    private func bring(_ p: Panel) {
        if sunk, let id = eye.lastID { p.order(.above, relativeTo: Int(id)) } else { p.orderFrontRegardless() }
    }
    private func sink(_ yes: Bool) {
        guard yes != sunk else { return }
        sunk = yes
        for p in [panel, back] { p.level = yes ? .normal : .floating }
        let p = aside ? back : panel
        if p.isVisible { bring(p) }
    }
    private var ours: Bool {
        guard let live = Dock.app else { return false }
        return live.isActive || NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier
    }
    private func settle(sure: Bool = false) {
        guard on, inPanel, sure || guessed.timeIntervalSinceNow < -0.3 else { return }
        sink(!ours)
    }
    /// A click says which app comes to the front a moment before it does, so nothing flashes.
    private func guess(_ at: CGPoint) -> Bool {
        guard let live = Dock.app else { return false }
        let l = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w -> Pane? in
            guard let p = w[kCGWindowOwnerPID as String] as? pid_t, let n = w[kCGWindowLayer as String] as? Int, let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
            return Pane(pid: p, layer: n, frame: r)
        }
        guard let p = Dock.hit(at, l, me: ProcessInfo.processInfo.processIdentifier, screen: NSScreen.screens.first?.frame.size ?? .zero) else { return false }
        guessed = Date()
        sink(p != live.processIdentifier)
        return p == live.processIdentifier
    }

    // MARK: following

    private func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.settle()
            // behind another app three looks a second are enough
            if self.sunk { guard self.lazy.timeIntervalSinceNow < -0.3 else { return }; self.lazy = Date() }
            self.look()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // clicks in other apps, without their content; macOS asks for no permission for the mouse
        mouse = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in self?.press() }
    }

    private func press() {
        guard on, inPanel, glide == nil else { return }
        let m = NSEvent.mouseLocation, high = NSScreen.screens.first?.frame.height ?? 0
        let at = CGPoint(x: m.x, y: high - m.y)
        let toLive = guess(at)
        guard toLive || Dock.app?.isActive == true, case .at(let r) = seen, let id = eye.lastID, let w = Eye.bounds(id), Dock.grabs(at, w) else { return }
        grabbed = (w, r); lead = Lead(window: w, mouse: at); held = id
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(deadline: .now(), repeating: 1.0 / Double(max(60, NSScreen.main?.maximumFramesPerSecond ?? 60)), leeway: .microseconds(200))
        t.setEventHandler { [weak self] in self?.follow() }
        glide = t
        t.resume()
    }
    private func follow() {
        guard NSEvent.pressedMouseButtons & 1 == 1, let g = grabbed, let w = Eye.bounds(held) else { return endGlide() }
        let m = NSEvent.mouseLocation
        let high = NSScreen.screens.first?.frame.height ?? 0
        // no window goes higher than the menu bar of the screen the mouse is on
        let top = NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) }.map { high - $0.visibleFrame.maxY }
        let there = lead?.now(window: w, mouse: CGPoint(x: m.x, y: high - m.y), top: top) ?? w
        let r = Dock.moved(g.panel, from: g.window, to: there)
        if .at(r) != seen { seen = .at(r); place(r) }
    }
    private func endGlide() {
        guard glide != nil else { return }
        glide?.cancel(); glide = nil
        // the last word has the place as read
        if let g = grabbed, let w = Eye.bounds(held) { let r = Dock.moved(g.panel, from: g.window, to: w); if inPanel { seen = .at(r); place(r) } }
        grabbed = nil; lead = nil
        look()
    }

    /// `gone`: something was closed; else something is new or has the focus. Of no interest while the browser is open: every click says that.
    static func matters(_ gone: Bool, _ seen: Seen) -> Bool { if case .at = seen { return gone }; return !gone }
    private func told(_ gone: Bool) {
        guard on, Dock.matters(gone, seen), heard.timeIntervalSinceNow < -0.03 else { return }
        heard = Date()
        for wait in [0, 0.03, 0.08, 0.16] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.look(fresh: true) } }
    }

    private func look(fresh: Bool = false) {
        if fresh && looking { again = true; return }
        guard on, !looking, !dragging, glide == nil else { return }
        Dock.findOwner()
        // once it is there it stays with Live's window, whichever app is in front; it only appears when Live is
        guard let live = Dock.app, inPanel || opening || (live.isActive && rest < Date()) else { opening = false; return show(.away) }
        looking = true
        let pid = live.processIdentifier, place = place
        let shown = aside ? back : panel
        eye.look(pid: pid, place: place, panel: CGWindowID(max(0, shown.windowNumber)), fresh: fresh) { [weak self] r in
            guard let self else { return }
            self.looking = false
            if self.again { self.again = false; DispatchQueue.main.async { self.look(fresh: true) } }
            // an answer from before the drag would pull the panel back
            guard self.on, self.glide == nil, self.inPanel || self.rest < Date() else { return }
            self.following = r.exact
            if r.exact, let p = r.place, p != self.place { self.place = p; self.keep() }
            let first = self.opening; self.opening = false
            self.show(r.seen)
            // Live's browser closed or Live minimized: the normal window stays
            if first, case .at = r.seen { live.activate(options: []) }
            if self.sunk, !r.onTop, case .at = r.seen { self.bring(self.aside ? self.back : self.panel) }
        }
    }
    private func show(_ now: Seen) {
        let moved = now != seen
        seen = now
        guard case .at(let r) = now else { if inPanel { if panel.isVisible { panel.orderOut(nil) }; if back.isVisible { back.orderOut(nil) } }; return }
        toPanel()
        place(r)
        if moved { fastUntil = Date(timeIntervalSinceNow: 0.4) }
        // while Live's window is being moved or resized, look again at once
        if Date() < fastUntil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { [weak self] in self?.look() } }
    }
    private func place(_ r: CGRect) {
        let f = Dock.flip(r, height: NSScreen.screens.first?.frame.height ?? 0)
        let zoom = Dock.zoom(f.width)
        if web.pageZoom != zoom { web.pageZoom = zoom }
        if panel.frame.size == f.size { if panel.frame.origin != f.origin { panel.setFrameOrigin(f.origin) } } else { panel.setFrame(f, display: true) }
        let mask: NSWindow.StyleMask = following ? [.borderless, .nonactivatingPanel] : [.borderless, .nonactivatingPanel, .resizable]
        if panel.styleMask != mask { panel.styleMask = mask }
        let size = back.frame.size
        // at the right end of Live's search field, left of the cross that clears a search: free in every view of the browser
        back.setFrameOrigin(NSPoint(x: f.maxX - size.width - 77, y: f.maxY - 4 - size.height))
        let (show, hide) = aside ? (back, panel) : (panel, back)
        if hide.isVisible { hide.orderOut(nil) }
        if !show.isVisible { if NSApp.isHidden { NSApp.unhideWithoutActivation() }; bring(show) }
    }
    private func keep() { if let d = try? JSONEncoder().encode(place) { UserDefaults.standard.set(d, forKey: "dockPlace") } }

    func windowWillStartLiveResize(_ n: Notification) { dragging = true }
    func windowDidEndLiveResize(_ n: Notification) {
        dragging = false
        guard !following, let w = eye.lastWindow else { return }
        place = Place(Dock.flip(panel.frame, height: NSScreen.screens.first?.frame.height ?? 0), in: w)
        keep()
    }

    private func makeBack() -> Panel {
        let p = make()
        p.delegate = nil
        p.title = "Back to PlugShelf"
        // the shape of Live's own buttons there: square, a dark edge, no shadow, as high as the filter button beside it
        p.hasShadow = false
        let b = NSButton(title: "PlugShelf", target: self, action: #selector(comeBack))
        b.isBordered = false
        b.attributedTitle = NSAttributedString(string: "PlugShelf", attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor(white: 0.02, alpha: 1)])
        b.wantsLayer = true
        b.layer?.backgroundColor = NSColor(red: 1, green: 0.682, blue: 0.329, alpha: 1).cgColor
        b.layer?.borderWidth = 1
        b.layer?.borderColor = NSColor(white: 0.012, alpha: 1).cgColor
        b.toolTip = "Show PlugShelf again"
        p.minSize = .zero
        p.setContentSize(NSSize(width: 64, height: 20))
        p.contentView = b
        return p
    }
    private func make() -> Panel {
        let p = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.hasShadow = false
        p.animationBehavior = .none
        p.acceptsMouseMovedEvents = true
        p.appearance = NSAppearance(named: .darkAqua)
        p.backgroundColor = NSColor(red: 0.106, green: 0.106, blue: 0.106, alpha: 1)      // Live's grey, as the page has it there
        p.minSize = Dock.least
        p.title = "PlugShelf in Live"
        p.delegate = self
        return p
    }
}

/// Where a window dragged by the mouse is right now. Its place as read is always a picture old, but it hangs on the mouse:
/// so the mouse says where it is, and the place as read only confirms that it really follows (it may stop at the menu bar, or be resized).
struct Lead {
    private var hold: CGPoint, last: CGRect, size: CGSize, trail: [CGPoint], still = 0
    private(set) var moving = false

    init(window: CGRect, mouse: CGPoint) {
        hold = CGPoint(x: window.minX - mouse.x, y: window.minY - mouse.y); last = window; size = window.size; trail = [mouse]
    }
    /// The window as read and the mouse, both with the origin at the top left; one call for each picture. `top`: where the menu bar ends.
    /// The answer is in whole points. macOS would round for itself, but across it goes down and upright, where it counts from below, it goes up:
    /// then the panel trembles against Live whenever the window is moved up or down.
    mutating func now(window w: CGRect, mouse m: CGPoint, top: CGFloat? = nil) -> CGRect {
        guard w.size == size else { moving = false; size = w.size; last = w; hold = CGPoint(x: w.minX - m.x, y: w.minY - m.y); trail = [m]; return w }
        if w.origin != last.origin { moving = true }
        still = m == trail.last && w == last ? still + 1 : 0
        // both at rest: this is the true distance (a drag may begin a few points late)
        // under the menu bar the mouse may be further up than the window, and the window waits until it is back: the distance stays as it was
        let stop = top.flatMap { w.minY >= $0 ? $0 : nil }, stuck = stop.map { w.minY <= $0 + 1 && m.y + hold.y < $0 } ?? false
        if still >= 3 { hold = CGPoint(x: w.minX - m.x, y: stuck ? hold.y : w.minY - m.y) }
        last = w
        trail.append(m); if trail.count > 8 { trail.removeFirst() }
        guard moving else { return w }
        func axis(_ at: CGFloat, _ hold: CGFloat, _ way: [CGFloat], _ mouse: CGFloat) -> CGFloat {
            let p = at - hold
            return p >= way.min()! - 2 && p <= way.max()! + 2 ? mouse + hold : at
        }
        let y = stuck ? stop! : max(stop ?? -.infinity, axis(w.minY, hold.y, trail.map(\.y), m.y))
        return CGRect(origin: CGPoint(x: axis(w.minX, hold.x, trail.map(\.x), m.x).rounded(), y: y.rounded()), size: w.size)
    }
}

/// Looks where Live's window and its browser are. On a queue of its own: a busy Live answers late, and PlugShelf must not wait for it.
private final class Eye {
    /// onTop: the panel is the next window above Live's.
    struct Result { var seen: Dock.Seen, exact: Bool, place: Dock.Place?, onTop = true }
    private let queue = DispatchQueue(label: "plugshelf.dock", qos: .userInteractive)
    private var pid: pid_t = 0, browser: AXUIElement?, tried = Date.distantPast
    private var asked = Date.distantPast, open = true
    private(set) var lastWindow: CGRect?, lastID: CGWindowID?
    private var above: CGWindowID = 0, exact = false, checked = Date.distantPast

    /// One window's place, straight from the window server: Live is not asked, so a busy Live does not slow it down.
    static func bounds(_ id: CGWindowID) -> CGRect? {
        var v = UnsafeRawPointer(bitPattern: UInt(id))
        guard let ids = CFArrayCreate(nil, &v, 1, nil), let l = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]], let d = l.first?[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: d)
    }

    func look(pid: pid_t, place: Dock.Place, panel: CGWindowID, fresh: Bool, done: @escaping (Result) -> Void) {
        queue.async {
            if fresh { self.tried = .distantPast }
            var r = self.now(pid, place)
            r.onTop = self.above == panel
            DispatchQueue.main.async { done(r) }
        }
    }

    private func now(_ pid: pid_t, _ place: Dock.Place) -> Result {
        if pid != self.pid { self.pid = pid; browser = nil; tried = .distantPast; deaf() }
        // all windows on screen, front to back; needs no permission
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var ids: [CGWindowID] = []
        let mine: [CGRect] = all.compactMap { w in
            guard w[kCGWindowOwnerPID as String] as? pid_t == pid, w[kCGWindowLayer as String] as? Int == 0, let b = w[kCGWindowBounds as String] as? NSDictionary else { return nil }
            guard let r = CGRect(dictionaryRepresentation: b) else { return nil }
            ids.append(w[kCGWindowNumber as String] as? CGWindowID ?? 0)
            return r
        }
        guard let k = mine.indices.max(by: { mine[$0].width * mine[$0].height < mine[$1].width * mine[$1].height }), mine[k].width > 500 else { return Result(seen: .away, exact: false, place: nil) }
        let main = mine[k], ahead = Array(mine[..<k])
        let id = ids[k]
        let plain = all.filter { $0[kCGWindowLayer as String] as? Int == 0 }.map { $0[kCGWindowNumber as String] as? CGWindowID ?? 0 }
        above = plain.firstIndex(of: id).flatMap { $0 > 0 ? plain[$0 - 1] : nil } ?? 0
        DispatchQueue.main.async { self.lastWindow = main; self.lastID = id }
        if checked.timeIntervalSinceNow < -1 { exact = Dock.trusted; checked = Date() }
        if exact {
            listen()
            guard let r = area() else { return Result(seen: .closed, exact: true, place: nil) }
            return Result(seen: Dock.covered(r, by: ahead) ? .away : .at(r), exact: true, place: Dock.Place(r, in: main))
        }
        // without the permission the script in Live says whether the browser is open
        if asked.timeIntervalSinceNow < -0.7 { asked = Date(); open = Ableton.send(["op": "browser"], timeout: 0.4)["open"] as? Bool ?? true }
        let r = place.frame(in: main)
        return Result(seen: !open ? .closed : Dock.covered(r, by: ahead) ? .away : .at(r), exact: false, place: nil)
    }

    /// Live tells the accessibility interface when something in its window comes, goes or gets the focus. Being told costs nothing while nothing happens,
    /// so the browser is noticed at once without looking more often. Called on the main thread; true when something is gone.
    var told: ((Bool) -> Void)?
    private var ear: AXObserver?, earTried = Date.distantPast
    private func listen() {
        guard ear == nil, earTried.timeIntervalSinceNow < -2 else { return }
        earTried = Date()
        var o: AXObserver?
        guard AXObserverCreate(pid, { _, _, name, me in
            guard let me else { return }
            Unmanaged<Eye>.fromOpaque(me).takeUnretainedValue().told?(name as String == kAXUIElementDestroyedNotification)
        }, &o) == .success, let o else { return }
        let app = AXUIElementCreateApplication(pid), me = Unmanaged.passUnretained(self).toOpaque()
        AXUIElementSetMessagingTimeout(app, 0.3)
        // a busy Live does not answer: then once more in two seconds
        for n in [kAXFocusedUIElementChangedNotification, kAXUIElementDestroyedNotification, kAXCreatedNotification] {
            let e = AXObserverAddNotification(o, app, n as CFString, me)
            guard e == .success || e == .notificationAlreadyRegistered || e == .notificationUnsupported else { return }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes)
        ear = o
    }
    private func deaf() {
        if let ear { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(ear), .commonModes) }
        ear = nil; earTried = .distantPast
    }

    /// The whole browser with its search line: one search field is enough, and "Live" uncovers the other.
    private func area() -> CGRect? {
        if browser.flatMap(rect) == nil {
            guard tried.timeIntervalSinceNow < -0.3 else { return nil }
            tried = Date()
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.3)
            browser = find("ContentBrowser", in: kids(app, kAXWindowsAttribute), depth: 3)
        }
        guard let browser, let r = rect(browser), r.width >= 80, r.height >= 120 else { return nil }
        return r
    }
    private func value(_ e: AXUIElement, _ key: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success ? v : nil }
    private func kids(_ e: AXUIElement, _ key: String = kAXChildrenAttribute) -> [AXUIElement] { value(e, key) as? [AXUIElement] ?? [] }
    private func find(_ id: String, in l: [AXUIElement], depth: Int) -> AXUIElement? {
        for e in l where value(e, "AXIdentifier") as? String == id { return e }
        guard depth > 0 else { return nil }
        for e in l { if let f = find(id, in: kids(e), depth: depth - 1) { return f } }
        return nil
    }
    private func rect(_ e: AXUIElement) -> CGRect? {
        guard let p = value(e, kAXPositionAttribute), let s = value(e, kAXSizeAttribute), CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var o = CGPoint.zero, z = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &o), AXValueGetValue(s as! AXValue, .cgSize, &z), z.width > 0, z.height > 0 else { return nil }
        return CGRect(origin: o, size: z)
    }
}
