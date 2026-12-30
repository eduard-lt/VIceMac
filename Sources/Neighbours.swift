import AppKit

/// An open app that takes a lot of memory away from the game.
struct Neighbour: Identifiable, Equatable {
    let id: pid_t, name: String, bytes: Int64

    /// `ps` lines of resident kilobytes and a path. An app's helpers live inside its bundle, so they count towards it.
    static func large(_ apps: [(pid: pid_t, name: String, path: String)], ps: String) -> [Neighbour] {
        var sums: [pid_t: Int64] = [:]
        for line in ps.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2, let kb = Int64(parts[0]), let app = apps.first(where: { parts[1].hasPrefix($0.path + "/") }) else { continue }
            sums[app.pid, default: 0] += kb * 1024
        }
        return apps.compactMap { a in sums[a.pid].map { Neighbour(id: a.pid, name: a.name, bytes: $0) } }.filter { $0.bytes >= 1 << 30 }.sorted { $0.bytes > $1.bytes }
    }

    /// Worth a word when they hold an eighth of the memory.
    static func crowded(_ all: [Neighbour], memoryGB: Int = Options.macMemoryGB) -> Bool { all.reduce(0) { $0 + $1.bytes } >= Int64(memoryGB) << 27 }

    @MainActor static func look() async -> [Neighbour] {
        let apps = NSWorkspace.shared.runningApplications.compactMap { a -> (pid: pid_t, name: String, path: String)? in
            guard a.activationPolicy == .regular, a.processIdentifier != getpid(), a.bundleIdentifier != "com.apple.finder", let path = a.bundleURL?.path else { return nil }
            return (a.processIdentifier, a.localizedName ?? "App", path)
        }
        return await Task.detached { large(apps, ps: Model.shell("/bin/ps", ["-axo", "rss=,comm="]).output) }.value
    }
}
