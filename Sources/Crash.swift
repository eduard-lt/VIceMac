import Foundation

/// Why the game closed, in plain words, with things to try. Read from its log and WinMac's crash records.
struct CrashHelp: Identifiable {
    struct Tip: Identifiable {
        let id = UUID()
        let text: String
        /// A setting VIceMac can change for the player.
        var button: String?
        var change: ((inout Options) -> Void)?
    }
    let id = UUID()
    let title: String
    let why: String
    var tips: [Tip]
    let details: String

    /// Everything known about the run that ended.
    struct Run {
        var log = "", record = ""
        var options = Options()
        var opened = true, preparing = false
        var game = GameCheck.complete
        var free: Int64?
        var fsr = false
        /// It ran without Rosetta.
        var arm64 = false
        var mods: [String] = []
        var memoryGB = Options.macMemoryGB
        var macOS = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    }

    static func read(_ run: Run) -> CrashHelp {
        let log = run.log.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
        let all = log + "\n" + run.record
        func said(_ patterns: String...) -> Bool { patterns.contains { all.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil } }
        let o = run.options
        var tips: [Tip] = []
        func done(_ title: String, _ why: String) -> CrashHelp { CrashHelp(title: title, why: why, tips: tips, details: details(log, run.record)) }

        let modsOff = Tip(text: "Start once without mods, to see if one of them is the cause.", button: "Turn Off Mods") { $0.useMods = false }
        let extraOff = Tip(text: "Start once without your \(o.extra.count) advanced setting\(o.extra.count == 1 ? "" : "s").", button: "Pause Them") { $0.useExtra = false }
        func suspects() { if run.arm64 { tips.append(Tip(text: "Start once with Rosetta 2 instead of Native ARM64 Wine.", button: "Use Rosetta") { $0.arm64 = false }) }; if o.useMods { tips.append(modsOff) }; if o.useExtra, !o.extra.isEmpty { tips.append(extraOff) } }
        func lighter() {
            if o.console != .seriesS { tips.append(Tip(text: "Use the Series S version. It needs much less memory.", button: "Use Series S") { $0.console = .seriesS; $0.resolution = nil }) }
            else if o.picture == .p1440 { tips.append(Tip(text: "Lower the resolution to 1080p.", button: "Use 1080p") { $0.resolution = .p1080 }) }
        }

        // What is certain comes first.
        if let warning = run.game.warning {
            tips = [Tip(text: "Copy the game again and let it finish. The Setup page shows when it’s complete.")]
            return done("Your copy of the game isn’t complete", warning)
        }
        if run.game == .missing {
            tips = [Tip(text: "Choose the folder again on the Setup page.")]
            return done("The game’s files are gone", "They were moved, deleted, or are on a drive that isn’t connected.")
        }
        if said("no space left on device") || (run.free ?? .max) < 2_000_000_000 {
            tips = [Tip(text: "Free up at least 10 GB. The Setup page shows what the game uses.")]
            return done("Your Mac’s storage is full", "The game writes graphics files as you play and needs room for them.")
        }
        // A crash record names the file it happened in.
        if o.useMods, let mod = run.mods.first(where: { name in
            all.split(separator: "\n").contains { $0.contains("WinMac: ") && $0.contains(" 0x") && $0.range(of: name + "+0x", options: .caseInsensitive) != nil }
        }) {
            tips = [Tip(text: "Turn off \(mod) on the Mods page, or all mods here.", button: "Turn Off Mods") { $0.useMods = false }]
            return done("A mod crashed the game", "The error happened inside \(mod).")
        }
        if said("commit limit reached", "heap is out of memory", "allocator refused", "no Metal buffer for a step of the arena") {
            if !o.memorySaver, Options.smallMemory(run.memoryGB) { tips.append(Tip(text: "Turn on memory saving for 16 GB Macs.", button: "Turn On") { $0.memorySaver = true }) }
            if o.wideCostsMemory { tips.append(Tip(text: "Turn off “Fill the MacBook screen”. It needs about 1.3 GB more, even in 720p.", button: "Turn Off") { $0.fillScreen = false }) }
            lighter()
            tips.append(Tip(text: "Close other big apps, such as browsers, before you play."))
            suspects()
            return done("The game ran out of memory", "It asked for more memory than your Mac could give.")
        }
        if said("mtl4 halting further submissions", "host GPU hang", "mtl4 .* failed: domain=") {
            if o.frameGeneration { tips.append(Tip(text: "Turn off frame generation.", button: "Turn Off") { $0.frameGeneration = false }) }
            if o.fsr4, run.fsr { tips.append(Tip(text: "Turn off FSR 4. The game uses Apple’s MetalFX instead.", button: "Turn Off") { $0.fsr4 = false }) }
            lighter(); suspects()
            // Paused switches would all come back with this one, so it's only offered when that can't happen.
            if o.useExtra || o.extra.isEmpty, o.extra["WINMAC_METAL4_CMD"] != "0" {
                tips.append(Tip(text: "Use Apple’s older graphics path. WinMac suggests it for freezes and graphics errors, and it can be slower.", button: "Use It") { $0.extra["WINMAC_METAL4_CMD"] = "0"; $0.useExtra = true })
            }
            return done("The graphics chip stopped answering", "It got stuck on the picture, and WinMac closed the game to protect your Mac.")
        }
        if run.macOS == 26, said("0xc0000094") {
            tips = [Tip(text: "Update WinMac on the Setup page. Newer versions fix this.")]
            if o.useExtra || o.extra.isEmpty { tips.append(Tip(text: "Or turn off Apple’s newer graphics compiler.", button: "Turn Off") { $0.extra["WINMAC_METAL_MTL4_COMPILER"] = "0"; $0.useExtra = true }) }
            return done("A known problem on macOS 26", "WinMac lists this error for macOS 26. It happens while the game starts.")
        }
        if said("unimplemented import") {
            suspects()
            tips.append(Tip(text: "Look for a WinMac update on the Setup page, or report it."))
            return done("The game needs something WinMac can’t do yet", "It asked for a part of the console that WinMac doesn’t have.")
        }

        // From here on it's a guess, so it says so.
        if run.preparing {
            tips = [Tip(text: "Try again. What was prepared already is kept.")]; suspects()
            return done("The graphics couldn’t be prepared", "The log doesn’t name a cause VIceMac knows.")
        }
        if log.contains(" containers (") {
            tips = [Tip(text: "Start the game again. After new picture settings the first start can close by itself once.")]; suspects(); lighter()
            return done("The game closed after preparing graphics", "This can happen once after an update or new picture settings.")
        }
        suspects()
        tips.append(Tip(text: "Start the game again. If it closes at the same place, copy the report and look through WinMac’s issues for it."))
        lighter()
        return run.opened ? done("The game closed unexpectedly", "The log doesn’t name a cause VIceMac knows.")
                          : done("The game stopped before it opened", "The log doesn’t name a cause VIceMac knows.")
    }

    /// The few lines worth showing: errors, or else the end of the log.
    static func details(_ log: String, _ record: String) -> String {
        let lines = (log + "\n" + record).split(separator: "\n").map(String.init)
        let bad = lines.filter { $0.range(of: #"WinMac: .*0x|panic|\bERROR\b|mtl4 .*(failed|halting)|limit reached|No space left"#, options: .regularExpression) != nil }
        return (bad.isEmpty ? lines.suffix(4) : bad.suffix(6)).map { String($0.prefix(300)) }.joined(separator: "\n")
    }

    /// WinMac adds every crash to one file, each under its time. Only those since the start count.
    static func records(_ text: String, since: Date) -> String {
        text.components(separatedBy: "unix time ").dropFirst().filter { (Double($0.prefix { $0.isNumber }) ?? 0) >= since.timeIntervalSince1970 - 2 }.joined(separator: "\n")
    }
}
