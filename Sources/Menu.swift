import Foundation

/// What the player chose in the game's own F10 menu. WinMac keeps it in settings.ini beside the saves, and some of it wins over the launcher.
struct MenuChoice: Identifiable, Equatable {
    let id: String, name: String, saved: String

    /// Its name in the file, the switch it beats, our name for it, and what the game does without that switch.
    private static let winners: [(key: String, beats: String, name: String, usual: String)] = [
        ("frame_rate", "WINMAC_FRAME_RATE", "Frame rate limit", "30"),
        ("anti_lag", "WINMAC_ANTI_LAG", "Anti-lag", "1"),
        ("detail_distance", "WINMAC_DRAW_SCALE", "Object detail distance", "0.7"),
        ("frame_counter", "WINMAC_METAL_FPS_OVERLAY", "Frame rate counter", "1"),
        ("hdr", "WINMAC_HDR", "HDR", "0"),
        ("hdr_paper_white", "WINMAC_HDR_SCENE_WHITE", "HDR brightness", ""),
        ("hdr_shadows", "WINMAC_HDR_SHADOWS", "HDR dark areas", "0"),
    ]

    /// Lines such as "hdr = on ; note". Those left at default say nothing.
    static func read(_ text: String) -> [String: String] {
        var all: [String: String] = [:]
        for line in text.components(separatedBy: .newlines) {
            let parts = (line.split(separator: ";", omittingEmptySubsequences: false).first ?? "").split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, !parts[1].isEmpty { all[parts[0]] = parts[1] == "default" ? nil : parts[1] }
        }
        return all
    }

    /// The choices that differ from what this app sends.
    static func wins(_ saved: [String: String], over sent: [String: String]) -> [MenuChoice] {
        func plain(_ v: String) -> String { let w = ["on": "1", "off": "0"][v] ?? v; return Double(w).map { "\($0)" } ?? w }
        let hdr = plain(saved["hdr"] ?? sent["WINMAC_HDR"] ?? "0") == plain("1")
        return winners.compactMap { w in
            guard let has = saved[w.key], plain(has) != plain(sent[w.beats] ?? w.usual), hdr || !w.key.hasPrefix("hdr_") else { return nil }
            return MenuChoice(id: w.key, name: w.name, saved: has)
        }
    }

    /// The file with these choices back at default. Everything else stays as it is.
    static func clear(_ keys: [String], in text: String) -> String {
        keys.reduce(text) { $0.replacingOccurrences(of: "(?m)^([ \\t]*\($1)[ \\t]*=[ \\t]*)[^;\\s]+", with: "$1default", options: .regularExpression) }
    }
}
