import AppKit
import Foundation
import UniformTypeIdentifiers
import WebKit

// PlugShelf: a plugin library for the Mac that loads plugins straight onto Ableton Live's selected track.
// The window is a WKWebView showing a page served by the app itself on 127.0.0.1.
// `PlugShelf --headless` runs only the server (for development in a normal browser).

// A helper process that photographs one plugin's editor (see Capture.swift).
if CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "--capture" {
    CaptureMode.run(Array(CommandLine.arguments.dropFirst(2)))
}
// `--uad-check`: prints which installed UAD plugins are licensed, demos or unclear. Read only.
if CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "--uad-check" {
    do {
        let items = try UADCheck.check()
        for v in [UADCheck.Verdict.keep, .system, .unsure, .demo] {
            let l = items.filter { $0.verdict == v }
            print("\(v.rawValue): \(l.count) (\([UADCheck.Kind.daw, .dsp, .engine].map { k in "\(k.rawValue) \(l.filter { $0.kind == k }.count)" }.joined(separator: ", ")))")
            for i in l.sorted(by: { $0.path < $1.path }) { print("  \(i.path)\t\(i.why)") }
        }
        print("PlugShelf may delete: \(UADCheck.removable(items).count) of \(items.filter { $0.verdict == .demo }.count) demo files")
        exit(0)
    } catch { print("stopped: \((error as? UADCheck.Problem)?.text ?? "\(error)")"); exit(1) }
}
// The same window, but it also finds out where each parameter's knob is (see KnobMap.swift).
if CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "--knobs" {
    CaptureMode.run(Array(CommandLine.arguments.dropFirst(2)), parameters: true)
}
// A helper process that reads one VST3 plugin's parameters and default state (see Params.swift).
if CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "--params" {
    ParamsMode.run(Array(CommandLine.arguments.dropFirst(2)))
}

let api = API()
let server = HTTPServer { api.handle($0) }
do {
    try server.start(preferredPort: 47900)
    api.remote.start(api: api)
    // small grid pictures are made once in the background (low priority), so the first scroll does not wait for them
    DispatchQueue.global(qos: .background).async { Thumbs.migrate(); Thumbs.warmSmall() }
} catch {
    FileHandle.standardError.write(Data("PlugShelf: \(error.localizedDescription)\n".utf8))
    if !CommandLine.arguments.contains("--headless") {
        let a = NSAlert()
        a.messageText = "PlugShelf cannot start"
        a.informativeText = "\(error.localizedDescription). Please restart the Mac and try again."
        a.runModal()
    }
    exit(1)
}
print("PlugShelf is running on http://127.0.0.1:\(server.port)/")
if !api.scanned { api.startScan() }

if CommandLine.arguments.contains("--headless") {
    dispatchMain()
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    var window: NSWindow!
    var web: WKWebView!
    let strip = Strip()
    private lazy var hotKey = HotKey { [weak self] in self?.strip.toggle() }
    private lazy var dockKey = HotKey(id: 2) { [weak self] in self?.switchDock() }
    private var dock: Dock!
    private lazy var analyzer = AnalyzerWindow()

    func applicationDidFinishLaunching(_ note: Notification) {
        api.inApp = true
        buildMenu()

        let config = WKWebViewConfiguration()
        config.userContentController.addUserScript(
            WKUserScript(source: "window.__plugshelfApp = true;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // WKWebView ignores CSS app-region, so the top bar asks the window to move (and double-click zooms, like a title bar)
        config.userContentController.addUserScript(WKUserScript(source: """
            document.addEventListener('mousedown', e => {
              if (e.button !== 0) return;
              const t = e.target;
              if (!t.closest || !t.closest('.top, .brand') || t.closest('button, input, select, textarea, a, label, .chip, [role=button]')) return;
              window.webkit.messageHandlers.win.postMessage(e.detail === 2 ? 'zoom' : 'drag');
            }, true);
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // no "Reload" menu on a right-click; text keeps its menu with copy and paste, and the page its own menus
        config.userContentController.addUserScript(WKUserScript(source: """
            window.addEventListener('contextmenu', e => {
              if (e.target.closest?.('input, textarea, [contenteditable]') || String(getSelection())) return;
              e.preventDefault();
            });
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // over Live the keyboard belongs to Live until a text field is in use
        config.userContentController.addUserScript(WKUserScript(source: """
            (() => {
              const text = t => t && t.matches && t.matches('textarea, select, [contenteditable], input:not([type=checkbox]):not([type=radio]):not([type=range]):not([type=button])');
              const say = m => window.webkit.messageHandlers.win.postMessage(m);
              let click = 0, typing = false;
              const start = () => { typing = true; say('type'); };
              // a view that comes on screen gets the focus from macOS: without a click of the user it goes back at once
              document.addEventListener('focusin', e => {
                if (!text(e.target)) return;
                if (typing || Date.now() - click < 1000) start(); else if (document.body.classList.contains('docked')) e.target.blur();
              });
              document.addEventListener('mousedown', e => { click = Date.now(); if (text(e.target)) start(); }, true);
              document.addEventListener('focusout', e => { if (text(e.target)) setTimeout(() => { if (!text(document.activeElement)) { typing = false; say('typed'); } }, 0); });
            })();
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController.add(self, name: "win")
        // a video in the Analysis tab starts with the Start button of the page around it
        config.mediaTypesRequiringUserActionForPlayback = []
        // the search strip asks the page while Live covers the window
        if #available(macOS 14.0, *) { config.preferences.inactiveSchedulingPolicy = .none }
        let page = PageView(frame: .zero, configuration: config)
        page.dropped = { api.droppedSong = $0 }
        web = page
        web.navigationDelegate = self
        web.uiDelegate = self
        web.setValue(false, forKey: "drawsBackground")

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 860),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false      // the delegate keeps it; without this a closed window is freed twice
        window.title = "PlugShelf"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(red: 0.106, green: 0.106, blue: 0.106, alpha: 1)
        window.minSize = NSSize(width: 820, height: 520)
        window.contentView = web
        window.setFrameAutosaveName("PlugShelfMain")
        if !window.setFrameUsingName("PlugShelfMain") { window.center() }
        // opened by Live: nothing comes to the front. Over Live's browser it appears by itself, else the Dock icon shows the window
        let quiet = CommandLine.arguments.contains("--with-live")
        if !quiet { window.makeKeyAndOrderFront(nil) }

        api.tell = { [weak self] js in DispatchQueue.main.async { self?.web.evaluateJavaScript(js) } }
        api.onTop = { [weak self] on in self?.window.level = on ? .floating : .normal }
        api.setStrip = { [weak self] on, code, mods in
            guard let self else { return "PlugShelf is closing" }
            if !on { self.hotKey.clear(); return nil }
            guard HotKey.allowed(code: code, mods: mods) else { return "Use a letter, number or F-key together with ⌃, ⌥ or ⌘." }
            return self.hotKey.set(code: code, mods: mods) ? nil : "Another app already uses this shortcut."
        }
        dock = Dock(web: web, window: window)
        dock.changed = { [weak self] on in
            // opened by Live, or right after an update: without the permission the view cannot follow the browser's width
            if on { TrustGuide.shared.atStart() }
            self?.web.evaluateJavaScript("typeof dockChanged === 'function' && dockChanged(\(on))")
        }
        api.dock = { [weak self] b in
            guard let self else { return ["ok": false] }
            if let key = b["key"] as? Bool {
                if key { self.dockKeyOK = self.dockKey.set(code: "KeyB", mods: ["ctrl", "alt"]) } else { self.dockKey.clear(); self.dockKeyOK = false }
            }
            if b["ask"] as? Bool == true { TrustGuide.shared.show() }
            if let on = b["on"] as? Bool { self.dock.set(on, front: b["front"] as? Bool ?? false) }
            if b["open"] as? Bool == true, !quiet { self.dock.open() }
            // a page that needs room: only for now, the next visit to Live has the view back
            if b["window"] as? Bool == true { self.dock.cameForward(); NSApp.activate(ignoringOtherApps: true) }
            if let aside = b["aside"] as? Bool { self.dock.stepAside(aside) }
            var r = self.dock.state
            r["key"] = self.dockKeyOK; r["label"] = HotKey.label(code: "KeyB", mods: ["ctrl", "alt"])
            return r
        }
        analyzer.host = web; analyzer.engine.tracks.begin()
        analyzer.changed = { [weak self] s in
            guard let d = try? JSONSerialization.data(withJSONObject: s) else { return }
            self?.web.evaluateJavaScript("typeof analyzerChanged === 'function' && analyzerChanged(\(String(decoding: d, as: UTF8.self)))")
        }
        api.freq = { [weak self] b in
            guard let self, let d = try? JSONSerialization.data(withJSONObject: b) else { return }
            // Freq Charts has no place over Live's browser
            if b["front"] as? Bool == true { self.comeUp(asWindow: true) }
            self.web.evaluateJavaScript("typeof freqAdvice === 'function' && freqAdvice(\(String(decoding: d, as: UTF8.self)))")
        }
        api.analyzer = { [weak self] b in
            guard let self else { return ["ok": false] }
            if let l = b["references"] as? [[String: Any]] {
                self.analyzer.use(l.compactMap { r in
                    guard let n = r["name"] as? String, let d = r["db"] as? [Double], d.count == 60 else { return nil }
                    return AnalyzerReference(name: n, db: d.map(Float.init), own: r["own"] as? Bool ?? false)
                })
            }
            if let on = b["always"] as? Bool { self.analyzer.set(always: on) }
            if let on = b["open"] as? Bool { on ? self.analyzer.open() : self.analyzer.close() }
            if b.keys.contains("place") {
                let p = (b["place"] as? [Double]) ?? []
                self.analyzer.place(p.count == 4 ? CGRect(x: p[0], y: p[1], width: p[2], height: p[3]) : nil)
            }
            // for a program next to PlugShelf: one track alone in the picture, and what is measured
            if b["clear"] as? Bool == true { self.analyzer.clear() }
            var found: Bool?
            if b.keys.contains("alone") {
                if let n = b["alone"] as? String { self.web.evaluateJavaScript("typeof showAnalyzer === 'function' && showAnalyzer()"); found = self.analyzer.alone(n) } else { found = self.analyzer.alone(nil) }
            }
            if b["front"] as? Bool == true { self.comeUp() }
            var s = self.analyzer.state; s["ok"] = true
            if let found { s["found"] = found }
            if let n = b["values"] as? String, let v = self.analyzer.values(n) { s["values"] = v }
            return s
        }
        analyzer.atStart()
        api.showStrip = { [weak self] in self?.strip.toggle() }
        strip.ask = { [weak self] name, text, done in
            guard let web = self?.web else { return done(nil) }
            web.callAsyncJavaScript("return typeof \(name) === 'function' ? JSON.stringify(await \(name)(text)) : null", arguments: ["text": text], in: nil, in: .page) { r in
                guard case .success(let v) = r, let s = v as? String else { return done(nil) }
                done(try? JSONSerialization.jsonObject(with: Data(s.utf8)))
            }
        }
        strip.build = { rack, step, done in
            DispatchQueue.global(qos: .userInitiated).async {
                func call(_ method: String, _ body: [String: Any]) -> [String: Any] {
                    let q = HTTPRequest(method: method, path: "/api/rack/build", query: [:], headers: [:], body: (try? JSONSerialization.data(withJSONObject: body)) ?? Data())
                    return (try? JSONSerialization.jsonObject(with: api.handle(q).body)) as? [String: Any] ?? [:]
                }
                let r = call("POST", rack)
                guard r["ok"] as? Bool == true else { return DispatchQueue.main.async { done(false, r["msg"] as? String ?? r["error"] as? String ?? "Cannot build the rack") } }
                while true {
                    Thread.sleep(forTimeInterval: 0.3)
                    let p = call("GET", [:])
                    if p["running"] as? Bool == true { let t = "Building the rack – \(p["current"] as? String ?? "")"; DispatchQueue.main.async { step(t) }; continue }
                    let o = p["result"] as? [String: Any] ?? [:], ok = o["ok"] as? Bool == true && o["loaded"] as? Bool == true
                    let msg = ok ? "“\(o["name"] as? String ?? "Rack")” is on the selected track\((o["levelNote"] as? String).map { $0.isEmpty ? "" : ". " + $0 } ?? "")" : o["ok"] as? Bool == true ? "Rack saved, but Live did not load it: \(o["msg"] as? String ?? "no answer")" : o["msg"] as? String ?? ""
                    return DispatchQueue.main.async { done(ok, msg) }
                }
            }
        }
        loadPage()
        guard !quiet else { return }
        NSApp.activate(ignoringOtherApps: true)
        // like other apps: what macOS has to allow is said right at the start
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { TrustGuide.shared.atStart() }
    }

    /// A chain file from the Finder. Before the page is ready it waits in the app; the page asks for it when it starts.
    func application(_ application: NSApplication, open urls: [URL]) {
        api.open(chainFiles: urls)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Another program wants PlugShelf to be seen. Over Live's browser it already is, and the window behind it is empty then: it only comes when the view needs it.
    private func comeUp(asWindow: Bool = false) {
        guard dock.inPanel else { return window.orderFrontRegardless() }
        if dock.aside { dock.stepAside(false) }
        if asWindow { dock.cameForward(); NSApp.activate(ignoringOtherApps: true) }
    }
    private var dockKeyOK = false
    /// The shortcut asks the page, which remembers the choice and tells the app.
    private func switchDock() {
        if dock.aside { return dock.stepAside(false) }
        web.evaluateJavaScript("typeof setDock === 'function' && setDock(!dockOn())")
    }
    func applicationDidBecomeActive(_ note: Notification) { dock?.cameForward() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if dock.on && dock.inPanel { dock.cameForward() } else { window.makeKeyAndOrderFront(nil) }
        return false
    }

    private func loadPage() { web.load(URLRequest(url: URL(string: "http://127.0.0.1:\(server.port)/")!)) }

    // The page runs in a process of its own. When macOS ends it (memory, a crash in WebKit) the window would stay empty: load it again,
    // but not endlessly when it keeps failing.
    private var reloads: [Date] = []
    private func recover() {
        reloads = reloads.filter { $0.timeIntervalSinceNow > -60 } + [Date()]
        guard reloads.count <= 4 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.loadPage() }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { recover() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let e = error as NSError
        // a link that was handed to the browser ends up here too; that is not a failure
        if e.domain == NSURLErrorDomain && e.code != NSURLErrorCancelled { recover() }
    }

    // A change made in the last moment (a favourite, then Cmd-Q) is written before the app ends.
    private var quitting = false
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !quitting, let web else { return .terminateNow }
        quitting = true; analyzer.engine.tracks.leave()
        var answered = false
        let finish = { if !answered { answered = true; sender.reply(toApplicationShouldTerminate: true) } }
        web.callAsyncJavaScript("if (typeof flushUser === 'function') await flushUser();", arguments: [:], in: nil, in: .page) { _ in finish() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: finish)
        return .terminateLater
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "win", let what = message.body as? String else { return }
        if what == "type" || what == "typed" { dock?.typing(what == "type"); return }
        if what.hasPrefix("file:") {
            let f = String(what.dropFirst(5))
            (web as? PageView)?.dragFile = message.frameInfo.isMainFrame && ["vstpreset", "amxd", "adg", "adv"].contains((f as NSString).pathExtension.lowercased()) && FileManager.default.fileExists(atPath: f) ? URL(fileURLWithPath: f) : nil
            return
        }
        guard web.window === window else { return }
        if what == "zoom" { window.zoom(nil); return }
        // the message arrives after the click, so follow the mouse ourselves until the button goes up
        guard NSEvent.pressedMouseButtons & 1 == 1, dragMonitor == nil else { return }
        let start = NSEvent.mouseLocation, origin = window.frame.origin
        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] e in
            guard let self else { return e }
            if e.type == .leftMouseUp {
                if let m = self.dragMonitor { NSEvent.removeMonitor(m) }
                self.dragMonitor = nil
                return e
            }
            let p = NSEvent.mouseLocation
            self.window.setFrameOrigin(NSPoint(x: origin.x + p.x - start.x, y: origin.y + p.y - start.y))
            return nil
        }
    }
    private var dragMonitor: Any?

    // closing the window ends the app; the search strip going away does not
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !window.isMiniaturized && !strip.isOpen && !dock.on && !analyzer.isOpen }

    // Links to other sites open in the default browser, not in the app window. Only YouTube's player may load, as a frame of the page.
    private static func isPlayer(_ host: String?) -> Bool { ["youtube-nocookie.com", "youtube.com"].contains { host == $0 || host?.hasSuffix("." + $0) == true } }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let to = action.targetFrame, !to.isMainFrame {
            let inside = AppDelegate.isPlayer(action.request.url?.host) || AppDelegate.isPlayer(action.sourceFrame.securityOrigin.host) || action.request.url?.scheme == "about"
            decisionHandler(inside ? .allow : .cancel)
            return
        }
        if let u = action.request.url, u.host != "127.0.0.1", u.scheme != "about" {
            NSWorkspace.shared.open(u)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    // <input type=file> on the page: an own audio file for the Analysis tab
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.audio]
        p.allowsMultipleSelection = false
        p.message = "Choose an audio file"
        completionHandler(p.runModal() == .OK ? p.urls : nil)
    }

    // window.confirm / window.alert / window.prompt from the page
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert()
        a.messageText = message
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "Cancel")
        completionHandler(a.runModal() == .alertFirstButtonReturn)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = NSAlert()
        a.messageText = message
        a.runModal()
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let a = NSAlert()
        a.messageText = prompt
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = defaultText ?? ""
        a.accessoryView = field
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = field
        completionHandler(a.runModal() == .alertFirstButtonReturn ? field.stringValue : nil)
    }

    private func buildMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About PlugShelf", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide PlugShelf", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit PlugShelf", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let viewItem = NSMenuItem()
        let view = NSMenu(title: "View")
        view.addItem(withTitle: "Reload", action: #selector(reloadPage), keyEquivalent: "r")
        viewItem.submenu = view
        main.addItem(viewItem)

        let winItem = NSMenuItem()
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Search Strip", action: #selector(openStrip), keyEquivalent: "")
        win.addItem(withTitle: "Live Analyzer", action: #selector(openAnalyzer), keyEquivalent: "")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = win
        main.addItem(winItem)

        NSApp.mainMenu = main
    }

    @objc func reloadPage() { web.reload() }
    @objc func openStrip() { strip.open() }
    @objc func openAnalyzer() { analyzer.open() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
