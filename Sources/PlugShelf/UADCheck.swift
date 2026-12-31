import Foundation
import IOKit
import Security

/// Finds Universal Audio plugins that are installed only as demos. Every UAD software update installs the whole
/// DSP catalogue again, licensed or not.
///
/// Two live sources, both on this Mac (nothing is sent anywhere, no licence is changed):
/// - UA Connect's local service (127.0.0.1:4793) lists every installed UAD plugin with its exact name, its plugin
///   id and the name of its licence, and the licences of the native (UADx) plugins.
/// - UA's own "UAD Meter & Control Panel -gsp -quit" writes the DSP authorisations of the connected Apollo/UAD-2
///   hardware. It runs with a temporary home folder, so an old profile can never be used by mistake.
///
/// Rule: only what Universal Audio itself calls a demo that is not running may go. Anything missing, unclear or
/// contradictory stays. Three kinds of files are looked at:
/// - `daw`: what Live and other DAWs load (VST3, VST, AU, AAX),
/// - `dsp`: the same DSP plugin once more inside the UAD software, used by the UAD Console,
/// - `engine`: the native plugins' own packages, which UA Connect installs and uninstalls.
/// Parts of the UAD software itself (input strips, "UAD Internal", its apps) are never offered.
final class UADCheck {
    // MARK: data

    /// One plugin as UA Connect describes it.
    struct Product: Equatable {
        var id: String                  // "uad_neve_1081", "uaudio_emt_140"
        var dsp: Bool                   // runs on Apollo/UAD-2 hardware (else native/UADx)
        var name: String                // exactly the plugin's file name for DSP plugins
        var codes: Set<String>          // last part of the bundle identifier
        var licenceName: String         // the line in the hardware's list of authorisations
        var nativeId: String            // the native product with the same licence id, if there is one
        var state: String               // native plugins: full_active, not_wrapped (free), demo_expired …
        var needsLicence: Bool
        var collection: String
        var owned: Bool                 // a deposited full licence
        var path = ""                   // the product's file inside the UAD software
        var forDAW = true               // there is a DAW version too
        var category = ""               // UA's own sorting, e.g. "Equalizers"
    }
    enum Kind: String { case daw, dsp, engine }
    struct File: Equatable { var path: String; var bundleId: String; var signedByUA: Bool; var kind = Kind.daw }
    enum Verdict: String { case keep, demo, unsure, system }
    struct Item: Equatable { var path: String; var name: String; var verdict: Verdict; var why: String; var kind = Kind.daw; var bytes = 0
        var title = "", category = ""   // the product's own name and UA's sorting
        var product = ""                // the same for the DSP and the native version of a plugin
        var note = ""                   // "free" or "not activated"
    }
    struct Problem: Error, Equatable { var text: String; init(_ t: String) { text = t } }

    // MARK: decisions (no file access – see Tests/PlugShelfTests)

    /// An Apollo or UAD-2 on this Mac: the PCI maker's number that UA's own driver waits for.
    static var hardware: Bool { pci(maker: "1a00") }
    static func pci(maker: String) -> Bool {
        let match = IOServiceMatching("IOPCIDevice") as NSMutableDictionary
        match["IOPCIMatch"] = "0x0000\(maker)&0x0000ffff"
        let found = IOServiceGetMatchingService(kIOMainPortDefault, match)
        defer { if found != 0 { IOObjectRelease(found) } }
        return found != 0
    }
    /// Runs on the hardware, and there is none: every start would bring up "UAD plug-ins are disabled". The native ones are called UADx.
    static func asleep(_ p: Plugin, hardware: @autoclosure () -> Bool = UADCheck.hardware) -> Bool {
        p.vendor == "Universal Audio" && p.name.hasPrefix("UAD ") && !hardware()
    }

    static let noHardware = Problem("Please connect your Apollo audio interface or UAD-2 device and switch it on, then check again. PlugShelf reads your UAD licences from it.")

    /// "UAD Neve 1081 EQ : Demo not started" → name and status of every line in the authorisation section.
    static func authorisations(_ profile: String) throws -> [String: String] {
        var out: [String: String] = [:], inside = false
        for raw in profile.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.contains("UAD-2 Plug-in Authorizations") { inside = true; continue }
            guard inside else { continue }
            if line.lowercased().hasPrefix("no devices found") { throw noHardware }     // UAD 12 writes this line instead of a list
            if line.hasPrefix("---") { if out.isEmpty { continue } else { break } }
            guard let c = line.range(of: ":", options: .backwards) else { continue }
            let name = line[..<c.lowerBound].trimmingCharacters(in: .whitespaces)
            let status = line[c.upperBound...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, !status.isEmpty { out[name] = status }
        }
        let licensed = out.values.filter(isAuthorised).count
        if out.isEmpty { throw Problem("The UAD software returned no list of authorisations.") }
        if out.values.allSatisfy({ $0.lowercased().contains("no uad-2 devices") }) {
            throw noHardware
        }
        // a device that has not fetched its licences yet reports everything as a demo
        if licensed == 0 { throw Problem("The connected UAD device reports no licences at all. Register or sync it in UA Connect first.") }
        return out
    }

    static func isAuthorised(_ status: String) -> Bool { status.lowercased().hasPrefix("authorized") }
    /// A demo that is running right now is not in this list on purpose: it can still be used.
    static func isIdleDemo(_ status: String) -> Bool { ["demo not started", "demo expired"].contains(status.lowercased()) }
    static func isIdleNativeDemo(_ state: String) -> Bool { ["demo_expired", "demo_available", "not_licensed"].contains(state) }

    static func decide(_ files: [File], products: [Product], authorisations auth: [String: String]) -> [Item] {
        var byId: [String: Product] = [:]
        for p in products { byId[p.id] = p }
        func nativeLicensed(_ p: Product?) -> Bool {
            guard let p else { return false }
            return p.owned || p.state == "full_active" || (p.state == "not_wrapped" && !p.needsLicence)
        }
        return files.map { f in
            let url = URL(fileURLWithPath: f.path)
            var stem = url.deletingPathExtension().lastPathComponent
            if stem.hasSuffix("(m)") { stem = String(stem.dropLast(3)).trimmingCharacters(in: .whitespaces) }   // mono versions
            func item(_ v: Verdict, _ why: String, note: String = "") -> Item { Item(path: f.path, name: stem, verdict: v, why: why, kind: f.kind, note: note) }
            func named(_ i: Item, _ p: Product) -> Item {
                var i = i
                i.title = p.name; i.category = p.category; i.product = p.dsp ? p.nativeId : p.id
                return i
            }
            /// The licence of the product a file belongs to.
            func judge(_ f: File, _ p: Product) -> Item {
                if p.dsp {
                    let status = auth[p.licenceName]
                    if let status, isAuthorised(status) { return item(.keep, "Licensed on your UAD hardware") }
                    // the same product is owned as a native plugin: the DSP version usually comes with it
                    if nativeLicensed(byId[p.nativeId]) { return item(.keep, "Licensed as a native plugin in UA Connect") }
                    guard let status else { return item(.unsure, "No licence information from the UAD hardware") }
                    guard isIdleDemo(status) else { return item(.unsure, "UAD hardware says: \(status)") }
                    guard f.signedByUA else { return item(.unsure, "Not signed by Universal Audio") }
                    return item(.demo, status)
                }
                if nativeLicensed(p) { return item(.keep, p.state == "not_wrapped" ? "Free – needs no licence" : "Licensed in UA Connect", note: p.state == "not_wrapped" ? "free" : "") }
                if nativeLicensed(byId[p.collection]) { return item(.keep, "Part of a collection you own") }
                let ownedAsDSP = products.contains { $0.dsp && $0.nativeId == p.id && isAuthorised(auth[$0.licenceName] ?? "") }
                if ownedAsDSP { return item(.keep, "You own the DSP version – this native one can be activated in UA Connect", note: "not activated") }
                guard p.needsLicence, isIdleNativeDemo(p.state) else { return item(.unsure, "UA Connect says: \(p.state.isEmpty ? "nothing" : p.state)") }
                guard f.signedByUA else { return item(.unsure, "Not signed by Universal Audio") }
                return item(.demo, p.state == "demo_expired" ? "Demo expired" : "Not licensed")
            }

            if f.kind != .daw {
                // inside the UAD software only UA Connect's own list says which product a file is
                let own = products.filter { $0.path == f.path }
                guard own.count == 1, let p = own.first else { return item(.system, "Part of the UAD software") }
                guard p.dsp == (f.kind == .dsp), !p.dsp || p.name == stem else { return item(.unsure, "File and product do not belong together") }
                let r = named(judge(f, p), p)
                guard r.verdict == .demo else { return r }
                if f.kind == .engine { return item(.unsure, "\(r.why) – uninstall it in UA Connect") }
                return p.forDAW ? r : item(.unsure, "Has no DAW version – other plugins may need it")
            }

            let code = String(f.bundleId.split(separator: ".").last ?? "")
            let hits = products.filter { $0.dsp ? $0.name == stem : $0.id == stem.lowercased() }
            guard hits.count == 1, let p = hits.first else { return item(.unsure, "Not in UA Connect’s list of installed plugins") }
            // name and id must point to the same product
            let sameCode = products.filter { $0.codes.contains(code) }
            if !sameCode.isEmpty, !sameCode.contains(p) { return item(.unsure, "Name and plugin id do not belong together") }

            return named(judge(f, p), p)
        }
    }

    /// One entry of UA Connect's answer.
    static func product(id: String, _ json: [String: Any]) -> Product? {
        guard let props = (json["data"] as? [String: Any])?["properties"] as? [String: Any] else { return nil }
        func value(_ k: String) -> Any? { (props[k] as? [String: Any])?["value"] }
        let type = value("plugin_type") as? String ?? ""
        let man = value("manifest") as? [String: Any] ?? [:]
        let dsp = type == "uad2"
        var codes = Set<String>()
        for k in ["vstID", "vstids", "bundle_id"] {
            for c in (man[k] as? String ?? "").split(whereSeparator: { ", ;".contains($0) }) { codes.insert(String(c)) }
        }
        let owned = (value("cloud_licenses") as? [[String: Any]] ?? []).contains {
            $0["name"] as? String == "full" && $0["is_demo"] as? Bool == false && $0["deposit_status"] as? String == "deposited"
        }
        return Product(id: id, dsp: dsp, name: man["name"] as? String ?? value("plugin_name") as? String ?? "", codes: codes,
                       licenceName: man["meter_display_name"] as? String ?? "",
                       nativeId: dsp ? (man["plugin_id"] as? String ?? "") : "",
                       state: value("license_state") as? String ?? "", needsLicence: value("license_required") as? Bool ?? true,
                       collection: value("collection_master") as? String ?? "", owned: owned, path: value("path") as? String ?? "",
                       forDAW: !((value("sdk_formats") as? [Any] ?? []) + (value("missing_sdk_formats") as? [Any] ?? [])).isEmpty,
                       category: (man["primary_category"] as? String ?? (man["categories"] as? [String])?.first ?? "").replacingOccurrences(of: " & ", with: " and "))
    }

    /// What is installed, completed with the licences of the account. A licence found in either place counts.
    static func merge(installed: [Product], account: [Product]) -> [Product] {
        var out = installed
        for a in account {
            if let i = out.firstIndex(where: { $0.id == a.id }) {
                out[i].owned = out[i].owned || a.owned
                if a.state == "full_active" { out[i].state = a.state }
                if out[i].collection.isEmpty { out[i].collection = a.collection }
            } else { out.append(a) }
        }
        return out
    }

    // MARK: reading this Mac

    private static let service = "http://127.0.0.1:4793/auth/plugins/"
    private static let meter = "/Applications/Universal Audio/UAD Meter & Control Panel.app/Contents/MacOS/UAD Meter & Control Panel"
    private static let team = "4KAC9AX6CG"          // Universal Audio's Apple developer team

    private static func get(_ path: String) throws -> [String: Any] {
        guard let url = URL(string: service + path) else { throw Problem("Unexpected plugin name from UA Connect.") }
        let sem = DispatchSemaphore(value: 0)
        var out: [String: Any]?
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 10)) { d, r, _ in
            if (r as? HTTPURLResponse)?.statusCode == 200, let d { out = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 12)
        guard let out else { throw Problem("UA Connect does not answer. Open UA Connect, sign in and check again.") }
        return out
    }

    /// Every plugin in one of the service's folders. One missing answer stops the check: half a list is no list.
    private static func products(in folder: String) throws -> [Product] {
        let root = try get(folder)
        guard let kids = (root["data"] as? [String: Any])?["children"] as? [[String: Any]], !kids.isEmpty else {
            throw Problem("UA Connect returned an empty plugin list.")
        }
        return try kids.compactMap { k in
            guard let id = k["path"] as? String, !id.isEmpty, !id.contains("/"), id != "..",
                  let q = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_."))) else { return nil }
            return product(id: id, try get(folder + "/" + q))
        }
    }

    private static func hardwareProfile() throws -> String {
        guard FileManager.default.isExecutableFile(atPath: meter) else { throw Problem("The UAD software (UAD Meter & Control Panel) is not installed.") }
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("plugshelf-uad-" + UUID().uuidString, isDirectory: true)
        let desktop = home.appendingPathComponent("Desktop", isDirectory: true)
        try? FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let file = desktop.appendingPathComponent("UADSystemProfile.txt")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: meter)
        p.arguments = ["-gsp", "-quit"]
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = home.path; env["CFFIXED_USER_HOME"] = home.path
        p.environment = env
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { throw Problem("The UAD software could not be started.") }
        let end = Date().addingTimeInterval(30)
        while p.isRunning, Date() < end { Thread.sleep(forTimeInterval: 0.1) }     // it quits once the file is complete
        if p.isRunning { p.terminate(); throw Problem("The UAD software did not answer in time.") }
        guard let d = try? Data(contentsOf: file), !d.isEmpty else { throw Problem("The UAD software did not report the hardware’s licences.") }
        return String(decoding: d, as: UTF8.self)
    }

    /// Universal Audio's plugin files in the folders DAWs read. Bundles only, no links, nothing inside a bundle.
    private static func installedFiles() -> [File] {
        let lib = "/Library/Audio/Plug-Ins", avid = "/Library/Application Support/Avid/Audio/Plug-Ins"
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var out: [File] = []
        for root in ["", home].flatMap({ h in ["VST3", "VST", "Components"].map { h + lib + "/" + $0 } + [h + avid] }) {
            guard let en = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles]) else { continue }
            for case let u as URL in en where ["vst3", "vst", "component", "aaxplugin"].contains(u.pathExtension.lowercased()) {
                en.skipDescendants()
                if (try? u.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { continue }
                let id = bundleId(u.path)
                if id.hasPrefix("com.uaudio.effects.") { out.append(File(path: u.path, bundleId: id, signedByUA: signedByUA(u))) }
            }
        }
        for (dir, ext, kind) in [(dspFolder, "vst", Kind.dsp), ("/Library/Application Support/Universal Audio/Plug-Ins", "lunacomponent", .engine)] {
            for u in (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: [.isSymbolicLinkKey])) ?? [] where u.pathExtension.lowercased() == ext {
                if (try? u.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { continue }
                // native packages carry no signature of their own; they are never deleted here anyway
                out.append(File(path: u.path, bundleId: bundleId(u.path), signedByUA: kind == .engine || signedByUA(u), kind: kind))
            }
        }
        return out
    }
    static let dspFolder = "/Library/Application Support/Universal Audio/UAD-2 Powered Plug-Ins"
    private static func size(_ path: String) -> Int {
        let en = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        return (en?.allObjects as? [URL] ?? []).reduce(0) { n, u in
            let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            return n + (v?.isRegularFile == true ? v?.fileSize ?? 0 : 0)
        }
    }
    private static func bundleId(_ path: String) -> String {
        NSDictionary(contentsOfFile: path + "/Contents/Info.plist")?["CFBundleIdentifier"] as? String ?? ""
    }
    private static func signedByUA(_ u: URL) -> Bool {
        var code: SecStaticCode?, info: CFDictionary?
        guard SecStaticCodeCreateWithPath(u as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else { return false }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String == team
    }

    /// The whole check.
    static func check() throws -> [Item] {
        let files = installedFiles()
        guard !files.isEmpty else { return [] }
        let installed = try products(in: "disk"), account = try products(in: "cloud/user")
        // without DSP plugins no UAD hardware is needed
        let auth = installed.contains { $0.dsp } ? try authorisations(try hardwareProfile()) : [:]
        return decide(files, products: merge(installed: installed, account: account), authorisations: auth).map { i in
            var i = i; i.bytes = size(i.path); return i
        }
    }

    // MARK: state for the app

    private let lock = NSLock()
    private var running = false, items: [Item]?, at: Date?, problem: String?

    func start() {
        lock.lock(); defer { lock.unlock() }
        if running { return }
        running = true; problem = nil
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var found: [Item]?, err: String?
            do { found = try UADCheck.check() } catch { err = (error as? Problem)?.text ?? error.localizedDescription }
            lock.lock(); items = found; at = found == nil ? nil : Date(); problem = err; running = false; lock.unlock()
        }
    }

    /// Demo files that may be moved to the Trash: from a check at most 15 minutes old, and still the same plugin.
    func removable() -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        guard let at, Date().timeIntervalSince(at) < 900 else { return [] }
        return Set(UADCheck.removable(items ?? []).map(\.path))
    }
    /// The same files, looked at once more on disk.
    static func removable(_ items: [Item]) -> [Item] {
        items.filter { $0.verdict == .demo && $0.kind != .engine && mayRemove($0, bundleId: bundleId($0.path), signedByUA: signedByUA(URL(fileURLWithPath: $0.path))) }
    }
    /// DAW files carry UA's identifier. The Console's copies often carry the developer's instead (Softube, Sonnox …): for them
    /// UA's signature, UA's folder and the name count.
    static func mayRemove(_ i: Item, bundleId: String, signedByUA: Bool) -> Bool {
        guard i.verdict == .demo, signedByUA else { return false }
        switch i.kind {
        case .daw: return bundleId.hasPrefix("com.uaudio.effects.")
        case .dsp: return (i.path as NSString).deletingLastPathComponent == dspFolder && i.name.hasPrefix("UAD ")
        case .engine: return false
        }
    }
    func knows(_ path: String) -> Bool { lock.lock(); defer { lock.unlock() }; return items?.contains { $0.path == path } ?? false }

    func json() -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        var o: [String: Any] = ["running": running]
        if let problem { o["error"] = problem }
        if let items, let at {
            let formats = ["vst3": "VST3", "vst": "VST", "component": "AU", "aaxplugin": "AAX"]
            o["checkedAt"] = at.timeIntervalSince1970 * 1000
            o["items"] = items.filter { FileManager.default.fileExists(atPath: $0.path) }.map { i -> [String: Any] in
                ["path": i.path, "name": i.name, "verdict": i.verdict.rawValue, "why": i.why,
                 "kind": i.kind.rawValue, "bytes": i.bytes,
                 "title": i.title, "category": i.category, "product": i.product, "note": i.note,
                 "format": i.kind == .dsp ? "DSP" : i.kind == .engine ? "ENGINE" : formats[URL(fileURLWithPath: i.path).pathExtension.lowercased()] ?? ""]
            }
        }
        return o
    }
}
