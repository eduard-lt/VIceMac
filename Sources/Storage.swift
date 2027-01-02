import Foundation

/// Whether the game's folder holds a whole copy.
enum GameCheck: Equatable {
    case missing, incomplete([String]), complete

    /// Every version has these.
    static let program = "game_scarlett_master.exe"
    static let archives = ["anim", "appdata0", "audio", "common", "data", "levels", "movies", "navmeshes", "packs", "script", "shaders", "textures"].map { $0 + ".rpf" }
    /// Exact sizes, by the size of the program they came with. Another version of the game is only checked for missing and empty files.
    static let known: [Int64: [String: Int64]] = [120_181_760: [
        "anim.rpf": 4_407_626_384, "appdata0.rpf": 8_880, "audio.rpf": 28_543_454_672, "common.rpf": 6_642_192, "data.rpf": 481_544_304,
        "levels.rpf": 76_155_065_056, "movies.rpf": 8_832_481_776, "navmeshes.rpf": 6_707_512_496, "packs.rpf": 4_798_213_264,
        "script.rpf": 4_358_960, "shaders.rpf": 411_695_600, "textures.rpf": 192_585_024,
    ]]

    static func look(_ folder: String) -> GameCheck {
        judge { name in
            let path = URL(fileURLWithPath: folder).appendingPathComponent(name).resolvingSymlinksInPath().path
            return ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.int64Value
        }
    }

    /// `size` gives a file's size, or nil when it isn't there.
    static func judge(_ size: (String) -> Int64?) -> GameCheck {
        guard let main = size(program) else { return .missing }
        var wrong = main == 0 ? ["\(program) is empty"] : []
        for name in archives {
            guard let has = size(name) else { wrong.append("\(name) is missing"); continue }
            // Mods can make a file bigger, so only a shorter one counts.
            if let full = known[main]?[name], has < full { wrong.append("\(name) has \(Storage.text(has)) of \(Storage.text(full))") }
            else if has == 0 { wrong.append("\(name) is empty") }
        }
        return wrong.isEmpty ? .complete : .incomplete(wrong)
    }

    var warning: String? {
        guard case .incomplete(let wrong) = self else { return nil }
        return "Your copy of the game isn’t complete: \(wrong.prefix(3).joined(separator: ", "))\(wrong.count > 3 ? " and \(wrong.count - 3) more" : ""). If it’s still being copied, wait until that’s done."
    }
}

/// What takes up space.
struct Storage: Equatable {
    struct Part: Identifiable, Equatable { let title: String, detail: String, url: URL; var bytes: Int64; var id: String { title } }
    var parts: [Part] = []

    static let graphics = Paths.winmac.appendingPathComponent("target/wineprefix-play/drive_c/users/crossover/AppData/Local/winmac/cache")

    /// Native ARM64 Wine keeps its own. Only those that are there.
    static var caches: [URL] {
        let fm = FileManager.default
        return ([graphics] + ARM64.wines.dropFirst().compactMap { _, prefix in
            let users = Paths.winmac.appendingPathComponent("target/\(prefix)/drive_c/users")
            return ((try? fm.contentsOfDirectory(at: users, includingPropertiesForKeys: nil)) ?? [])
                .map { $0.appendingPathComponent("AppData/Local/winmac/cache") }.first { fm.fileExists(atPath: $0.path) }
        }).filter { fm.fileExists(atPath: $0.path) }
    }

    static func text(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    static func free() -> Int64? {
        let v = try? Paths.home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage
    }

    /// Reads whole folders, so keep it off the main thread.
    static func measure(game: String) -> Storage {
        let cache = caches.reduce(0) { $0 + size($1) }
        return Storage(parts: [
            Part(title: "Game", detail: "Your own copy", url: URL(fileURLWithPath: game), bytes: size(URL(fileURLWithPath: game))),
            Part(title: "Prepared graphics", detail: "Grows as you play and when you change picture settings", url: graphics, bytes: cache),
            Part(title: "WinMac and its engine", detail: "What runs the game", url: Paths.winmac, bytes: max(0, size(Paths.winmac) - cache)),
            Part(title: "Saves", detail: "Your progress", url: Paths.saves, bytes: size(Paths.saves)),
            Part(title: "Save backups", detail: "Made by VIceMac", url: Paths.backups, bytes: size(Paths.backups)),
        ].filter { FileManager.default.fileExists(atPath: $0.url.path) })
    }

    /// What earlier WinMac versions prepared. A new shader translator or Apple converter starts a new folder in these two.
    /// Folders of the current converter (the -c part of the name) all stay: some settings have their own.
    static func leftovers(in cache: URL = graphics) -> [URL] {
        ["metal", "shaders"].flatMap { kind -> [URL] in
            let all = (try? FileManager.default.contentsOfDirectory(at: cache.appendingPathComponent(kind), includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey])) ?? []
            func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
            func maker(_ u: URL) -> String { let n = u.lastPathComponent; return n.range(of: "-c[0-9a-f]{16}", options: .regularExpression).map { String(n[$0]) } ?? n }
            let folders = all.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            guard let newest = folders.max(by: { date($0) < date($1) }) else { return [] }
            return folders.filter { maker($0) != maker(newest) }
        }
    }

    /// Removes prepared graphics. WinMac makes again what it misses. Nothing else is in this folder.
    static func clear(everything: Bool, in cache: URL = graphics) throws {
        let fm = FileManager.default
        for url in everything ? try fm.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil) : leftovers(in: cache) { try fm.removeItem(at: url) }
    }

    /// The space a folder takes on the disk. du counts what is really used, and leaves links alone.
    static func size(_ folder: URL) -> Int64 {
        let out = Model.shell("/usr/bin/du", ["-skx", folder.path]).output
        return (out.split(separator: "\n").last?.split(separator: "\t").first.flatMap { Int64($0) } ?? 0) * 1024
    }
}
