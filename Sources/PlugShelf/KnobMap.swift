import AppKit
import CPlugHost

/// `PlugShelf --knobs VST3 <bundle path> <class name> <uid> <out.json>`
///
/// Helper process: finds where each parameter sits in a plugin's editor. Some editors answer that themselves; for the
/// others every parameter is turned once and turned back, and what changed in the picture is its knob. No mouse click is
/// ever sent, so nothing in the editor is opened or pressed. The result holds a picture and one box per parameter.
enum KnobMap {
    static let version = 2
    static let cell = 8                 // pixels of the 720 px wide picture
    static let budget = 30.0            // seconds of turning; what is left then has no place in the picture

    /// The picture in small, grey values, for comparing.
    struct Shot { let w: Int, h: Int, px: [UInt8] }

    static func shot(_ img: CGImage, width: Int = 720) -> Shot {
        let w = min(width, img.width), h = max(1, img.height * w / img.width)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        if let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            c.interpolationQuality = .medium
            c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return Shot(w: w, h: h, px: px)
    }

    /// The cells in which two pictures differ.
    static func changed(_ a: Shot, _ b: Shot) -> Set<Int>? {
        guard a.w == b.w, a.h == b.h else { return nil }
        let cols = (a.w + cell - 1) / cell
        var n = [Int](repeating: 0, count: cols * ((a.h + cell - 1) / cell))
        a.px.withUnsafeBufferPointer { p in b.px.withUnsafeBufferPointer { q in
            for y in 0..<a.h { for x in 0..<a.w {
                let i = (y * a.w + x) * 4
                if abs(Int(p[i]) - Int(q[i])) + abs(Int(p[i + 1]) - Int(q[i + 1])) + abs(Int(p[i + 2]) - Int(q[i + 2])) > 40 { n[y / cell * cols + x / cell] += 1 }
            } }
        } }
        return Set(n.indices.filter { n[$0] >= 2 })
    }

    /// "Band 3", "osc2" …: parameters that belong together and are often drawn as one point.
    static func family(_ title: String) -> String? {
        title.range(of: #"^\D{0,24}[a-z]\D{0,3}\d+"#, options: [.regularExpression, .caseInsensitive]).map { String(title[$0]).lowercased() }
    }

    /// One box per parameter from the cells it changed. A curve, a meter or a display that many parameters move says little:
    /// a cell counts the less, the more parameters share it, and the connected area that counts most is the knob.
    static func boxes(_ found: [UInt32: Set<Int>], titles: [UInt32: String] = [:], cols: Int, rows: Int) -> [UInt32: (x: Int, y: Int, w: Int, h: Int)] {
        func areas(_ all: Set<Int>) -> [Set<Int>] {
            var left = all, out: [Set<Int>] = []
            while let start = left.first {
                var area: Set<Int> = [], todo = [start]
                left.remove(start)
                while let c = todo.popLast() {
                    area.insert(c)
                    for dy in -1...1 { for dx in -1...1 {
                        let x = c % cols + dx, y = c / cols + dy
                        if x >= 0, x < cols, y >= 0, y < rows, left.remove(y * cols + x) != nil { todo.append(y * cols + x) }
                    } }
                }
                out.append(area)
            }
            return out
        }
        // a large area is a display, not a knob
        func box(_ area: Set<Int>) -> (x: Int, y: Int, w: Int, h: Int)? {
            let xs = area.map { $0 % cols }, ys = area.map { $0 / cols }
            let b = (x: xs.min()!, y: ys.min()!, w: xs.max()! - xs.min()! + 1, h: ys.max()! - ys.min()! + 1)
            return b.w * b.h * 6 < cols * rows ? b : nil
        }
        // a bypass that greys out the whole editor says nothing about a place
        let cells = found.filter { $0.value.count * 5 < cols * rows * 3 }
        var shared: [Int: Int] = [:]
        // a bypass that only darkens the knobs takes nothing away from them
        let bypass = Set(cells.keys.filter { (titles[$0] ?? "").range(of: "bypass", options: .caseInsensitive) != nil })
        for (id, s) in cells where !bypass.contains(id) { for c in s { shared[c, default: 0] += 1 } }
        for id in bypass { for c in cells[id]! where shared[c] == nil { shared[c] = 1 } }
        var out: [UInt32: (x: Int, y: Int, w: Int, h: Int)] = [:]
        for (id, all) in cells {
            var best = (score: 0.0, box: (x: 0, y: 0, w: 0, h: 0))
            for area in areas(all) {
                let size = Double(min(area.count, 4)), own = area.reduce(0.0) { $0 + 1 / pow(Double(shared[$1]!), 2) } / Double(area.count)
                if own > 0.12, own * size > best.score, let b = box(area) { best = (own * size, b) }
            }
            if best.score > 0 { out[id] = best.box }
        }
        // the point of an EQ band is moved by all of the band's parameters: it is where most of their changes meet
        for (name, ids) in Dictionary(grouping: cells.keys.filter { out[$0] == nil }, by: { family(titles[$0] ?? "") ?? "" }) where !name.isEmpty && ids.count > 2 {
            // gain, frequency and the switch take the point away from where it is; slope or Q only bend the curve
            let movers = cells.keys.filter { id in let t = titles[id] ?? ""; return family(t) == name && t.range(of: #"gain|freq|used|enabled?$|state|active"#, options: [.regularExpression, .caseInsensitive]) != nil }
            let asked = movers.count > 1 ? movers : ids
            var here: [Int: Int] = [:]
            for id in asked { for c in cells[id]! { here[c, default: 0] += 1 } }
            var ours: [Int: Int] = [:]
            for (id, s) in cells where family(titles[id] ?? "") == name { for c in s { ours[c, default: 0] += 1 } }
            for part in [0.95, 0.75, 0.6] {
                let core = Set(here.filter { Double($0.value) >= part * Double(asked.count) }.keys)
                // the common curve is moved by the other bands too, the point by this one alone
                let own = { (area: Set<Int>) in area.reduce(0.0) { $0 + Double(ours[$1]!) / Double(shared[$1]!) } / Double(area.count) }
                guard let (_, b, point) = areas(core).filter({ $0.count > 1 }).compactMap({ a in box(a).map { (own(a), $0, a) } }).filter({ $0.0 > 0.25 })
                    .max(by: { ($0.0, -$0.1.w * $0.1.h) < ($1.0, -$1.1.w * $1.1.h) }) else { continue }
                for id in ids { out[id] = b }
                // a stray piece of the curve is no place of its own when the parameter moves the point as well
                for (id, s) in cells where family(titles[id] ?? "") == name && s.intersection(point).count * 2 > point.count { out[id] = b }
                break
            }
        }
        return out
    }

    /// The control itself from the pixels it changed in several positions: usually the pointer here and there. Of its pieces those count together
    /// that make up a knob or a fader; a value written beside it and a display do not belong to it. `mask`: w × h, true where something changed.
    /// The most likely first, and only those about as likely.
    static func control(_ mask: [Bool], w: Int, h: Int) -> [CGRect] {
        var seen = mask.map { !$0 }, pieces: [(n: Int, x0: Int, y0: Int, x1: Int, y1: Int)] = []
        for start in mask.indices where !seen[start] {
            var todo = [start], p = (n: 0, x0: w, y0: h, x1: 0, y1: 0)
            seen[start] = true
            while let i = todo.popLast() {
                let x = i % w, y = i / w
                p = (p.n + 1, min(p.x0, x), min(p.y0, y), max(p.x1, x + 1), max(p.y1, y + 1))
                for yy in max(0, y - 2)...min(h - 1, y + 2) { for xx in max(0, x - 2)...min(w - 1, x + 2) where !seen[yy * w + xx] { seen[yy * w + xx] = true; todo.append(yy * w + xx) } }
            }
            if p.n > 2 { pieces.append(p) }
        }
        pieces = Array(pieces.sorted { $0.n > $1.n }.prefix(10))
        var found: [(score: Double, box: CGRect)] = []
        for set in 1..<(1 << pieces.count) {
            var b = (n: 0, x0: w, y0: h, x1: 0, y1: 0)
            for (i, p) in pieces.enumerated() where set >> i & 1 == 1 { b = (b.n + p.n, min(b.x0, p.x0), min(b.y0, p.y0), max(b.x1, p.x1), max(b.y1, p.y1)) }
            let bw = Double(b.x1 - b.x0), bh = Double(b.y1 - b.y0), long = max(bw, bh)
            // too large, or a few dots far apart
            if bw * bh * 6 > Double(w * h) || Double(b.n) < 0.05 * bw * bh { continue }
            let score = Double(b.n) / long.squareRoot() * (long > 1.25 * min(bw, bh) ? 0.6 : 1)
            found.append((score, CGRect(x: b.x0, y: b.y0, width: b.x1 - b.x0, height: b.y1 - b.y0)))
        }
        found.sort { $0.score > $1.score }
        return found.prefix { $0.score > 0.35 * found[0].score }.prefix(40).map(\.box)
    }

    /// Something that turns leaves the corners of its box empty; its circle then goes around the box.
    static func turning(_ box: CGRect, _ mask: [Bool], w: Int) -> CGRect? {
        let side = max(box.width, box.height)
        guard side >= 12, side <= 1.25 * min(box.width, box.height) else { return nil }
        var all = 0, out = 0
        let r = side / 2, cx = box.midX, cy = box.minY + r
        for y in Int(box.minY)..<Int(box.maxY) { for x in Int(box.minX)..<Int(box.maxX) where mask[y * w + x] {
            all += 1
            if hypot(Double(x) + 0.5 - cx, Double(y) + 0.5 - cy) > r * 1.06 { out += 1 }
        } }
        return out * 40 < all ? CGRect(x: cx - r, y: cy - r, width: side, height: side) : nil
    }

    /// The rim of a round knob: the clearest circle around everything that moved. nil when there is none (a button, a list, a fader).
    static func rim(_ box: CGRect, luma: [Double], w: Int, h: Int) -> CGRect? {
        let side = max(box.width, box.height)
        guard side >= 8, side <= 1.45 * min(box.width, box.height) else { return nil }
        let turns = (0..<48).map { (cos(Double($0) * .pi / 24), sin(Double($0) * .pi / 24)) }
        var best = (score: 0.0, x: 0.0, y: 0.0, r: 0.0)
        // the pointer leaves out the bottom, so the middle is there or a little lower
        for dy in stride(from: -0.1, through: 0.3, by: 0.05) { for dx in stride(from: -0.1, through: 0.1, by: 0.05) {
            let x = box.midX + dx * side, y = box.midY + dy * side
            for r in stride(from: 0.46 * side, through: 0.85 * side, by: 0.5) {
                var steps: [Double] = []
                for (c, s) in turns {
                    let ax = Int(x + (r - 1.2) * c), ay = Int(y + (r - 1.2) * s), bx = Int(x + (r + 1.2) * c), by = Int(y + (r + 1.2) * s)
                    guard ax >= 0, ay >= 0, bx >= 0, by >= 0, ax < w, bx < w, ay < h, by < h else { steps.append(0); continue }
                    steps.append(abs(luma[ay * w + ax] - luma[by * w + bx]))
                }
                // most of the way round, not one bright spot
                steps.sort()
                let score = steps[16] * (1 - 0.35 * (r / (0.5 * side) - 1)) - 8 * (abs(dx) + abs(dy - 0.05))
                if score > best.score { best = (score, x, y, r) }
            }
        } }
        return best.score > 5 ? CGRect(x: best.x - best.r, y: best.y - best.r, width: 2 * best.r, height: 2 * best.r) : nil
    }

    // MARK: asked from the app

    static let dir: URL = {
        let u = Paths.support.appendingPathComponent("knobs", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    private static let lock = NSLock()
    private static var current: Process?, background: [Process] = []

    private static func file(_ p: Plugin) -> URL { dir.appendingPathComponent(RackBuilder.cacheKey(p) + ".json") }
    static func giveUp(_ p: Plugin) { FileManager.default.createFile(atPath: file(p).appendingPathExtension("failed").path, contents: nil) }
    static func forgetFailure(_ p: Plugin) { try? FileManager.default.removeItem(at: file(p).appendingPathExtension("failed")) }
    static func stopQuiet() { lock.lock(); background.forEach { $0.terminate() }; background = []; lock.unlock() }

    /// The map of one plugin, from the cache or measured now. A new question ends the one before: only the open plugin counts.
    /// `quiet`: for the study in the background, which neither ends a question nor is ended by one.
    /// `inFront`: the user is there to answer what the plugin asks, so its window is seen and has more time.
    static func find(_ p: Plugin, quiet: Bool = false, inFront: Bool = false) -> [String: Any]? {
        let file = file(p), failed = file.appendingPathExtension("failed")
        func read() -> [String: Any]? {
            guard let d = try? Data(contentsOf: file), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], (o["v"] as? NSNumber)?.intValue == version else { return nil }
            return o
        }
        if let o = read() { return o }
        if RackBuilder.failedRecently(failed) || UADCheck.asleep(p) { return nil }
        let proc = Process(), done = DispatchSemaphore(value: 0)
        proc.executableURL = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0])
        proc.arguments = ["--knobs", "VST3", p.path, p.liveName, p.uid, file.path] + (inFront ? ["front"] : [])
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        proc.terminationHandler = { _ in done.signal() }
        lock.lock()
        if quiet { proc.qualityOfService = .utility } else { current?.terminate() }
        guard (try? proc.run()) != nil else { lock.unlock(); return nil }
        if quiet { background.append(proc) } else { current = proc }
        lock.unlock()
        let late = done.wait(timeout: .now() + (inFront ? 110 : 75)) == .timedOut
        if late { kill(proc.processIdentifier, SIGKILL) }
        lock.lock()
        let ended = proc !== current && !background.contains(proc)
        if proc === current { current = nil }
        background.removeAll { $0 === proc }
        lock.unlock()
        if let o = read() { return o }
        if !ended, CaptureMode.screenReady { giveUp(p) }
        return nil
    }

    // MARK: in the helper process

    private static func set(_ h: UnsafeMutableRawPointer, _ l: [(UInt32, Double)]) {
        for (id, v) in l { ph_vst3_param_set(h, id, v) }
        ph_vst3_run(h, l.map(\.0), l.map(\.1), Int32(l.count))
    }

    /// An equalizer that starts empty shows no points: its first bands are switched on, side by side.
    private static func openBands(_ h: UnsafeMutableRawPointer, _ params: [[String: Any]]) {
        let bands = Array(RackBuilder.offBands(params).prefix(6))
        for (i, b) in bands.enumerated() {
            let lo = (b.sw["pmin"] as? Double) ?? 0, hi = (b.sw["pmax"] as? Double) ?? 1
            var l = [(RackBuilder.pid(b.sw), hi > lo ? (RackBuilder.onValue(b.sw) - lo) / (hi - lo) : 1)]
            for p in params {
                guard let t = p["title"] as? String, t.hasPrefix(b.head), t.hasSuffix(b.tail) else { continue }
                let name = t.dropFirst(b.head.count).dropLast(b.tail.count).lowercased(), n = Double(bands.count)
                if name.range(of: #"^(freq|center)"#, options: .regularExpression) != nil { l.append((RackBuilder.pid(p), 0.15 + 0.7 * (Double(i) + 0.5) / n)) }
                if name.hasPrefix("low crossover") { l.append((RackBuilder.pid(p), Double(i) / n)) }
                if name.hasPrefix("high crossover") { l.append((RackBuilder.pid(p), Double(i + 1) / n)) }
                if name == "gain" { l.append((RackBuilder.pid(p), i % 2 == 0 ? 0.6 : 0.4)) }
            }
            set(h, l)
            CaptureMode.pump(0.05)
        }
        CaptureMode.pump(bands.isEmpty ? 0 : 0.5)
    }

    static func run(_ h: UnsafeMutableRawPointer, to out: URL) -> Never {
        var ids = [(id: UInt32, cur: Double, title: String)](), params: [[String: Any]] = []
        var title = [CChar](repeating: 0, count: 512), units = [CChar](repeating: 0, count: 128)
        for i in 0..<min(Int(ph_vst3_param_count(h)), 3000) {
            var id: UInt32 = 0, def = 0.0, steps: Int32 = 0, flags: Int32 = 0
            guard ph_vst3_param_info(h, Int32(i), &id, &title, 512, &units, 128, &def, &steps, &flags) != 0 else { continue }
            let cur = ph_vst3_param_value(h, id), t = String(cString: title)
            ph_vst3_param_text(h, id, cur, &units, 128)
            params.append(["id": id, "title": t, "flags": Int(flags), "steps": Int(steps), "cur": cur, "text": String(cString: units), "pmin": ph_vst3_to_plain(h, id, 0), "pmax": ph_vst3_to_plain(h, id, 1)])
        }
        // behind everything: it is drawn all the same, and nobody has to look at it
        if CommandLine.arguments.last != "front" {
            CaptureMode.panel.level = NSWindow.Level(rawValue: -5)
            CaptureMode.panel.orderBack(nil)
        }
        CaptureMode.pump(1.5)
        params = RackBuilder.pickable(params)
        openBands(h, params)
        ids = params.map { p in let id = RackBuilder.pid(p); return (id, ph_vst3_param_value(h, id), p["title"] as? String ?? "") }
        var base: Shot?, picture: CGImage?
        for _ in 0..<12 {
            guard let img = CaptureMode.grab(small: true) else { CaptureMode.pump(0.4); continue }
            let s = shot(img)
            if let b = base, !CaptureMode.blank(CaptureMode.signature(img)), let d = changed(b, s), d.count * 50 < s.w * s.h / cell / cell { base = s; picture = CaptureMode.grab() ?? img; break }
            base = s
            CaptureMode.pump(0.4)
        }
        guard var base, var picture else { CaptureMode.fail("The window stayed empty") }
        let cols = (base.w + cell - 1) / cell, rows = (base.h + cell - 1) / cell

        // what moves by itself: meters, analyzers, animations
        var noise: Set<Int> = []
        for _ in 0..<4 {
            noise = []
            var last: CGImage?
            for _ in 0..<6 { ph_vst3_run(h, nil, nil, 0); CaptureMode.pump(0.08); if let g = CaptureMode.grab(small: true), let d = changed(base, shot(g)) { noise.formUnion(d); last = g } }
            // that much is no meter: the editor was only now drawn completely, or its preset loaded, so this is where it starts from
            guard noise.count * 30 > cols * rows, let last else { break }
            base = shot(last)
            picture = CaptureMode.grab() ?? last
        }

        // editors that answer it themselves
        var told: [UInt32: Set<Int>] = [:]
        let view = CaptureMode.container.bounds.size, known = Set(ids.map(\.id))
        for r in 0..<rows { for c in 0..<cols {
            var id: UInt32 = 0
            let x = (Double(c) + 0.5) * Double(cell) / Double(base.w) * view.width, y = (Double(r) + 0.5) * Double(cell) / Double(base.h) * view.height
            if ph_vst3_param_at(h, Int32(x), Int32(y), &id) != 0, known.contains(id) { told[id, default: []].insert(r * cols + c) }
        } }

        typealias Knob = (id: UInt32, cur: Double, title: String)
        var cells: [UInt32: Set<Int>] = [:]
        let start = Date()
        func late() -> Bool { Date().timeIntervalSince(start) > budget }
        func diff() -> Set<Int>? { CaptureMode.grab(small: true).flatMap { changed(base, shot($0)) }?.subtracting(noise) }
        func turn(_ l: [Knob], _ to: (Knob) -> Double) { set(h, l.map { ($0.id, to($0)) }) }
        /// Turns these to one end and says what changed.
        func look(_ l: [Knob]) -> Set<Int> {
            turn(l) { $0.cur < 0.5 ? 1 : 0 }
            var hit: Set<Int> = []
            for _ in 0..<2 {
                CaptureMode.pump(0.05)
                hit = diff() ?? []
                if !hit.isEmpty { CaptureMode.pump(0.04); hit = diff() ?? hit; break }
            }
            // the other end too, so that the box holds the whole knob and not only the side the pointer went to
            if let k = l.first, l.count == 1, !hit.isEmpty, k.cur > 0.05, k.cur < 0.95 {
                turn(l) { $0.cur < 0.5 ? 0 : 1 }
                CaptureMode.pump(0.09)
                hit.formUnion(diff() ?? [])
            }
            turn(l) { $0.cur }
            guard !hit.isEmpty else { return hit }
            for k in 0..<6 {
                CaptureMode.pump(0.04)
                guard let g = CaptureMode.grab(small: true) else { continue }
                let s = shot(g)
                if let d = changed(base, s), d.subtracting(noise).isEmpty { break }
                if k == 5, s.w == base.w, s.h == base.h { base = s }       // it does not go back completely
            }
            return hit
        }
        /// Most parameters of a large plugin stand on pages that are not open: many are turned at once, and only a group that changes something is taken apart.
        func search(_ l: [Knob]) -> Bool {
            if late() { return false }
            let hit = look(l)
            if hit.isEmpty { return false }
            if l.count == 1 { cells[l[0].id] = hit } else { _ = search(Array(l[..<(l.count / 2)])); _ = search(Array(l[(l.count / 2)...])) }
            return true
        }
        var rest = ids.filter { told[$0.id] == nil }[...], size = rest.count > 60 ? 8 : 1
        while !rest.isEmpty, !late() {
            let group = Array(rest.prefix(size))
            rest = rest.dropFirst(size)
            size = search(group) ? max(1, size / 2) : min(64, size * 2)
        }
        let titles = Dictionary(ids.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        var all = boxes(cells, titles: titles, cols: cols, rows: rows)
        let sure = boxes(told, titles: titles, cols: cols, rows: rows)
        // an editor that says where a band's frequency is has said where the band's point is
        for (id, b) in sure where (titles[id] ?? "").range(of: "freq", options: .caseInsensitive) != nil {
            guard let name = family(titles[id]!) else { continue }
            for other in cells.keys where family(titles[other] ?? "") == name { all[other] = b }
        }
        all.merge(sure) { $1 }

        // now the exact outline: each control through several positions, compared pixel by pixel
        var shared: [Int: Int] = [:], exact: [UInt32: (box: CGRect, round: Bool)] = [:]
        for (id, s) in cells where (titles[id] ?? "").range(of: "bypass", options: .caseInsensitive) == nil { for c in s { shared[c, default: 0] += 1 } }
        let luma = stride(from: 0, to: base.px.count, by: 4).map { 0.3 * Double(base.px[$0]) + 0.59 * Double(base.px[$0 + 1]) + 0.11 * Double(base.px[$0 + 2]) }
        let steps = Dictionary(params.map { (RackBuilder.pid($0), $0["steps"] as? Int ?? 0) }, uniquingKeysWith: { a, _ in a }), fine = Date()
        var places: [[Int]: Int] = [:]
        for b in all.values { places[[b.x, b.y, b.w, b.h], default: 0] += 1 }
        for k in ids where cells[k.id] != nil && sure[k.id] == nil && Date().timeIntervalSince(fine) < 15 {
            // the point of a band stands for several
            guard let b = all[k.id], places[[b.x, b.y, b.w, b.h]]! < 3, cells[k.id]!.count * 4 < cols * rows else { continue }
            var mask = [Bool](repeating: false, count: base.w * base.h)
            let n = steps[k.id].map { $0 > 0 ? min($0, 8) : 6 } ?? 6
            for i in 0...n where abs(Double(i) / Double(n) - k.cur) > 0.02 {
                set(h, [(k.id, Double(i) / Double(n))])
                CaptureMode.pump(0.04)
                guard let g = CaptureMode.grab(small: true) else { continue }
                let s = shot(g)
                guard s.w == base.w, s.h == base.h else { break }
                for y in 0..<s.h { for x in 0..<s.w {
                    let p = 4 * (y * s.w + x), c = y / cell * cols + x / cell
                    if !mask[y * s.w + x], !noise.contains(c), shared[c] ?? 0 < 3, abs(Int(s.px[p]) - Int(base.px[p])) + abs(Int(s.px[p + 1]) - Int(base.px[p + 1])) + abs(Int(s.px[p + 2]) - Int(base.px[p + 2])) > 60 { mask[y * s.w + x] = true }
                } }
            }
            set(h, [(k.id, k.cur)])
            CaptureMode.pump(0.04)
            let likely = control(mask, w: base.w, h: base.h)
            guard let first = likely.first else { continue }
            let r = n > 2 ? likely.lazy.compactMap { rim($0, luma: luma, w: base.w, h: base.h) }.first ?? turning(first, mask, w: base.w) : nil
            exact[k.id] = (r ?? first.insetBy(dx: -2, dy: -2), r != nil)
        }

        for (id, b) in sure where steps[id] != 1 {
            if let r = rim(CGRect(x: b.x * cell, y: b.y * cell, width: b.w * cell, height: b.h * cell).insetBy(dx: Double(b.w * cell) * 0.08, dy: Double(b.h * cell) * 0.08), luma: luma, w: base.w, h: base.h) { exact[id] = (r, true) }
        }

        let rep = NSBitmapImageRep(cgImage: { () -> CGImage in
            let w = min(1100, picture.width), hh = picture.height * w / picture.width
            let c = CGContext(data: nil, width: w, height: hh, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.interpolationQuality = .high
            c.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: hh))
            return c.makeImage()!
        }())
        let (fw, fh) = (Double(base.w) / Double(cell), Double(base.h) / Double(cell))
        let json: [String: Any] = ["ok": true, "v": version, "image": rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])?.base64EncodedString() ?? "",
                                   "w": picture.width, "h": picture.height, "told": told.count, "moved": cells.count, "asked": ids.count, "seconds": Int(Date().timeIntervalSince(start)),
                                   "knobs": all.map { id, b -> [String: Any] in
                                       guard let e = exact[id] else { return ["id": id, "x": Double(b.x) / fw, "y": Double(b.y) / fh, "w": Double(b.w) / fw, "h": Double(b.h) / fh] }
                                       return ["id": id, "x": e.box.minX / Double(base.w), "y": e.box.minY / Double(base.h), "w": e.box.width / Double(base.w), "h": e.box.height / Double(base.h), "round": e.round]
                                   }]
        guard let d = try? JSONSerialization.data(withJSONObject: json), (try? d.write(to: out, options: .atomic)) != nil else { CaptureMode.fail("Cannot save") }
        print("PLUGSHELF-OK \(all.count) of \(ids.count), told \(told.count), moved \(cells.count), \(Int(Date().timeIntervalSince(start))) s")
        fflush(stdout)
        _exit(0)       // not exit: some plugins crash on the way out
    }
}
