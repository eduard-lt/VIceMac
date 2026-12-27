import AppKit
import CryptoKit

/// One WinMac release on GitHub.
struct Release: Decodable, Equatable {
    struct Asset: Decodable, Equatable { let name: String; let digest: String? }
    let tag_name: String
    let body: String?
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    var version: String { String(tag_name.dropFirst()) }
    var archive: String { "WinMac-\(tag_name)-macOS-arm64.zip" }
    /// The engine is uploaded some time after the release itself. Without it this Mac could not play.
    var ready: Bool {
        !draft && !prerelease && tag_name.range(of: #"^v[0-9]+[.][0-9]+[.][0-9]+$"#, options: .regularExpression) != nil
            && [archive, "WinMac-engine-\(tag_name).tar.xz", "WinMac-engine-\(tag_name).tar.xz.sha256"]
                .allSatisfy { name in assets.contains { $0.name == name } }
    }
    /// The part of the notes written for players, without the list of commits.
    var notes: String {
        let text = (body ?? "").replacingOccurrences(of: "\r", with: "")
        return (text.components(separatedBy: "\n## What's Changed").first ?? text)
            .replacingOccurrences(of: "(?m)^#+ *", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func newer(_ a: String, than b: String) -> Bool { b.compare(a, options: .numeric) == .orderedAscending }
    static func newest(_ all: [Release]) -> Release? { all.filter(\.ready).max { newer($1.version, than: $0.version) } }

    static func latest() async throws -> Release {
        let request = URLRequest(url: URL(string: "https://api.github.com/repos/sahib453/WinMac/releases?per_page=10")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("GitHub didn’t answer. Try again later.") }
        guard let release = newest(try JSONDecoder().decode([Release].self, from: data)) else { throw Problem("No complete WinMac release was found. Try again later.") }
        return release
    }

    /// Downloads the release and checks it against the checksum GitHub publishes.
    func download() async throws -> URL {
        guard let digest = assets.first(where: { $0.name == archive })?.digest, digest.hasPrefix("sha256:") else { throw Problem("GitHub has no checksum for WinMac \(tag_name).") }
        let (file, response) = try await URLSession.shared.download(from: URL(string: "https://github.com/sahib453/WinMac/releases/download/\(tag_name)/\(archive)")!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("WinMac couldn’t be downloaded. Try again later.") }
        let hash = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard digest == "sha256:" + hash else { try? FileManager.default.removeItem(at: file); throw Problem("The WinMac download doesn’t match its checksum. Try again.") }
        return file
    }
}

/// A release of VIceMac itself. The player downloads it from its page.
struct AppRelease: Decodable, Equatable {
    let tag_name: String
    let body: String?
    let assets: [Release.Asset]

    static let own = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    var version: String { String(tag_name.dropFirst()) }
    var page: URL { URL(string: "https://github.com/eduard-lt/VIceMac/releases/tag/\(tag_name)")! }
    /// Only with a plain version and the app attached.
    func isUpdate(for own: String) -> Bool {
        tag_name.range(of: #"^v[0-9]+([.][0-9]+){1,2}$"#, options: .regularExpression) != nil && assets.contains { $0.name == "VIceMac.zip" } && Release.newer(version, than: own)
    }

    /// GitHub's "latest" leaves out drafts and previews.
    static func latest() async throws -> AppRelease {
        let request = URLRequest(url: URL(string: "https://api.github.com/repos/eduard-lt/VIceMac/releases/latest")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("GitHub didn’t answer. Try again later.") }
        return try JSONDecoder().decode(AppRelease.self, from: data)
    }
}

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// What is on this Mac already. Cheap enough to read again whenever something may have changed.
struct Installed: Equatable {
    var rosetta = false
    var toolkit: URL?
    var winmac: String?
    var engine = false
    var freeGB = 0

    var complete: Bool { winmac != nil && engine }

    static let keptToolkit = Paths.home.appendingPathComponent("Library/Application Support/VIceMac/Game_Porting_Toolkit.dmg")

    static func look() -> Installed {
        let fm = FileManager.default
        var i = Installed()
        i.rosetta = Model.shell("/usr/bin/arch", ["-x86_64", "/usr/bin/true"]).status == 0
        i.winmac = winmacVersion()
        i.engine = i.winmac != nil && engineReady(for: i.winmac!)
        // Downloads is only read while the toolkit is needed, because macOS asks the player for access to it.
        if fm.fileExists(atPath: keptToolkit.path) { i.toolkit = keptToolkit } else if !i.engine { i.toolkit = downloadedToolkit() }
        let bytes = try? Paths.winmac.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        i.freeGB = Int((bytes ?? 0) / 1_000_000_000)
        return i
    }

    static func winmacVersion() -> String? {
        guard FileManager.default.fileExists(atPath: Paths.winmac.appendingPathComponent("tools/macos/repro-native.sh").path),
              let cargo = try? String(contentsOf: Paths.winmac.appendingPathComponent("Cargo.toml"), encoding: .utf8),
              let line = cargo.split(separator: "\n").first(where: { $0.hasPrefix("version = \"") }) else { return nil }
        return line.split(separator: "\"").dropFirst().first.map(String.init)
    }

    /// A ready-built engine fits one version of WinMac only. One built from source carries no version note and is taken as it is.
    static func engineReady(for version: String) -> Bool {
        let target = Paths.winmac.appendingPathComponent("target")
        guard FileManager.default.fileExists(atPath: target.appendingPathComponent("wine-cx/bin/wine").path) else { return false }
        guard let built = readyBuiltVersion() else { return true }
        return built == version
    }

    static func readyBuiltVersion() -> String? {
        (try? Data(contentsOf: Paths.winmac.appendingPathComponent("target/engine/engine.json")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["version"] as? String
    }

    static func downloadedToolkit() -> URL? {
        let folder = Paths.home.appendingPathComponent("Downloads")
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("Game_Porting_Toolkit") && $0.pathExtension == "dmg" }.max { date($0) < date($1) }
    }
}

/// Puts everything the game needs on this Mac and keeps WinMac up to date. The work itself is done by WinMac's own scripts.
@MainActor
final class Installer: ObservableObject {
    enum Stage: Int, CaseIterable { case rosetta, winmac, toolkit, engine }

    @Published var installed = Installed()
    @Published var looked = false
    @Published var stage: Stage?
    @Published var detail = ""
    @Published var percent: Double?
    @Published var failure: String?
    @Published var available: Release?
    @Published var checking = false
    @Published var checkResult: String?
    @Published var newApp: AppRelease?
    @Published var appResult: String?
    @Published var checkingApp = false
    private var task: Task<Void, Never>?

    static let log = Paths.home.appendingPathComponent("Library/Logs/VIceMac/setup.log")
    var busy: Bool { stage != nil }

    func look() async {
        let now = await Task.detached { Installed.look() }.value
        if now != installed { installed = now }
        looked = true
    }

    func cancelWaiting() { if stage == .toolkit { task?.cancel() } }

    /// Does whatever is missing, in order. Safe to run again: finished parts are skipped.
    func setUp(_ model: Model) { start(model) { try await self.installMissing() } }

    func update(_ model: Model) {
        guard let release = available else { return }
        start(model) {
            // A missing toolkit is asked for before anything changes, so an update never leaves a WinMac that can't play.
            let readyBuilt = Installed.readyBuiltVersion() != nil
            if readyBuilt { _ = try await self.toolkit() }
            if model.lastSave != nil, !model.backUp(automatic: true) { throw Problem("WinMac wasn’t updated, because your saves couldn’t be backed up first.") }
            self.enter(.winmac, "Downloading WinMac \(release.tag_name)")
            let zip = try await release.download()
            defer { try? FileManager.default.removeItem(at: zip) }
            // The script replaces its own folder, so it runs from a copy.
            let script = FileManager.default.temporaryDirectory.appendingPathComponent("vicemac-update-\(UUID().uuidString).sh")
            try FileManager.default.copyItem(at: Paths.winmac.appendingPathComponent("tools/macos/launcher/update.sh"), to: script)
            defer { try? FileManager.default.removeItem(at: script) }
            self.enter(.winmac, "Updating WinMac")
            let output = try await self.script(script.path, [Paths.winmac.path, zip.path, release.tag_name])
            self.available = nil
            try await self.installMissing()
            if output.contains("FSR 4 bridge was not rebuilt") { model.installFSR() }
        }
    }

    func checkApp(manual: Bool = false) {
        guard !checkingApp, let own = AppRelease.own else { return }
        checkingApp = true; appResult = nil
        Task {
            defer { checkingApp = false }
            do {
                let release = try await AppRelease.latest()
                newApp = release.isUpdate(for: own) ? release : nil
                if manual { appResult = newApp.map { "VIceMac \($0.version) is out." } ?? "VIceMac \(own) is the newest version." }
            } catch { if manual { appResult = error.localizedDescription } }
        }
    }

    func check(manual: Bool = false) {
        guard !checking, !busy else { return }
        checking = true; checkResult = nil
        Task {
            defer { checking = false }
            do {
                let release = try await Release.latest()
                guard let have = Installed.winmacVersion() else { if manual { checkResult = "WinMac isn’t installed yet." }; return }
                available = Release.newer(release.version, than: have) ? release : nil
                if manual { checkResult = available.map { "WinMac \($0.version) is out." } ?? "WinMac \(have) is the newest version." }
            } catch { if manual { checkResult = error.localizedDescription } }
        }
    }

    // MARK: The work

    private func start(_ model: Model, _ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        guard !model.running, !Model.gameRunning() else { model.message = "Close the game first."; return }
        guard !model.installingFSR else { model.message = "Wait until FSR 4 is installed."; return }
        failure = nil; enter(.rosetta, "Checking this Mac")
        try? FileManager.default.createDirectory(at: Self.log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data().write(to: Self.log)
        task = Task {
            let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Setting up WinMac")
            do { try await work() } catch is CancellationError {} catch { failure = error.localizedDescription }
            ProcessInfo.processInfo.endActivity(awake)
            await look()
            stage = nil; percent = nil
            model.refresh()
        }
    }

    private func enter(_ s: Stage, _ text: String) { stage = s; detail = text; percent = nil }

    func installMissing() async throws {
        await look()
        if !installed.rosetta {
            enter(.rosetta, "Installing Rosetta 2")
            // macOS shows its own password window; the password never reaches this app.
            _ = try await run("/usr/bin/osascript", ["-e", "do shell script \"/usr/sbin/softwareupdate --install-rosetta --agree-to-license\" with administrator privileges"],
                              otherwise: "Rosetta 2 wasn’t installed.")
        }
        if installed.winmac == nil { try await installWinMac() }
        guard let version = Installed.winmacVersion() else { throw Problem("WinMac isn’t complete in \(Paths.winmac.path).") }
        if !Installed.engineReady(for: version) {
            let dmg = try await toolkit()
            enter(.engine, "Installing the engine")
            _ = try await script(Paths.winmac.appendingPathComponent("tools/macos/install-engine.sh").path,
                                 ["--dmg", dmg.path] + (Installed.readyBuiltVersion() != nil ? ["--replace"] : []))
            keep(dmg)
        }
    }

    private func installWinMac() async throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: Paths.winmac.path) else { throw Problem("There is already a folder at \(Paths.winmac.path), but WinMac in it isn’t complete. Move that folder away and try again.") }
        enter(.winmac, "Finding the newest WinMac")
        let release = try await Release.latest()
        detail = "Downloading WinMac \(release.tag_name)"
        let zip = try await release.download()
        defer { try? fm.removeItem(at: zip) }
        // Unpacked beside its final place and moved there when it is whole.
        let work = Paths.winmac.deletingLastPathComponent().appendingPathComponent(".vicemac-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        _ = try await run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path], otherwise: "WinMac couldn’t be unpacked.")
        let new = work.appendingPathComponent("WinMac")
        _ = try await run("/usr/bin/codesign", ["--verify", "--strict", new.appendingPathComponent("WinMac.app").path], otherwise: "The WinMac download is damaged.")
        try fm.moveItem(at: new, to: Paths.winmac)
    }

    /// Apple's toolkit, waiting for the player to download it if it isn't here. Only Apple may hand it out.
    private func toolkit() async throws -> URL {
        while true {
            if let chosen { return chosen }
            if FileManager.default.fileExists(atPath: Installed.keptToolkit.path) { return Installed.keptToolkit }
            if let found = await Task.detached(operation: { Installed.downloadedToolkit() }).value { return found }
            if stage != .toolkit { enter(.toolkit, "Waiting for Apple’s Game Porting Toolkit") }
            try await Task.sleep(for: .seconds(3))
        }
    }
    private var chosen: URL?

    func chooseToolkit() {
        let panel = NSOpenPanel()
        panel.message = "Choose Apple’s Game Porting Toolkit .dmg"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if url.pathExtension == "dmg" { chosen = url; installed.toolkit = url; failure = nil } else { failure = "Choose the .dmg file you downloaded from Apple." }
    }

    /// Every engine update needs the toolkit again. A copy on the same disk takes no extra space while the download is still there.
    private func keep(_ dmg: URL) {
        guard dmg != Installed.keptToolkit else { return }
        try? FileManager.default.createDirectory(at: Installed.keptToolkit.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: Installed.keptToolkit)
        try? FileManager.default.copyItem(at: dmg, to: Installed.keptToolkit)
    }

    private func script(_ path: String, _ args: [String]) async throws -> String {
        try await run("/bin/bash", [path] + args, otherwise: nil)
    }

    /// Runs a program, keeps its output in the log and follows WinMac's STEP and PROGRESS lines.
    private func run(_ path: String, _ args: [String], otherwise text: String?) async throws -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.environment = Paths.env.merging(Paths.xcode) { $1 }
            .merging(["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"]) { $1 }
        p.standardOutput = pipe; p.standardError = pipe; p.standardInput = FileHandle.nullDevice
        let log = try? FileHandle(forWritingTo: Self.log)
        _ = try? log?.seekToEnd()
        defer { try? log?.close() }
        try p.run()
        var output = ""
        for try await line in pipe.fileHandleForReading.bytes.lines {
            output += line + "\n"
            try? log?.write(contentsOf: Data((line + "\n").utf8))
            switch Progress(line) {
            case .step(let text): detail = text; percent = nil
            case .percent(let n): percent = n
            case nil: break
            }
        }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Problem(text ?? Self.reason(output)) }
        return output
    }

    enum Progress: Equatable {
        case step(String), percent(Double)
        init?(_ line: String) {
            let parts = line.split(separator: " ", maxSplits: 3).map(String.init)
            if parts.count == 4, parts[0] == "STEP" { self = .step(parts[3]) }
            else if parts.count == 2, parts[0] == "PROGRESS", let n = Double(parts[1]) { self = .percent(min(100, max(0, n))) }
            else { return nil }
        }
    }

    /// The reason a WinMac script gave for stopping.
    nonisolated static func reason(_ output: String) -> String {
        let lines = output.split(separator: "\n").map(String.init).filter { Progress($0) == nil }
        return lines.last { $0.hasPrefix("error: ") }.map { String($0.dropFirst(7)) } ?? lines.last ?? "The installation stopped without saying why."
    }
}
