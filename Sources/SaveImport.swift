import Foundation

/// A save from another PC version of the game that keeps saves the way WinMac does, such as VODKA:
/// <user>/<service id>/<slot>~<hash>/v<number>/manifest. WinMac wants that under <game id>/saves/<its own user>.
struct SaveImport {
    /// The folder with the slots in it.
    let folder: URL
    let date: Date
    /// Where an archive was unpacked, to be cleaned up.
    let work: URL?

    static let user = "0009000000000001"
    struct Refusal: LocalizedError { let errorDescription: String?; init(_ text: String) { errorDescription = text } }

    static func titleID(game: String) -> String? {
        let config = URL(fileURLWithPath: game).appendingPathComponent("MicrosoftGame.Config")
        guard let text = try? String(contentsOf: config, encoding: .utf8), let r = text.range(of: "<TitleId>[0-9A-Fa-f]{8}</TitleId>", options: .regularExpression) else { return nil }
        return text[r].dropFirst(9).prefix(8).uppercased()
    }

    static func target(title: String, saves: URL) -> URL { saves.appendingPathComponent("\(title)/saves/\(user)") }

    /// Looks in a folder or an archive. The newest save wins when there are several.
    static func find(in source: URL, title: String) throws -> SaveImport {
        let fm = FileManager.default
        var top = source, work: URL?
        if (try? source.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true {
            let out = fm.temporaryDirectory.appendingPathComponent("vicemac-save-\(UUID().uuidString)")
            try fm.createDirectory(at: out, withIntermediateDirectories: true)
            work = out; top = out
            // macOS's own tar reads .zip and .7z, and refuses paths that point outside the folder.
            if Model.shell("/usr/bin/tar", ["-xf", source.path, "-C", out.path]).status != 0 {
                try? fm.removeItem(at: out)
                throw Refusal("\(source.lastPathComponent) couldn’t be unpacked.")
            }
        }
        let found = search(top, depth: 7).compactMap { f in newest(f).map { (f, $0) } }
        guard let best = found.filter({ $0.0.lastPathComponent.uppercased().hasSuffix(title) }).max(by: { $0.1 < $1.1 }) else {
            if let work { try? fm.removeItem(at: work) }
            throw Refusal(found.isEmpty ? "No save was found there. Choose the \(user) folder from VODKA’s data, or a .7z or .zip of it."
                                        : "The save in there belongs to a different game.")
        }
        return SaveImport(folder: best.0, date: best.1, work: work)
    }

    /// Puts it in place. A save that is there already is swapped out only once the new one is fully copied.
    func install(title: String, saves: URL) throws {
        let fm = FileManager.default, user = Self.target(title: title, saves: saves), target = user.appendingPathComponent(folder.lastPathComponent)
        guard folder.resolvingSymlinksInPath().path.lowercased() != target.resolvingSymlinksInPath().path.lowercased() else { throw Refusal("That save is already the one in use.") }
        try fm.createDirectory(at: user, withIntermediateDirectories: true)
        // Outside the user's folder, so WinMac never takes a half-made copy for a save.
        let fresh = saves.appendingPathComponent(".copying-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: fresh) }
        try fm.copyItem(at: folder, to: fresh)
        if fm.fileExists(atPath: target.path) { _ = try fm.replaceItemAt(target, withItemAt: fresh) } else { try fm.moveItem(at: fresh, to: target) }
    }

    func cleanUp() { if let work { try? FileManager.default.removeItem(at: work) } }

    /// Folders that hold at least one complete slot.
    private static func search(_ folder: URL, depth: Int) -> [URL] {
        let inside = folders(folder)
        if inside.contains(where: { isSlot($0) }) { return [folder] }
        return depth == 0 ? [] : inside.flatMap { search($0, depth: depth - 1) }
    }
    private static func isSlot(_ url: URL) -> Bool {
        url.lastPathComponent.range(of: "~[0-9a-f]{16}$", options: .regularExpression) != nil
            && folders(url).contains { $0.lastPathComponent.range(of: "^v[1-9][0-9]*$", options: .regularExpression) != nil && FileManager.default.fileExists(atPath: $0.appendingPathComponent("manifest").path) }
    }
    /// Links are not followed.
    private static func folders(_ url: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])) ?? [])
            .filter { let v = try? $0.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]); return v?.isDirectory == true && v?.isSymbolicLink != true }
    }
    /// The last change, or nil when something in it isn't a plain file or folder.
    private static func newest(_ folder: URL) -> Date? {
        var last: Date?
        let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey, .isDirectoryKey])
        while let f = walk?.nextObject() as? URL {
            guard let v = try? f.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey, .isDirectoryKey]), v.isRegularFile == true || v.isDirectory == true else { return nil }
            if v.isRegularFile == true, let d = v.contentModificationDate { last = max(last ?? d, d) }
        }
        return last
    }
}
