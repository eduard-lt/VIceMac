import Foundation

/// Plugins for WinMac's own mod loader: .asi and .dll files in one folder, which WINMAC_MODS_DIR names.
/// The game's folder is never touched.
struct Mod: Identifiable, Equatable {
    enum Kind { case plugin, script }
    enum Result: Equatable { case loaded, failed(String) }
    let url: URL, kind: Kind
    var id: String { url.path }
    /// ViceHook marks a plugin that is turned off the same way, so its own Mods page and this one agree.
    var on: Bool { kind == .script || url.pathExtension.lowercased() != "off" }
    /// The file's name when it is on.
    var name: String { on ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent }

    static let folder = Paths.support.appendingPathComponent("VIceMacMods")
    /// The Mac's / is drive Z: for the game.
    static var windowsFolder: String { "Z:" + folder.path.replacingOccurrences(of: "/", with: "\\") }

    struct Refusal: LocalizedError { let errorDescription: String?; init(_ text: String) { errorDescription = text } }

    static func isPlugin(_ name: String) -> Bool { [".asi", ".dll"].contains { name.lowercased().hasSuffix($0) } }

    static func list(_ folder: URL = folder) -> [Mod] {
        let plugins = inside(folder).filter { !isFolder($0) }.map { Mod(url: $0, kind: .plugin) }.filter { isPlugin($0.name) }
        let scripts = inside(folder.appendingPathComponent("scripts")).filter { exists($0.appendingPathComponent("main.lua")) }.map { Mod(url: $0, kind: .script) }
        return plugins.sorted { $0.name.lowercased() < $1.name.lowercased() } + scripts.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    func turn(on: Bool) throws {
        guard kind == .plugin, on != self.on else { return }
        let target = on ? url.deletingPathExtension() : url.appendingPathExtension("off")
        // An older copy with that name can be left from adding the mod by hand.
        if Self.exists(target) { try FileManager.default.trashItem(at: target, resultingItemURL: nil) }
        try FileManager.default.moveItem(at: url, to: target)
    }

    /// What the last start said about it. Nil when the log doesn't mention it.
    func result(in log: String) -> Result? {
        guard kind == .plugin, on else { return nil }
        for line in log.split(separator: "\n").reversed() where line.contains("\\" + name) {
            if line.contains("mod  "), line.contains("loaded") || line.contains("deferred") { return .loaded }
            if line.contains("mods: loaded") || line.contains("mods: deferred") { return .loaded }
            if line.contains("mods: LoadLibraryW failed") {
                let code = line.range(of: #"code=\d+"#, options: .regularExpression).map { String(line[$0].dropFirst(5)) } ?? ""
                return .failed(code == "126" ? "It needs another file that isn’t here." : "Windows error \(code).")
            }
        }
        return nil
    }

    // MARK: Adding

    /// Adds a plugin, a folder or a .zip, and returns the names of what was added.
    static func add(_ source: URL, to folder: URL = folder) throws -> [String] {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if isFolder(source) { return try add(contentsOf: source, named: source.lastPathComponent, to: folder) }
        if isPlugin(source.lastPathComponent) { try copy(source, to: folder); return [source.lastPathComponent] }
        guard source.pathExtension.lowercased() == "zip" else { throw Refusal("VIceMac can add .asi and .dll files, .zip files and folders. Unpack other archives first.") }
        let work = fm.temporaryDirectory.appendingPathComponent("vicemac-mod-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        // unzip leaves out paths that point outside the folder. Status 1 is only a warning.
        guard Model.shell("/usr/bin/unzip", ["-q", "-o", source.path, "-d", work.path]).status <= 1 else { throw Refusal("\(source.lastPathComponent) couldn’t be unpacked.") }
        return try add(contentsOf: work, named: source.deletingPathExtension().lastPathComponent, to: folder)
    }

    private static func add(contentsOf top: URL, named name: String, to folder: URL) throws -> [String] {
        let files = everything(in: top)
        if files.contains(where: { $0.pathExtension.lowercased() == "rpf" || $0.lastPathComponent == "vicerpf-mod.json" }) {
            throw Refusal("This mod changes the game’s own files. VIceMac only adds mods that leave them alone.")
        }
        // The plugins nearest the top are the mod. Their neighbours, such as settings and scripts, come along.
        if let root = files.filter({ isPlugin($0.lastPathComponent) }).map({ $0.deletingLastPathComponent() }).min(by: { $0.pathComponents.count < $1.pathComponents.count }) {
            let plugins = inside(root).filter { !isFolder($0) && isPlugin($0.lastPathComponent) }
            for p in plugins { try check(p) }
            let skipFolders: Set = ["docs", "doc", "src", "source", "sdk", "examples", "tools", "licenses"], skipFiles: Set = ["exe", "bat", "cmd", "ps1", "sh", "md", "txt", "pdf", "pdb", "lib", "h", "png", "jpg", "sha256"]
            for item in inside(root) {
                if isFolder(item) { if !skipFolders.contains(item.lastPathComponent.lowercased()) { try merge(item, into: folder.appendingPathComponent(item.lastPathComponent)) } }
                else if !skipFiles.contains(item.pathExtension.lowercased()) { try copy(item, to: folder) }
            }
            return plugins.map(\.lastPathComponent).sorted()
        }
        let scripts = files.filter { $0.lastPathComponent == "main.lua" }.map { $0.deletingLastPathComponent() }
        guard !scripts.isEmpty else { throw Refusal("No mod was found in \(name). VIceMac looks for .asi and .dll plugins, and for Lua mods with a main.lua.") }
        return try scripts.map { script in
            let own = script.standardizedFileURL == top.standardizedFileURL ? name : script.lastPathComponent
            try merge(script, into: folder.appendingPathComponent("scripts").appendingPathComponent(own))
            return own
        }
    }

    private static func check(_ plugin: URL) throws {
        let head = try FileHandle(forReadingFrom: plugin).read(upToCount: 2)
        guard head == Data("MZ".utf8) else { throw Refusal("\(plugin.lastPathComponent) isn’t a Windows plugin.") }
    }

    private static let settings: Set = ["ini", "cfg", "toml"]

    /// Replaces an older copy, but keeps settings that are there already, and keeps a mod off that was turned off.
    private static func copy(_ file: URL, to folder: URL) throws {
        let fm = FileManager.default
        var target = folder.appendingPathComponent(file.lastPathComponent)
        if isPlugin(file.lastPathComponent) {
            try check(file)
            if exists(target.appendingPathExtension("off")) { target.appendPathExtension("off") }
        }
        guard file.standardizedFileURL != target.standardizedFileURL else { return }
        if exists(target) {
            if settings.contains(file.pathExtension.lowercased()) { return }
            // Copy beside it first, so a failed copy leaves the old one.
            let fresh = folder.appendingPathComponent(".adding-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: fresh) }
            try fm.copyItem(at: file, to: fresh)
            _ = try fm.replaceItemAt(target, withItemAt: fresh)
        } else { try fm.copyItem(at: file, to: target) }
    }

    private static func merge(_ from: URL, into folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for item in inside(from) { if isFolder(item) { try merge(item, into: folder.appendingPathComponent(item.lastPathComponent)) } else { try copy(item, to: folder) } }
    }

    // MARK: Files

    private static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    private static func isFolder(_ url: URL) -> Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
    /// Links are left out: a mod could point one at any file on the Mac.
    private static func inside(_ folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true && $0.lastPathComponent != "__MACOSX" }
    }
    private static func everything(in folder: URL) -> [URL] { inside(folder).flatMap { isFolder($0) ? everything(in: $0) : [$0] } }
}
