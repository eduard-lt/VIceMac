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
    /// The engine here has Apple’s files, also when it is of an older version.
    var appleFiles = false
    var freeGB = 0

    var complete: Bool { winmac != nil && engine }

    static let engineLibraries = Paths.winmac.appendingPathComponent("target/wine-cx/lib")
    /// Versions 1.0 and 1.1 kept a copy here.
    static let keptToolkit = Paths.home.appendingPathComponent("Library/Application Support/VIceMac/Game_Porting_Toolkit.dmg")

    static func look() -> Installed {
        let fm = FileManager.default
        var i = Installed()
        i.rosetta = Model.shell("/usr/bin/arch", ["-x86_64", "/usr/bin/true"]).status == 0
        i.winmac = winmacVersion()
        i.engine = i.winmac != nil && engineReady(for: i.winmac!)
        // Downloads is only read while the toolkit is needed, because macOS asks the player for access to it.
        i.appleFiles = fm.fileExists(atPath: engineLibraries.appendingPathComponent("external/D3DMetal.framework").path)
        if fm.fileExists(atPath: keptToolkit.path) { i.toolkit = keptToolkit } else if !i.engine, !i.appleFiles { i.toolkit = downloadedToolkit() }
        let bytes = try? Paths.winmac.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        i.freeGB = Int((bytes ?? 0) / 1_000_000_000)
        return i
    }

    static func winmacVersion(in folder: URL = Paths.winmac) -> String? {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("tools/macos/repro-native.sh").path),
              let cargo = try? String(contentsOf: folder.appendingPathComponent("Cargo.toml"), encoding: .utf8),
              let line = cargo.split(separator: "\n").first(where: { $0.hasPrefix("version = \"") }) else { return nil }
        return line.split(separator: "\"").dropFirst().first.map(String.init)
    }

    /// A ready-built engine fits one version of WinMac only. One built from source carries no version note and is taken as it is.
    static func engineReady(for version: String, in folder: URL = Paths.winmac) -> Bool {
        let target = folder.appendingPathComponent("target")
        guard FileManager.default.fileExists(atPath: target.appendingPathComponent("wine-cx/bin/wine").path) else { return false }
        // A fork builds the program and the graphics parts itself, so only Wine is used from the engine.
        guard let built = readyBuiltVersion(in: folder), !AddedWinMac.buildsItself(folder) else { return true }
        return built == version
    }

    static func readyBuiltVersion(in folder: URL = Paths.winmac) -> String? {
        (try? Data(contentsOf: folder.appendingPathComponent("target/engine/engine.json")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["version"] as? String
    }

    static let downloads = Paths.home.appendingPathComponent("Downloads")
    /// False when the player, or macOS, doesn’t let VIceMac look there.
    static func downloadsReadable() -> Bool { (try? FileManager.default.contentsOfDirectory(atPath: downloads.path)) != nil }

    static func downloadedToolkit() -> URL? {
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        return ((try? FileManager.default.contentsOfDirectory(at: downloads, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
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
    @Published var downloadsBlocked = false
    @Published var updating = false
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
            self.updating = true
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
            // Its package fits one version only. One built from source stays as it is.
            let arm64 = ARM64.supported && ARM64.version() != nil, fsr = model.fsrAnywhere
            let output = try await self.script(script.path, [Paths.winmac.path, zip.path, release.tag_name])
            self.available = nil
            try await self.installMissing()
            if arm64 {
                do { try await self.addARM64() } catch is CancellationError {} catch {
                    self.failure = "WinMac is updated, but Native ARM64 Wine isn’t: \(error.localizedDescription) The game uses Rosetta 2 until you install it again."
                }
            }
            if output.contains("FSR 4 bridge was not rebuilt") || (arm64 && fsr) { model.installFSR() }
            // Made again from what is there when the new version needs it.
            if model.redstoneReady { model.setUpRedstone() }
        }
    }

    /// Adds the Wine that needs no Rosetta, or brings it to this version of WinMac.
    func installARM64(_ model: Model) {
        start(model) {
            let fsr = model.fsrAnywhere
            try await self.addARM64()
            model.options.arm64 = true
            // FSR 4 needs a part of its own for it.
            if fsr { model.installFSR() }
        }
    }

    private func addARM64() async throws {
        let dmg = try await toolkit()
        enter(.engine, "Installing Native ARM64 Wine")
        _ = try await script(Paths.winmac.appendingPathComponent(ARM64.script).path, ["--dmg", dmg.path])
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
        if Paths.added { if manual { checkResult = "VIceMac doesn’t update a WinMac you added." }; return }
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
        guard !Paths.added else { failure = "VIceMac doesn’t install or update anything in a folder you added."; return }
        guard !model.running, !Model.gameRunning() else { model.message = "Close the game first."; return }
        guard !model.installingFSR, model.redstoneStep == nil else { model.message = "Wait until \(model.installingFSR ? "FSR 4" : "AMD Redstone") is installed."; return }
        failure = nil; enter(.rosetta, "Checking this Mac")
        try? FileManager.default.createDirectory(at: Self.log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data().write(to: Self.log)
        task = Task {
            let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Setting up WinMac")
            do { try await work() } catch is CancellationError {} catch { failure = error.localizedDescription }
            ProcessInfo.processInfo.endActivity(awake)
            if let made { try? FileManager.default.removeItem(at: made.deletingLastPathComponent()) }
            made = nil
            await look()
            stage = nil; percent = nil; updating = false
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
            if let made { return made }
            if stage != .toolkit, let own = try await toolkitFromEngine() { made = own; return own }
            if let found = await Task.detached(operation: { Installed.downloadedToolkit() }).value { return found }
            if stage != .toolkit { enter(.toolkit, "Waiting for Apple’s Game Porting Toolkit") }
            downloadsBlocked = await Task.detached { !Installed.downloadsReadable() }.value
            try await Task.sleep(for: .seconds(3))
        }
    }
    private var chosen: URL?
    private var made: URL?

    /// The engine being replaced has Apple’s files already, so nobody downloads them twice. WinMac’s script only takes
    /// a .dmg laid out like Apple’s, so one is made for it. Nil if there is no engine or it couldn’t be made.
    private func toolkitFromEngine() async throws -> URL? {
        let lib = Installed.engineLibraries
        guard FileManager.default.fileExists(atPath: lib.appendingPathComponent("external/D3DMetal.framework").path) else { return nil }
        detail = "Keeping Apple’s files from the engine you have"; percent = nil
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("vicemac-toolkit-\(UUID().uuidString)")
        do {
            _ = try await run("/bin/bash", ["-c", Self.packToolkit, "toolkit", lib.path, work.path], otherwise: "Apple’s files couldn’t be reused.")
            return work.appendingPathComponent("Game_Porting_Toolkit.dmg")
        } catch { try? FileManager.default.removeItem(at: work); return nil }
    }

    /// Apple’s part of the engine is the external folder, the links into it, libcrossarchitecture and the .dll of the same name as each.
    nonisolated static let packToolkit = """
    set -euo pipefail
    lib=$1 work=$2 to=$2/in/redist/lib
    mkdir -p "$to" "$work/out"
    ditto "$lib/external" "$to/external"
    for link in "$lib"/wine/*-unix/*.so; do
        unix=$(basename "$(dirname "$link")") name=$(basename "$link" .so)
        case $name:$(readlink "$link" || true) in libcrossarchitecture:*|*:*external/*) ;; *) continue ;; esac
        windows=${unix%-unix}-windows
        mkdir -p "$to/wine/$unix" "$to/wine/$windows"
        cp -P "$link" "$to/wine/$unix/"
        [ ! -f "$lib/wine/$windows/$name.dll" ] || cp -p "$lib/wine/$windows/$name.dll" "$to/wine/$windows/"
    done
    hdiutil create -quiet -format UDRO -srcfolder "$work/in" "$work/out/Evaluation.dmg"
    hdiutil create -quiet -format UDRO -srcfolder "$work/out" "$work/Game_Porting_Toolkit.dmg"
    rm -rf "${work:?}/in" "${work:?}/out"
    """

    func chooseToolkit() {
        let panel = NSOpenPanel()
        panel.message = "Choose Apple’s Game Porting Toolkit .dmg"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if url.pathExtension == "dmg" { chosen = url; installed.toolkit = url; failure = nil } else { failure = "Choose the .dmg file you downloaded from Apple." }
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
        let lines = Self.lines(of: p, pipe.fileHandleForReading)
        try p.run()
        var output = ""
        for await line in lines {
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

    /// What a program writes, until it ends. A helper it leaves running keeps the pipe open, so the pipe alone would never end.
    nonisolated static func lines(of p: Process, _ reading: FileHandle) -> AsyncStream<String> {
        AsyncStream { stream in
            nonisolated(unsafe) var rest = Data()  // only the handler below uses it, one call at a time
            reading.readabilityHandler = { handle in
                let new = handle.availableData
                rest += new
                while let end = rest.firstIndex(of: 10) {
                    if end > rest.startIndex { stream.yield(String(decoding: rest[rest.startIndex..<end], as: UTF8.self)) }
                    rest = Data(rest[(end + 1)...])
                }
                if new.isEmpty {
                    if !rest.isEmpty { stream.yield(String(decoding: rest, as: UTF8.self)) }
                    handle.readabilityHandler = nil; stream.finish()
                }
            }
            // The last lines may still be on their way when the program ends.
            p.terminationHandler = { _ in DispatchQueue.global().asyncAfter(deadline: .now() + 2) { reading.readabilityHandler = nil; stream.finish() } }
        }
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
