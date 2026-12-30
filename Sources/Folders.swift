import AppKit

/// A WinMac the player set up themselves, such as a fork. VIceMac runs it and never changes its code.
struct AddedWinMac: Codable, Equatable, Identifiable {
    let path: String
    /// The saves are shared, so they were copied before this one first ran.
    var savesKept = false
    var id: String { path }
    var name: String { Self.short(path) }

    static func short(_ path: String) -> String { path.hasPrefix(Paths.home.path + "/") ? "~" + path.dropFirst(Paths.home.path.count) : path }

    static var all: [AddedWinMac] {
        get { UserDefaults.standard.data(forKey: "winmacFolders").flatMap { try? JSONDecoder().decode([AddedWinMac].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "winmacFolders") }
    }
    /// The folder to use from the next start on. Nil for the official one.
    static var chosen: String? {
        get { UserDefaults.standard.string(forKey: "winmacFolder") }
        set { UserDefaults.standard.set(newValue, forKey: "winmacFolder") }
    }

    /// The environment goes first. A chosen folder that is gone, on a drive that isn't connected, gives way to the official one.
    static func pick(env: String?, chosen: String?, official: URL) -> URL {
        if let env { return URL(fileURLWithPath: env) }
        if let chosen, Installed.winmacVersion(in: URL(fileURLWithPath: chosen)) != nil { return URL(fileURLWithPath: chosen) }
        return official
    }

    /// Checks a folder before it joins the list. The path is written as the system knows it, because running games are found by it.
    static func check(_ url: URL, official: URL = Paths.official) throws -> AddedWinMac {
        func real(_ u: URL) -> String { (try? u.resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath ?? u.path }
        let folder = URL(fileURLWithPath: real(url.resolvingSymlinksInPath()))
        guard folder.path != real(official.resolvingSymlinksInPath()) else { throw Problem("That is the official WinMac, which is in the list already.") }
        guard let version = Installed.winmacVersion(in: folder) else { throw Problem("There is no WinMac in this folder. Choose the one with setup.sh in it.") }
        guard Installed.engineReady(for: version, in: folder) else {
            throw Problem("This WinMac has no engine for its version yet. Run setup.sh or tools/macos/install-engine.sh in that folder, then add it again.")
        }
        return AddedWinMac(path: folder.path)
    }

    static func isCheckout(_ folder: URL) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path) }

    /// Not for the official folder: there the ready-built program runs, also in a checkout.
    static func buildsItself(_ folder: URL) -> Bool { Paths.env["VICEMAC_WINMAC"] == nil && folder.path != Paths.official.path && isCheckout(folder) }

    /// A checkout with the ready-built engine would run the official program and leave the changes in its code out.
    static func switches(for folder: URL, _ env: [String: String]) -> [String: String] {
        guard isCheckout(folder) else { return env }
        var e = env
        if e["WINMAC_PREBUILT"] == nil { e["WINMAC_PREBUILT"] = "0" }
        e["PATH"] = Paths.home.appendingPathComponent(".cargo/bin").path + ":" + (e["PATH"] ?? "/usr/bin:/bin")
        return e
    }

    /// Finds running games. Every WinMac here counts, since they share the saves.
    static func pattern(_ folders: [String]) -> String {
        "(" + folders.map(NSRegularExpression.escapedPattern).joined(separator: "|") + ")/.*(winmac[.]exe run|winmac[.]sh run|release/winmac translate)"
    }

    /// Opens VIceMac again once this one has quit. Test folders from the environment go along.
    @MainActor static func restart() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "pid=$1 app=$2; shift 2; while kill -0 \"$pid\" 2>/dev/null; do sleep 0.1; done; exec open \"$@\" \"$app\"", "restart", "\(getpid())", Bundle.main.bundlePath]
            + Paths.env.filter { $0.key.hasPrefix("VICEMAC_") }.flatMap { ["--env", "\($0.key)=\($0.value)"] }
        do { try p.run(); NSApp.terminate(nil) } catch { NSSound.beep() }
    }
}
