import AppKit
import CryptoKit

/// The ports VIceMac can play with. WinMac is run from here; Florida Driving Sim brings its own app.
enum Port: String, CaseIterable, Identifiable {
    case winmac, florida
    var id: String { rawValue }
    var title: String { self == .winmac ? "WinMac" : "Florida Driving Sim" }
}

/// One Florida Driving Sim release on Codeberg.
struct FloridaRelease: Decodable, Equatable {
    struct Asset: Decodable, Equatable { let name: String; let browser_download_url: String }
    let tag_name: String
    let body: String?
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    static let home = "https://codeberg.org/RobinWithoutBatman/florida-driving-sim"
    var version: String { String(tag_name.dropFirst()) }
    var page: URL { URL(string: "\(Self.home)/releases/tag/\(tag_name)")! }
    /// The one disk image, and only from the project's own address.
    var image: URL? {
        guard !draft, !prerelease, tag_name.range(of: #"^v[0-9]+[.][0-9]+[.][0-9]+$"#, options: .regularExpression) != nil else { return nil }
        let images = assets.filter { $0.name.lowercased().hasSuffix(".dmg") }
        guard images.count == 1, images[0].browser_download_url.hasPrefix(Self.home + "/releases/download/\(tag_name)/") else { return nil }
        return URL(string: images[0].browser_download_url)
    }
    /// Codeberg has no checksums of its own, so the one in the release notes counts. More than one would be a guess.
    var checksum: String? {
        let text = body ?? ""
        guard let find = try? NSRegularExpression(pattern: "(?<![0-9A-Fa-f])[0-9A-Fa-f]{64}(?![0-9A-Fa-f])") else { return nil }
        let all = Set(find.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { text[$0].lowercased() } })
        return all.count == 1 ? all.first : nil
    }

    static func latest() async throws -> FloridaRelease {
        let request = URLRequest(url: URL(string: "https://codeberg.org/api/v1/repos/RobinWithoutBatman/florida-driving-sim/releases/latest")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("Codeberg didn’t answer. Try again later.") }
        return try JSONDecoder().decode(FloridaRelease.self, from: data)
    }

    func download() async throws -> URL {
        guard let image else { throw Problem("Florida Driving Sim \(tag_name) has no download VIceMac knows. Look at its release page.") }
        guard let checksum else { throw Problem("Florida Driving Sim \(tag_name) comes without a checksum, so VIceMac can’t check the download. Get it from its release page instead.") }
        let (file, response) = try await URLSession.shared.download(from: image)
        do {
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("Florida Driving Sim couldn’t be downloaded. Try again later.") }
            let hash = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
            guard hash == checksum else { throw Problem("The Florida Driving Sim download doesn’t match its checksum. Try again.") }
            return file
        } catch { try? FileManager.default.removeItem(at: file); throw error }
    }
}

/// Where Florida Driving Sim keeps the saves, and copies of them. Its mods and logs live beside the saves and are left alone.
struct FloridaSaves {
    var support = Paths.home.appendingPathComponent("Library/Application Support/Florida Driving Sim")
    var backups = Paths.home.appendingPathComponent("Library/Application Support/VIceMac/FloridaBackups")

    /// Its settings can move the data folder: data_dir under [paths] in fds.toml.
    static func dataFolder(in toml: String) -> String? {
        var section = ""
        for raw in toml.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { section = line; continue }
            guard section.hasPrefix("[paths]"), let match = line.range(of: #"^data_dir\s*=\s*("[^"]*"|'[^']*')"#, options: .regularExpression),
                  let start = line[match].firstIndex(where: { $0 == "\"" || $0 == "'" }) else { continue }
            var path = String(line[match][start...].dropFirst().dropLast())
            if line[start] == "\"" { path = path.replacingOccurrences(of: "\\\\", with: "\\") }
            return path.hasPrefix("/") ? path : nil
        }
        return nil
    }

    var data: URL {
        let toml = (try? String(contentsOf: support.appendingPathComponent("fds.toml"), encoding: .utf8)) ?? ""
        return Self.dataFolder(in: toml).map { URL(fileURLWithPath: $0) } ?? support.appendingPathComponent("data")
    }

    /// <game id>/saves, as in WinMac.
    static func titles(in folder: URL) -> [String] {
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { name in
            var isFolder: ObjCBool = false
            return !name.hasPrefix(".") && fm.fileExists(atPath: folder.appendingPathComponent("\(name)/saves").path, isDirectory: &isFolder) && isFolder.boolValue
        }.sorted()
    }

    func lastSave() -> Date? {
        var newest: Date?
        for title in Self.titles(in: data) {
            let walk = FileManager.default.enumerator(at: data.appendingPathComponent("\(title)/saves"), includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
            while let file = walk?.nextObject() as? URL {
                guard let v = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]), v.isRegularFile == true, let d = v.contentModificationDate else { continue }
                newest = max(newest ?? d, d)
            }
        }
        return newest
    }

    /// Copies every game's saves. The copy gets its name only when it is whole.
    func backUp(named name: String) throws {
        let fm = FileManager.default, target = backups.appendingPathComponent(name)
        guard !fm.fileExists(atPath: target.path) else { return }
        let half = backups.appendingPathComponent(".copying-\(UUID().uuidString)")
        do {
            for title in Self.titles(in: data) {
                try fm.createDirectory(at: half.appendingPathComponent(title), withIntermediateDirectories: true)
                try fm.copyItem(at: data.appendingPathComponent("\(title)/saves"), to: half.appendingPathComponent("\(title)/saves"))
            }
            try fm.moveItem(at: half, to: target)
        } catch { try? fm.removeItem(at: half); throw error }
        // Only the automatic copies are thinned out.
        let old = ((try? fm.contentsOfDirectory(atPath: backups.path)) ?? []).filter { $0.hasSuffix("-auto") }.sorted(by: >).dropFirst(10)
        for name in old { try? fm.removeItem(at: backups.appendingPathComponent(name)) }
    }

    /// Copies first, then swaps, so a failed copy leaves the current saves in place.
    func restore(_ backup: URL) throws {
        let fm = FileManager.default, titles = Self.titles(in: backup)
        guard !titles.isEmpty else { throw Problem("There are no saves in this backup.") }
        let fresh = data.appendingPathComponent(".restoring-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: fresh) }
        try fm.createDirectory(at: fresh, withIntermediateDirectories: true)
        for title in titles { try fm.copyItem(at: backup.appendingPathComponent("\(title)/saves"), to: fresh.appendingPathComponent(title)) }
        for title in titles {
            let target = data.appendingPathComponent("\(title)/saves")
            if fm.fileExists(atPath: target.path) { _ = try fm.replaceItemAt(target, withItemAt: fresh.appendingPathComponent(title)) }
            else {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: fresh.appendingPathComponent(title), to: target)
            }
        }
    }
}

/// Fills in its first setup from what this Mac already has: Apple's files out of WinMac's engine, and the game's folder.
/// They go where its own setup puts them. What is there already is never changed, and it still checks everything itself.
struct FloridaSetup {
    var support = FloridaSaves().support
    var engine = Installed.engineLibraries

    var converter: URL { support.appendingPathComponent("lib/libmetalirconverter.dylib") }
    private var native: URL { support.appendingPathComponent("crossarch") }
    private var settings: URL { support.appendingPathComponent("fds.toml") }
    private var state: URL { support.appendingPathComponent("launcher-state.json") }
    private func there(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    var hasApple: Bool { there(converter) }
    /// WinMac's engine can give it Apple's files.
    var canShare: Bool { there(engine.appendingPathComponent("external/D3DMetal.framework/Versions/A/Resources/libmetalirconverter.dylib")) }
    /// It has its own copy of FSR 4 once this is there.
    func hasFSR(in data: URL) -> Bool { there(data.appendingPathComponent("upscalers/fsr4/build/fsr412_model/initializers-lite.bin")) }

    /// `signed` says whether Apple made a file. Their download mark is only taken off after that.
    func fill(game: String, signed: (URL) -> Bool = byApple) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: support, withIntermediateDirectories: true)
        if !hasApple { try copy([("external/D3DMetal.framework/Versions/A/Resources/libmetalirconverter.dylib", "libmetalirconverter.dylib")], to: converter.deletingLastPathComponent(), signed) }
        // With these it runs without Rosetta on macOS 27 and later.
        if !there(native) {
            try copy(["external/CrossArchitecture.framework", "wine/aarch64-unix/libcrossarchitecture.so", "wine/aarch64-windows/libcrossarchitecture.dll"].map { ($0, $0) }, to: native, signed)
        }
        let program = URL(fileURLWithPath: game).appendingPathComponent(GameCheck.program)
        guard !there(settings), there(program), !game.contains(where: \.isNewline) else { return }
        var now: [String: Any] = [:]
        if there(state) {
            guard let old = try? JSONSerialization.jsonObject(with: Data(contentsOf: state)) as? [String: Any] else { return }
            now = old
        }
        guard now["executablePath"] == nil else { return }
        now["executablePath"] = program.path
        try JSONSerialization.data(withJSONObject: now, options: [.prettyPrinted, .sortedKeys]).write(to: state, options: .atomic)
        let quoted = game.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        try Data("[paths]\ngame_dir = \"\(quoted)\"\n".utf8).write(to: settings, options: .atomic)
    }

    /// All of them or none.
    private func copy(_ files: [(from: String, to: String)], to folder: URL, _ signed: (URL) -> Bool) throws {
        let fm = FileManager.default, from = files.map { engine.appendingPathComponent($0.from) }
        // Windows files carry no Mac signature. The one here only comes along with the signed two.
        guard from.allSatisfy(there), from.allSatisfy({ $0.pathExtension == "dll" || signed($0) }) else { return }
        let half = support.appendingPathComponent(".vicemac-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: half) }
        for (source, file) in zip(from, files) {
            let to = half.appendingPathComponent(file.to)
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: source, to: to)
        }
        _ = Model.shell("/usr/bin/xattr", ["-dr", "com.apple.quarantine", half.path])
        if there(folder) { for file in files { try fm.moveItem(at: half.appendingPathComponent(file.to), to: folder.appendingPathComponent(file.to)) } }
        else { try fm.moveItem(at: half, to: folder) }
    }

    static func byApple(_ url: URL) -> Bool { Model.shell("/usr/bin/codesign", ["--verify", "-R=anchor apple", url.path]).status == 0 }
}

/// Installs and opens Florida Driving Sim. Its own app sets the game up and starts it, so its updates can't break a copy of that here.
@MainActor
final class Florida: ObservableObject {
    nonisolated static let bundleID = "com.floridadrivingsim.launcher"
    nonisolated static let standard = URL(fileURLWithPath: "/Applications/Florida Driving Sim.app")

    @Published var app: URL?
    @Published var version: String?
    @Published var available: FloridaRelease?
    @Published var checking = false
    @Published var checkResult: String?
    /// What is being done, while something is.
    @Published var working: String?
    @Published var failure: String?
    @Published var message: String?
    @Published var lastSave: Date?
    @Published var backups: [Backup] = []
    @Published var open = false
    @Published var hasApple = false
    @Published var hasFSR = false
    let setup = FloridaSetup()
    let saves = FloridaSaves()
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.open != Self.running() else { return }
                self.refresh()
            }
        }
    }

    nonisolated static func running() -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    nonisolated static func version(of app: URL) -> String? {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")), info["CFBundleIdentifier"] as? String == bundleID else { return nil }
        return info["CFBundleShortVersionString"] as? String
    }

    func refresh() {
        let personal = Paths.home.appendingPathComponent("Applications/Florida Driving Sim.app")
        app = [Self.standard, personal].first { Self.version(of: $0) != nil }
        version = app.flatMap(Self.version)
        if let have = version, let new = available, !Release.newer(new.version, than: have) { available = nil }
        open = Self.running()
        hasApple = setup.hasApple; hasFSR = setup.hasFSR(in: saves.data)
        lastSave = saves.lastSave()
        let found = (try? FileManager.default.contentsOfDirectory(at: saves.backups, includingPropertiesForKeys: nil)) ?? []
        backups = found.compactMap { url in Model.stamp.date(from: String(url.lastPathComponent.prefix(15))).map { Backup(url: url, date: $0) } }.sorted { $0.date > $1.date }
    }

    func check(manual: Bool = false) {
        guard !checking, working == nil, let have = version else { return }
        checking = true; checkResult = nil
        Task {
            defer { checking = false }
            do {
                let release = try await FloridaRelease.latest()
                available = release.image != nil && Release.newer(release.version, than: have) ? release : nil
                if manual { checkResult = available.map { "Florida Driving Sim \($0.version) is out." } ?? "Florida Driving Sim \(have) is the newest version." }
            } catch { if manual { checkResult = error.localizedDescription } }
        }
    }

    /// Installs the newest version, or replaces the one that is there.
    func install() {
        guard working == nil else { return }
        guard !Self.running() else { message = "Close Florida Driving Sim first."; return }
        failure = nil; working = "Finding the newest version"
        Task {
            let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Installing Florida Driving Sim")
            defer { ProcessInfo.processInfo.endActivity(awake); working = nil; refresh() }
            do {
                let release = try await FloridaRelease.latest()
                if lastSave != nil, !backUp(automatic: true) { throw Problem("Nothing was installed, because your saves couldn’t be backed up first.") }
                working = "Downloading Florida Driving Sim \(release.version)"
                let image = try await release.download()
                defer { try? FileManager.default.removeItem(at: image) }
                working = "Installing Florida Driving Sim \(release.version)"
                let target = app ?? Self.standard
                try await Task.detached { try Self.put(image, version: release.version, at: target) }.value
                available = nil
            } catch { failure = error.localizedDescription }
        }
    }

    /// Copies the app out of its disk image beside its final place, and swaps it in when it is whole.
    nonisolated static func put(_ image: URL, version: String, at target: URL) throws {
        let fm = FileManager.default
        let mount = fm.temporaryDirectory.appendingPathComponent("vicemac-florida-\(UUID().uuidString)")
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: mount) }
        guard Model.shell("/usr/bin/hdiutil", ["attach", image.path, "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path]).status == 0 else { throw Problem("The Florida Driving Sim download couldn’t be opened.") }
        defer { _ = Model.shell("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }
        let new = mount.appendingPathComponent("Florida Driving Sim.app")
        guard Self.version(of: new) == version else { throw Problem("The download isn’t the Florida Driving Sim \(version) it should be.") }
        let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        if let needs = info?["LSMinimumSystemVersion"] as? String {
            let have = ProcessInfo.processInfo.operatingSystemVersion
            guard !Release.newer(needs, than: "\(have.majorVersion).\(have.minorVersion).\(have.patchVersion)") else { throw Problem("Florida Driving Sim \(version) needs macOS \(needs) or newer.") }
        }
        guard Model.shell("/usr/bin/codesign", ["--verify", "--strict", new.path]).status == 0 else { throw Problem("The Florida Driving Sim download is damaged.") }
        let fresh = target.deletingLastPathComponent().appendingPathComponent(".vicemac-\(UUID().uuidString).app")
        defer { try? fm.removeItem(at: fresh) }
        guard Model.shell("/usr/bin/ditto", [new.path, fresh.path]).status == 0 else { throw Problem("Florida Driving Sim couldn’t be copied to Applications. Check the free space and that you may change that folder.") }
        // The player may have opened it during the download.
        guard !running() else { throw Problem("Close Florida Driving Sim, then try again.") }
        if fm.fileExists(atPath: target.path) { _ = try fm.replaceItemAt(target, withItemAt: fresh) } else { try fm.moveItem(at: fresh, to: target) }
    }

    /// Opens its app, where the player presses Play.
    func play(backUpFirst: Bool, game: String) {
        guard working == nil, let app else { return }
        guard !Model.gameRunning() else { message = "The game is already open in WinMac. Close it first."; return }
        if !Self.running(), backUpFirst, lastSave != nil, !backUp(automatic: true) { return }
        guard !Self.running() else { show(app); return }
        working = "Getting it ready"
        let setup = setup
        Task {
            // Without this its own setup asks, as it would anyway.
            await Task.detached { try? setup.fill(game: game) }.value
            working = nil
            show(app)
        }
    }

    private func show(_ app: URL) {
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
            let text = error?.localizedDescription
            Task { @MainActor in
                if let text { self?.message = "Florida Driving Sim couldn’t open: \(text)" }
                self?.refresh()
            }
        }
    }

    @discardableResult
    func backUp(automatic: Bool = false) -> Bool {
        do {
            try FileManager.default.createDirectory(at: saves.backups, withIntermediateDirectories: true)
            try saves.backUp(named: Model.stamp.string(from: Date()) + (automatic ? "-auto" : ""))
            refresh()
            return true
        } catch { message = "Your saves couldn’t be backed up: \(error.localizedDescription)"; return false }
    }

    func restore(_ backup: Backup) {
        guard !Self.running() else { message = "Close Florida Driving Sim before restoring a backup."; return }
        if lastSave != nil, !backUp() { return }
        do { try saves.restore(backup.url); message = "Backup restored. The saves you had before were backed up too." }
        catch { message = "The backup couldn’t be restored: \(error.localizedDescription)" }
        refresh()
    }
}
