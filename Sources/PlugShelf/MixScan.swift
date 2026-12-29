import Foundation

/// Only exposes structure and timed listening. The web client cannot send arbitrary Live commands.
final class MixScan {
    typealias Row = [String:Any]
    struct Failure: LocalizedError {
        let message: String
        init(_ text:String) { message = text }
        var errorDescription: String? { message }
    }
    private let lock = NSLock()
    private var running = false, report = "", fingerprint = ""
    private var result: Row = [:]
    private var job = 0
    private var offers = [Row](), revision = "", section = ""

    func status(_ body: Row) -> Row {
        lock.lock(); defer { lock.unlock() }
        if let text = body["report"] as? String, let key = body["fingerprint"] as? String {
            report = String(text.prefix(32000)); fingerprint = key
            section = String((body["section"] as? String ?? "").prefix(100))
            offers = Array((body["offers"] as? [Row] ?? []).prefix(128))
            revision = UUID().uuidString
        }
        if body["plans"] as? Bool == true {
            return ["busy":running,"fingerprint":fingerprint,"revision":revision,"section":section,"offers":offers]
        }
        return ["busy":running,"job":job,"out":result,"report":report,"fingerprint":fingerprint]
    }

    func layout(_ full:Bool) throws -> Row {
        var s = try send(["cmd":"state"])
        let ids = (s["tracks"] as? [Row] ?? []).compactMap { $0["id"] as? String }.filter { Int($0) != nil }
        if full {
            var clips = [String:Row]()
            for start in stride(from:0,to:ids.count,by:10) {
                let part = try send(["cmd":"state","params_for":Array(ids.dropFirst(start).prefix(10))])
                guard part["fingerprint"] as? String == s["fingerprint"] as? String else { throw Failure("Set changed. Refresh.") }
                for t in part["tracks"] as? [Row] ?? [] where t["clips"] != nil {
                    clips[t["id"] as! String] = ["clips":t["clips"]!,"session":(t["session_clips"] as? [Row] ?? []).count]
                }
            }
            s["details"] = clips
        }
        return s.filter { ["tracks","details","tempo","locators","signature","loop","playing","selected_track","song_end_bar","fingerprint","bar","ok"].contains($0.key) }
    }

    func start(_ b: Row, _ listen:Listen) -> Row {
        lock.lock(); defer { lock.unlock() }
        guard !running, let id = b["id"] as? String, let fp = b["fingerprint"] as? String,
              !["running","waiting"].contains(listen.status(from:0,run:-1)["state"] as? String ?? "") else { return ["ok":false] }
        running = true; job += 1; result = [:]
        DispatchQueue.global(qos:.userInitiated).async { [self] in
            var out: Row
            do { out = try capture(id,fp,b["bar"] as? Int,b["bars"] as? Int,listen) }
            catch { out = ["error":error.localizedDescription] }
            lock.lock(); result = out; running = false; lock.unlock()
        }
        return ["ok":true,"job":job]
    }

    private func capture(_ id:String,_ fp:String,_ bar:Int?,_ bars:Int?,_ l:Listen) throws -> Row {
        let s = try layout(false), tracks = s["tracks"] as? [Row] ?? []
        guard fp == s["fingerprint"] as? String, !tracks.contains(where:{$0["solo"] as? Bool == true}),
              let t = tracks.first(where:{$0["id"] as? String == id}),
              id == "M" || Int(id) != nil, t["mute"] as? Bool != true else { throw Failure("Refresh set and clear solos first.") }
        var a: Row = ["op":"hear","tracks":id == "M" ? [] : [id],"bars":8]
        if let bar {
            guard bar > 0, bar < 100000, s["playing"] as? Bool == false else { throw Failure("Stop playback for an arrangement pass.") }
            a["bar"] = bar
        } else if s["playing"] as? Bool != true { throw Failure("Play a repeating section first.") }
        var cutoff:Double?
        if let bars {
            guard bar != nil, (1...128).contains(bars), let tempo = s["tempo"] as? Double,
                  let signature = s["signature"] as? String else { throw Failure("Invalid section.") }
            let sig = signature.split(separator:"/").compactMap { Double($0) }
            guard sig.count == 2, sig[1]>0, tempo>0 else { throw Failure("Invalid tempo or meter.") }
            let seconds = Double(bars)*240*sig[0]/sig[1]/tempo
            guard seconds >= 3, seconds < 898 else { throw Failure("Section too short or too long.") }
            a["bars"] = bars
            cutoff = seconds
        }
        let source:Row = ["id":id,"name":t["name"] ?? id,"kind":t["kind"] ?? "mix"]
        l.startLive(source:source,held:true)
        func state() -> Row { l.status(from:0,run:-1) }
        let n = state()["run"] as? Int
        func mine() -> Bool { state()["run"] as? Int == n }
        defer { if mine(), ["running","waiting"].contains(state()["state"] as? String ?? "") { l.stop() } }
        for _ in 0..<80 {
            if state()["ready"] as? Bool == true || state()["state"] as? String == "error" { break }
            Thread.sleep(forTimeInterval:0.1)
        }
        guard mine(), state()["ready"] as? Bool == true else { throw Failure(state()["msg"] as? String ?? "Audio unavailable") }
        // Exclude the switch and let short effect tails decay before measuring.
        DispatchQueue.global().asyncAfter(deadline:.now()+0.85) {
            if l.status(from:0,run:-1)["run"] as? Int == n { l.hold(false,from:true) }
        }
        // Older Live bridges play at least 14 s. Keep the next section out of this window.
        if let cutoff {
            DispatchQueue.global().asyncAfter(deadline:.now()+cutoff) {
                if l.status(from:0,run:-1)["run"] as? Int == n { l.hold(true) }
            }
        }
        let done = try send(["cmd":"run","actions":[a],"fingerprint":fp],timeout:930)
        guard mine() else { throw Failure("Measurement replaced.") }
        if state()["state"] as? String == "running" { l.stop() }
        for _ in 0..<50 {
            let r = state()
            if r["run"] as? Int != n || r["state"] as? String == "waiting" { break }
            if let d = r["result"] as? Row { return ["data":d,"run":n ?? -1,"pass":done["done"] ?? []] }
            Thread.sleep(forTimeInterval:0.1)
        }
        return ["silent":true]
    }

    private var infoPath: String {
        ProcessInfo.processInfo.environment["GROOVEPILOT_INFO"]
            ?? NSHomeDirectory() + "/Library/Application Support/GroovePilot/bridge.json"
    }

    private func send(_ request: Row, timeout: Int = 15) throws -> Row {
        let offline = Failure("Ableton is not connected.")
        guard let d = FileManager.default.contents(atPath: infoPath),
              let info = try? JSONSerialization.jsonObject(with: d) as? Row,
              let port = info["port"] as? Int, let token = info["token"] as? String else { throw offline }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw offline }
        defer { close(fd) }
        var tv = timeval(tv_sec: timeout, tv_usec: 0), one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = in_port_t(UInt16(truncatingIfNeeded: port)).bigEndian
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        let rc = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard rc == 0 else { throw offline }
        var req = request
        req["token"] = token
        req["lang"] = "en"
        let out = try JSONSerialization.data(withJSONObject: req) + Data([10])
        var sent = 0
        while sent < out.count {
            let n = out.withUnsafeBytes { Darwin.send(fd, $0.baseAddress! + sent, out.count - sent, 0) }
            guard n > 0 else { throw offline }
            sent += n
        }
        var data = Data(), buf = [UInt8](repeating: 0, count: 65536)
        while data.last != 10 {
            let n = recv(fd, &buf, buf.count, 0)
            guard n > 0 else { throw Failure("Live timed out.") }
            data.append(contentsOf: buf[0..<n])
        }
        guard let r = try JSONSerialization.jsonObject(with: data) as? Row else { throw offline }
        if r["ok"] as? Bool != true { throw Failure(r["error"] as? String ?? "Live unavailable") }
        return r
    }
}
