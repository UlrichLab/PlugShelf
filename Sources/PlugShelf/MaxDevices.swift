import Foundation

/// The user's Max for Live devices: the .amxd files in the User Library and in the Packs, and a picture of each.
/// Live is not needed for either: the layout of a device's face stands in its file and is drawn from there.
enum MaxDevices {
    struct Item {
        var name: String, kind: String, vendor: String
        var file: URL, mtime: Double
        /// How the Live script finds it: the file's name below this folder of the User Library, or in the Packs.
        var folder: String, pack: Bool
        var key: String { "m4l:" + name.lowercased() }
    }

    private static let lock = NSLock()
    private static var _pics: [String: String] = [:], _files: Set<String> = []
    static func knows(_ path: String) -> Bool { lock.lock(); defer { lock.unlock() }; return _files.contains(path) }
    /// Family key → address of its picture, as in Thumbs.index().
    static var pics: [String: String] { lock.lock(); defer { lock.unlock() }; return _pics }
    // a new drawing gets a new folder, so that pictures of an older version are not kept
    static let dir = Thumbs.dir.appendingPathComponent("max1", isDirectory: true)

    /// Audio effect, MIDI effect or instrument; nil for Live's MIDI tools and anything else that does not go onto a track.
    static func kind(_ head: Data) -> String? {
        guard head.count >= 12, head.prefix(4) == Data("ampf".utf8) else { return nil }
        return ["aaaa": "fx", "mmmm": "midi", "iiii": "inst"][String(decoding: head.dropFirst(8).prefix(4), as: UTF8.self)]
    }

    /// One entry per name. Of several versions of a device the newest file counts.
    static func list(library: URL?, packs: URL?) -> [Item] {
        var copies: [String: [(item: Item, folders: [String])]] = [:]
        for (root, pack) in [(library, false), (packs, true)] {
            guard let root, let en = FileManager.default.enumerator(atPath: root.path) else { continue }
            for case let rel as String in en where rel.lowercased().hasSuffix(".amxd") {
                let folders = rel.split(separator: "/").dropLast().map(String.init), file = root.appendingPathComponent(rel)
                // lessons, not devices to work with
                if pack && folders.first == "Building Max Devices" { continue }
                guard let h = try? FileHandle(forReadingFrom: file) else { continue }
                defer { try? h.close() }
                guard let kind = kind(h.readData(ofLength: 12)) else { continue }
                let name = file.deletingPathExtension().lastPathComponent.precomposedStringWithCanonicalMapping
                let mtime = (en.fileAttributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                let first = (folders.first ?? "").trimmingCharacters(in: .whitespaces)
                let item = Item(name: name, kind: kind, vendor: first.isEmpty || first == "Presets" ? "User Library" : first,
                                file: file, mtime: mtime, folder: folders.last ?? "", pack: pack)
                copies[item.key, default: []].append((item, folders))
            }
        }
        return copies.values.map { all in
            // the user's own copy goes before the one from a Pack
            let best = all.max { ($0.item.pack ? 0 : 1, $0.item.mtime) < ($1.item.pack ? 0 : 1, $1.item.mtime) }!
            var item = best.item
            // Live's script takes the first file of that name below a folder: name one that holds no other version
            let others = Set(all.filter { $0.item.file != item.file && !$0.item.pack }.flatMap(\.folders))
            if let own = best.folders.last(where: { !others.contains($0) }) { item.folder = own }
            return item
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func installed() -> [Item] {
        let lib = Ableton.userLibrary()
        return list(library: lib, packs: lib?.deletingLastPathComponent().appendingPathComponent("Factory Packs"))
    }

    static func load(_ name: String) -> [String: Any] {
        guard let x = installed().first(where: { $0.name == name }) else { return ["ok": false, "msg": "\(name) is no longer there"] }
        let file = x.file.lastPathComponent
        func send(_ n: String) -> [String: Any] {
            Ableton.send(x.pack ? ["op": "load_core", "root": "packs", "name": n, "instrument": x.kind == "inst"]
                                : ["op": "load_user", "folder": x.folder, "name": n, "instrument": x.kind == "inst"], timeout: 4)
        }
        var r = send(file)
        // Live shows devices of a Pack without the ending
        if x.pack, r["ok"] as? Bool != true, r["offline"] as? Bool != true { r = send(x.name) }
        return r
    }

    /// Draws what is new or changed, and remembers the pictures' addresses.
    static func draw(_ items: [Item]) {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var found = [String?](repeating: nil, count: items.count)
        let guardFound = NSLock()
        DispatchQueue.concurrentPerform(iterations: items.count) { i in
            autoreleasepool {
                let x = items[i], id = Classify.stableId(x.file.path), out = dir.appendingPathComponent(id + ".svg")
                let made = (try? fm.attributesOfItem(atPath: out.path))?[.modificationDate] as? Date
                if made == nil || made!.timeIntervalSince1970 < x.mtime {
                    // an empty file remembers that this device has no picture
                    try? ((try? Data(contentsOf: x.file)).flatMap(MaxFace.svg) ?? Data()).write(to: out, options: .atomic)
                }
                guard let size = (try? fm.attributesOfItem(atPath: out.path))?[.size] as? Int, size > 0 else { return }
                guardFound.lock(); found[i] = "thumbs/max/\(id).svg?v=\(Int(x.mtime))"; guardFound.unlock()
            }
        }
        lock.lock(); _files = Set(items.map(\.file.path)); _pics = Dictionary(uniqueKeysWithValues: zip(items, found).compactMap { x, p in p.map { (x.key, $0) } }); lock.unlock()
    }
}

/// Draws the face of a Max device from its file: panels, texts, dials, menus … at the places and in the colours the patch gives them.
/// shortcut: faces drawn by scripts (jsui) stay an empty field, photograph the device in Live when that is not enough
struct MaxFace {
    private typealias Obj = [String: Any]
    private var files: [String: Data] = [:]
    private var drawn = 0
    private static let height = 169.0

    static func svg(_ d: Data) -> Data? {
        let d = Data(d)
        guard d.count > 48, d.prefix(4) == Data("ampf".utf8), let at = d.range(of: Data("ptch".utf8), in: 12..<min(d.count, 400))?.lowerBound, at + 8 < d.count else { return nil }
        let start = at + 8
        var face = MaxFace(), json = d[start...]
        if d[start...].starts(with: Data("mx@c".utf8)) {          // frozen: the patch and the files it needs, with a list at the end
            face.files = contents(Data(json))
            guard let first = main(Data(json)) else { return nil }
            json = first
        } else {
            json = json.prefix((0..<4).reduce(0) { $0 | Int(d[at + 4 + $1]) << (8 * $1) })
        }
        guard let p = patcher(json) else { return nil }
        let open = numbers(p["openrect"]), boxes = Self.boxes(p)
        var w = number(p["devicewidth"]) ?? 0
        if w < 1 { w = open.count == 4 ? open[2] : 0 }
        if w < 1 { w = boxes.map { rect($0, true) }.map { $0.x + $0.w }.max() ?? 0 }
        guard w >= 20, w < 4000 else { return nil }
        let body = face.draw(p, 0)
        guard face.drawn >= 3 else { return nil }                 // only a logo or a field of its own: the name says more
        let back = color(p, "bgcolor") ?? color(p, "editing_bgcolor") ?? "#363636"
        return Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="\#(f(w * 2))" height="\#(f(height * 2))" viewBox="0 0 \#(f(w)) \#(f(height))" font-family="Helvetica Neue,Arial,sans-serif"><rect width="100%" height="100%" fill="\#(back)"/>\#(body)</svg>"#.utf8)
    }

    // MARK: the file

    private static func patcher(_ d: Data) -> Obj? {
        var d = d
        while let l = d.last, l != UInt8(ascii: "}") { d = d.dropLast() }
        return ((try? JSONSerialization.jsonObject(with: Data(d))) as? Obj)?["patcher"] as? Obj
    }

    private static func big(_ d: Data, _ i: Int) -> Int { i >= 0 && i + 4 <= d.count ? (0..<4).reduce(0) { $0 << 8 | Int(d[i + $1]) } : -1 }

    /// The list of a frozen device: name, place and size of each file in it. `d` begins at "mx@c".
    private static func entries(_ d: Data) -> [(name: String, data: Data)] {
        guard let list = d.range(of: Data("dlst".utf8), options: .backwards)?.lowerBound else { return [] }
        var out: [(String, Data)] = [], i = list + 8
        while i + 8 <= d.count, d[i..<i + 4] == Data("dire".utf8) {
            let size = big(d, i + 4)
            guard size >= 8, i + size <= d.count else { break }
            var name = "", at = -1, len = -1, k = i + 8
            while k + 8 <= i + size {
                let n = big(d, k + 4)
                guard n >= 8, k + n <= i + size else { break }
                switch String(decoding: d[k..<k + 4], as: UTF8.self) {
                case "fnam": name = String(decoding: d[k + 8..<k + n].prefix { $0 != 0 }, as: UTF8.self)
                case "of32": at = big(d, k + 8)
                case "sz32": len = big(d, k + 8)
                default: break
                }
                k += n
            }
            if at >= 0, len > 0, at + len <= d.count { out.append((name, d[at..<at + len])) }
            i += size
        }
        return out
    }
    private static func contents(_ d: Data) -> [String: Data] { Dictionary(entries(d).map { ($0.name, $0.data) }) { a, _ in a } }
    private static func main(_ d: Data) -> Data? { entries(d).first?.data }

    // MARK: values

    private static func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
    private static func numbers(_ v: Any?) -> [Double] { (v as? [Any])?.compactMap { number($0) } ?? [] }
    private static func f(_ x: Double) -> String { x.isFinite ? String(format: "%.4g", x) : "0" }
    private static func esc(_ s: String) -> String {
        s.filter { c in c.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value < 0xFFFE || $0.value > 0xFFFF } }
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
    /// Live's own colours in its dark theme; a device that follows the theme names them instead of a fixed colour.
    private static let theme: [String: String] = [
        "live_surface_bg": "#363636", "live_surface_frame": "#1a1a1a", "live_control_fg": "#d0d0d0", "live_control_fg_on": "#101010", "live_control_fg_off": "#7a7a7a",
        "live_control_bg": "#1e1e1e", "live_control_selection": "#ffad56", "live_lcd_bg": "#1a1a1a", "live_lcd_frame": "#4a4a4a", "live_lcd_title": "#b5b5b5",
        "live_lcd_control_fg": "#ffad56", "live_lcd_control_fg_alt": "#6dd7ff", "live_active_automation": "#d1391f", "live_macro_assignment": "#00da48", "live_macro_title": "#b5b5b5",
        "live_assignment_text_bg": "#4a4a4a", "live_value_arc": "#6dd7ff", "live_dial_fg": "#6dd7ff", "live_dial_needle": "#e0e0e0",
    ]
    private static func color(_ b: Obj, _ key: String) -> String? {
        let named = ((b["saved_attribute_attributes"] as? Obj)?[key] as? Obj)?["expression"] as? String ?? ""
        if named.hasPrefix("themecolor."), let c = theme[String(named.dropFirst(11))] { return c }
        let c = numbers(b[key])
        guard c.count == 4 else { return nil }
        return "rgba(\(c.prefix(3).map { String(Int(max(0, min(1, $0)) * 255)) }.joined(separator: ",")),\(f(c[3])))"
    }
    private static func rect(_ b: Obj, _ presentation: Bool) -> (x: Double, y: Double, w: Double, h: Double) {
        let r = numbers(b[presentation ? "presentation_rect" : "patching_rect"])
        return r.count == 4 ? (r[0], r[1], max(0, r[2]), max(0, r[3])) : (0, 0, 0, 0)
    }
    /// What the face shows, from back to front (the file lists the front one first).
    private static func boxes(_ p: Obj) -> [Obj] {
        let presentation = number(p["openinpresentation"]) == 1
        let all = (p["boxes"] as? [Obj] ?? []).compactMap { $0["box"] as? Obj }
            .filter { number($0["hidden"]) != 1 && (!presentation || number($0["presentation"]) == 1) }.reversed()
        return all.filter { number($0["background"]) == 1 } + all.filter { number($0["background"]) != 1 }
    }

    /// A parameter's start value: its share of the range, its text, and the choices of a menu.
    private static func value(_ b: Obj) -> (share: Double, text: String, names: [String], index: Int) {
        let v = (b["saved_attribute_attributes"] as? Obj)?["valueof"] as? Obj ?? [:]
        let names = (v["parameter_enum"] as? [Any] ?? []).map { "\($0)" }
        let lo = number(v["parameter_mmin"]) ?? 0, hi = number(v["parameter_mmax"]) ?? (names.isEmpty ? 127 : Double(names.count - 1))
        let x = numbers(v["parameter_initial"]).first ?? lo, share = hi > lo ? max(0, min(1, (x - lo) / (hi - lo))) : 0
        if !names.isEmpty { let i = max(0, min(names.count - 1, Int(max(-1e6, min(1e6, x))))); return (share, names[i], names, i) }
        let n = number(v["parameter_type"]) == 1 || x == x.rounded() || abs(x) >= 100 ? String(format: "%.0f", x) : String(format: "%.2f", x)
        let unit = [2: " ms", 3: " Hz", 4: " dB", 5: " %", 7: " st"][Int(number(v["parameter_unitstyle"]) ?? 0)] ?? ""
        return (share, n + unit, [], 0)
    }

    // MARK: drawing

    private static func text(_ s: String, _ x: Double, _ y: Double, _ size: Double, _ fill: String, anchor: Int = 1, bold: Bool = false) -> String {
        #"<text x="\#(f(x))" y="\#(f(y + size * 0.35))" font-size="\#(f(size))" fill="\#(fill)" text-anchor="\#(["start", "middle", "end"][max(0, min(2, anchor))])"\#(bold ? " font-weight=\"600\"" : "")>\#(esc(s))</text>"#
    }
    private static func box(_ r: (x: Double, y: Double, w: Double, h: Double), _ fill: String, radius: Double = 0, line: String? = nil) -> String {
        #"<rect x="\#(f(r.x))" y="\#(f(r.y))" width="\#(f(r.w))" height="\#(f(r.h))" rx="\#(f(radius))" fill="\#(fill)"\#(line.map { " stroke=\"\($0)\" stroke-width=\".7\"" } ?? "")/>"#
    }
    /// Cut to what fits, so that a long menu entry does not run over its neighbour.
    private static func fit(_ s: String, _ w: Double, _ size: Double) -> String { String(s.prefix(max(1, Int(w / (size * 0.52))))) }
    private static func wrap(_ s: String, _ w: Double, _ size: Double) -> [String] {
        let room = max(3, Int(w / (size * 0.5)))
        var out: [String] = []
        for line in s.components(separatedBy: "\n") {
            var row = ""
            for word in line.components(separatedBy: " ") {
                if !row.isEmpty, row.count + word.count + 1 > room { out.append(row); row = word } else { row += (row.isEmpty ? "" : " ") + word }
            }
            out.append(row)
        }
        return out
    }
    private func image(_ name: String?, _ r: (x: Double, y: Double, w: Double, h: Double)) -> String? {
        guard let name = name.map({ ($0 as NSString).lastPathComponent }), let d = files[name], d.count < 2_000_000,
              let type = ["png": "png", "jpg": "jpeg", "jpeg": "jpeg", "gif": "gif", "svg": "svg+xml"][(name as NSString).pathExtension.lowercased()] else { return nil }
        return #"<image x="\#(Self.f(r.x))" y="\#(Self.f(r.y))" width="\#(Self.f(r.w))" height="\#(Self.f(r.h))" href="data:image/\#(type);base64,\#(d.base64EncodedString())"/>"#
    }

    private mutating func draw(_ p: Obj, _ depth: Int) -> String {
        let presentation = Self.number(p["openinpresentation"]) == 1
        return Self.boxes(p).map { one($0, Self.rect($0, presentation), depth) }.joined()
    }

    private mutating func one(_ b: Obj, _ r: (x: Double, y: Double, w: Double, h: Double), _ depth: Int) -> String {
        guard r.w > 0, r.h > 0, drawn < 3000 else { return "" }
        let size = Self.number(b["fontsize"]) ?? 10, mid = r.y + r.h / 2, center = r.x + r.w / 2
        let color = { (keys: [String], other: String) in keys.lazy.compactMap { Self.color(b, $0) }.first ?? other }
        let kind = b["maxclass"] as? String ?? ""
        if kind != "bpatcher" { drawn += 1 }
        switch kind {
        case "bpatcher":
            guard depth < 3, let p = b["patcher"] as? Obj ?? (b["name"] as? String).flatMap({ files[$0] }).flatMap(Self.patcher) else { return "" }
            let o = Self.numbers(b["offset"]), x = o.count == 2 ? -o[0] : 0, y = o.count == 2 ? -o[1] : 0
            return #"<svg x="\#(Self.f(r.x))" y="\#(Self.f(r.y))" width="\#(Self.f(r.w))" height="\#(Self.f(r.h))" viewBox="\#(Self.f(x)) \#(Self.f(y)) \#(Self.f(r.w)) \#(Self.f(r.h))">\#(draw(p, depth + 1))</svg>"#
        case "panel":
            return Self.box(r, color(Self.number(b["mode"]) == 1 ? ["grad1", "bgcolor"] : ["bgfillcolor", "bgcolor"], "#2a2a2a"), radius: min((Self.number(b["rounded"]) ?? 0) / 2, r.w / 2, r.h / 2),
                            line: (Self.number(b["border"]) ?? 0) > 0 ? color(["bordercolor"], "#1a1a1a") : nil)
        case "comment", "live.comment":
            let just = Int(Self.number(b["textjustification"]) ?? (kind == "comment" ? 0 : 1))
            let lines = Self.wrap(b["text"] as? String ?? "", r.w, size), step = size * 1.17
            return lines.prefix(40).enumerated().map { i, s in
                Self.text(s, just == 0 ? r.x + 2 : just == 1 ? center : r.x + r.w - 2, mid + (Double(i) - Double(lines.count - 1) / 2) * step, size, color(["textcolor"], "#b5b5b5"), anchor: just)
            }.joined()
        case "live.line":
            let c = color(["linecolor"], "#1a1a1a")
            return r.w > r.h ? Self.box((r.x, mid, r.w, 0.8), c) : Self.box((center, r.y, 0.8, r.h), c)
        case "live.dial", "dial":
            let v = Self.value(b), name = ((b["saved_attribute_attributes"] as? Obj)?["valueof"] as? Obj)?["parameter_shortname"] as? String ?? ""
            let named = kind == "live.dial" && Self.number(b["showname"]) != 0, numbered = kind == "live.dial" && Self.number(b["shownumber"]) != 0
            let small = min(size, 9.5), top = named ? small + 2 : 0, bottom = numbered ? small + 2 : 0
            let radius = max(3, min(r.w / 2 - 1, (r.h - top - bottom) / 2, 13)), cy = r.y + top + (r.h - top - bottom) / 2 + 1
            func arc(_ from: Double, _ to: Double, _ c: String) -> String {
                let a = (135 + 270 * from) * .pi / 180, z = (135 + 270 * to) * .pi / 180
                return #"<path d="M\#(Self.f(center + radius * cos(a))) \#(Self.f(cy + radius * sin(a)))A\#(Self.f(radius)) \#(Self.f(radius)) 0 \#((to - from) * 270 > 180 ? 1 : 0) 1 \#(Self.f(center + radius * cos(z))) \#(Self.f(cy + radius * sin(z)))" fill="none" stroke="\#(c)" stroke-width="2"/>"#
            }
            let a = (135 + 270 * v.share) * .pi / 180, ink = color(["textcolor"], "#c8c8c8")
            return arc(0, 1, color(["dialcolor", "fgdialcolor"], "#1a1a1a")) + (v.share > 0.01 ? arc(0, v.share, color(["activedialcolor"], "#6dd7ff")) : "")
                + #"<path d="M\#(Self.f(center)) \#(Self.f(cy))L\#(Self.f(center + radius * cos(a))) \#(Self.f(cy + radius * sin(a)))" stroke="\#(color(["activeneedlecolor"], "#e0e0e0"))" stroke-width="1.6"/>"#
                + (named ? Self.text(Self.fit(name, r.w + 6, small), center, r.y + small / 2, small, ink) : "")
                + (numbered ? Self.text(Self.fit(v.text, r.w + 6, small), center, r.y + r.h - small / 2, small, ink) : "")
        case "live.text", "textbutton":
            if Self.number(b["usepicture"]) == 1, let i = image((b["pictures"] as? [Any])?.first as? String, r) { return i }
            let on = Self.value(b).index == 1, s = (on ? b["texton"] as? String : nil) ?? b["text"] as? String ?? ""
            return Self.box(r, color(on ? ["activebgoncolor", "bgoncolor"] : ["activebgcolor", "bgcolor"], on ? "#ffad56" : "#1e1e1e"), radius: min((Self.number(b["rounded"]) ?? 0) / 2, r.h / 2), line: color(["bordercolor"], "#111"))
                + Self.text(Self.fit(s, r.w, size), center, mid, size, color(on ? ["activetextoncolor"] : ["activetextcolor", "textcolor"], on ? "#101010" : "#c8c8c8"))
        case "live.tab", "tab":
            let v = Self.value(b), n = max(1, v.names.count), down = r.h > r.w
            let lines = max(1, Int(Self.number(b["num_lines_presentation"]) ?? 1)), per = down ? 1 : (n + lines - 1) / lines, rows = (n + per - 1) / per
            let w = r.w / Double(per), h = r.h / Double(rows)
            return v.names.enumerated().map { i, s in
                let c = (x: r.x + Double(i % per) * w, y: r.y + Double(i / per) * h, w: max(1, w - 1), h: max(1, h - 1)), on = i == v.index
                return Self.box(c, color(on ? ["activebgoncolor", "bgoncolor"] : ["activebgcolor", "bgcolor"], on ? "#ffad56" : "#1e1e1e"))
                    + Self.text(Self.fit(s, c.w, size), c.x + c.w / 2, c.y + c.h / 2, min(size, h * 0.8), color([on ? "textoncolor" : "textcolor"], on ? "#101010" : "#c8c8c8"))
            }.joined()
        case "live.menu", "umenu":
            let items = (b["items"] as? [Any])?.compactMap { $0 as? String }.filter { $0 != "," } ?? [], v = Self.value(b)
            let s = v.names.isEmpty ? items.first ?? "" : v.text, x = r.x + r.w - 6
            return Self.box(r, color(["lcdbgcolor", "bgcolor"], "#1e1e1e"), line: "#111") + Self.text(Self.fit(s, r.w - 14, size), r.x + 4, mid, size, color(["textcolor", "lcdcolor"], "#c8c8c8"), anchor: 0)
                + ##"<path d="M\##(Self.f(x - 3)) \##(Self.f(mid - 2))h6l-3 4z" fill="#c8c8c8"/>"##
        case "live.numbox", "number", "flonum":
            let v = Self.value(b)
            return Self.box(r, color(["lcdbgcolor", "bgcolor"], "#1e1e1e"), line: color(["bordercolor"], "#111")) + Self.text(Self.fit(v.text, r.w, size), center, mid, size, color(["textcolor", "lcdcolor"], "#c8c8c8"))
        case "live.toggle", "toggle", "led":
            if r.w > 60, r.h > 60 { drawn -= 1; return "" }           // a clickable area over the whole face, not a switch to see
            return Self.box(r, Self.value(b).share > 0.5 ? color(["activebgoncolor", "bgoncolor", "oncolor"], "#ffad56") : color(["activebgcolor", "bgcolor", "offcolor"], "#1e1e1e"), radius: 1, line: color(["bordercolor"], "#111"))
        case "live.button", "button":
            return Self.box(r, color(["activebgcolor", "bgcolor"], "#1e1e1e"), radius: min(r.w, r.h) / 2, line: color(["bordercolor"], "#111"))
        case "live.slider", "slider", "pictslider", "live.gain~":
            let s = Self.value(b).share, c = color(["slidercolor", "tricolor"], "#6dd7ff")
            return r.w > r.h ? Self.box((r.x, mid - 1, r.w, 2), "#1a1a1a") + Self.box((r.x + s * max(0, r.w - 5), mid - 4, 5, 8), c, radius: 1)
                             : Self.box((center - 1, r.y, 2, r.h), "#1a1a1a") + Self.box((center - 4, r.y + (1 - s) * max(0, r.h - 5), 8, 5), c, radius: 1)
        case "fpic", "pictctrl":
            if let i = image(b["pic"] as? String ?? b["name"] as? String, r) { return i }
            drawn -= 1
            return ""
        case "message", "textedit":
            return Self.box(r, color(["bgcolor"], "#1e1e1e"), radius: 2) + Self.text(Self.fit(b["text"] as? String ?? "", r.w, size), r.x + 4, mid, size, color(["textcolor"], "#c8c8c8"), anchor: 0)
        case "jsui", "multislider", "live.step", "live.grid", "function", "waveform~", "live.scope~", "scope~", "levelmeter~", "live.meter~", "jit.pwindow", "plot~", "spectroscope~":
            drawn -= 1
            return Self.box(r, "rgba(0,0,0,.22)", radius: 2)
        default:                                                    // clickable areas, hints, objects without a face
            drawn -= 1
            return ""
        }
    }
}
