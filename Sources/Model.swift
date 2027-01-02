import AppKit
import SwiftUI

/// Where everything lives. The two environment overrides exist so the app can be tested on copies.
enum Paths {
    static let env = ProcessInfo.processInfo.environment
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let official = home.appendingPathComponent("WinMac")
    /// Fixed until VIceMac opens again, so nothing changes folders halfway.
    static let winmac = AddedWinMac.pick(env: env["VICEMAC_WINMAC"], chosen: AddedWinMac.chosen, official: official)
    /// True for a WinMac the player added. VIceMac doesn't install or update anything there.
    static let added = env["VICEMAC_WINMAC"] == nil && winmac != official
    static let support = URL(fileURLWithPath: env["VICEMAC_SUPPORT"] ?? home.appendingPathComponent("Library/Application Support/WinMac").path)
    /// Points Apple's tools at Xcode when the command line tools are the selected ones, so nobody needs sudo xcode-select.
    static var xcode: [String: String] {
        let dir = "/Applications/Xcode.app/Contents/Developer"
        return env["DEVELOPER_DIR"] == nil && FileManager.default.fileExists(atPath: dir) ? ["DEVELOPER_DIR": dir] : [:]
    }
    static let backups = support.appendingPathComponent("VIceMacBackups")
    /// The FSR 4 package WinMac was set up with. Its name ends in its version.
    static var fsr: URL? {
        ((try? FileManager.default.contentsOfDirectory(at: support, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix("fsr4-native-macos") }
            .max { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedAscending }
    }
    static let log = winmac.appendingPathComponent("bench-logs/vicemac.log")
    static var saves: URL {
        // tools/macos/saves-folder.sh records a moved saves folder in this file.
        let pointer = support.appendingPathComponent("saves-folder")
        if let line = (try? String(contentsOf: pointer, encoding: .utf8))?.split(separator: "\n").first, line.hasPrefix("/") {
            return URL(fileURLWithPath: String(line))
        }
        return support.appendingPathComponent("Saves")
    }
}

enum Lighting: String, Codable, CaseIterable, Identifiable {
    case rays, fill
    var id: String { rawValue }
    var title: String { self == .rays ? "Ray traced" : "Simple" }
    var detail: String {
        self == .rays ? "The game’s own lighting. Natural skies, shadows and reflections."
                      : "Skips ray tracing. Lighter on the Mac, but skies can glare and nights look flat."
    }
    var symbol: String { self == .rays ? "sun.haze.fill" : "bolt.fill" }

    /// Where a new player starts. As WinMac advises: rays from M5 on, and only with more than 16 GB. An unknown chip starts without.
    static func standard(chip: String = macChip, memoryGB: Int = Options.macMemoryGB) -> Lighting {
        (generation(chip) ?? 0) >= 5 && !Options.smallMemory(memoryGB) ? .rays : .fill
    }
    /// 5 for every M5.
    static func generation(_ chip: String = macChip) -> Int? {
        let words = chip.split(separator: " ")
        return words.count > 1 && words[0] == "Apple" && words[1].first == "M" ? Int(words[1].dropFirst()) : nil
    }
    /// Such as "Apple M3 Pro".
    static let macChip: String = {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var text = [CChar](repeating: 0, count: size)
        return sysctlbyname("machdep.cpu.brand_string", &text, &size, nil, 0) == 0 ? String(cString: text) : ""
    }()
}

/// Which console's version of the game runs.
enum Console: String, Codable, CaseIterable, Identifiable {
    /// WinMac has no console called PS5 Pro. It is Series X with WINMAC_PRO_LOOK on top.
    case seriesS = "series-s", seriesX = "series-x", ps5Pro = "ps5-pro"
    var id: String { rawValue }
    var title: String { switch self { case .seriesS: "Series S"; case .seriesX: "Series X"; case .ps5Pro: "PS5 Pro look" } }
    var detail: String {
        switch self {
        case .seriesS: "The game’s lighter graphics. Faster, and the one WinMac is tested with most."
        case .seriesX: "The game’s richer graphics. Much slower, and best with more than 24 GB of memory."
        case .ps5Pro: "Series X with shadows, water, hair, textures and reflections turned up. The slowest, and new in WinMac."
        }
    }
    var symbol: String { switch self { case .seriesS: "hare.fill"; case .seriesX: "tv.fill"; case .ps5Pro: "sparkles.tv.fill" } }
    /// WinMac offers the PS5 Pro look from 24 GB of memory.
    static func offered(memoryGB: Int = Int(ProcessInfo.processInfo.physicalMemory >> 30)) -> [Console] { memoryGB >= 24 ? allCases : [.seriesS, .seriesX] }
    var standard: Resolution { self == .seriesS ? .p1080 : .p1440 }
    /// Series S holds 1920x1080 at most, except in the MacBook's 16:10 shape, which WinMac draws another way.
    func resolutions(fill: Bool) -> [Resolution] {
        switch self { case .seriesS: fill ? [.p720, .p1080, .p1440] : [.p720, .p1080]; case .seriesX, .ps5Pro: Resolution.allCases }
    }
}

/// The size of the finished picture.
enum Resolution: String, Codable, CaseIterable, Identifiable {
    case p720, p1080, p1440, p2160
    var id: String { rawValue }
    var title: String { switch self { case .p720: "720p"; case .p1080: "1080p"; case .p1440: "1440p"; case .p2160: "4K" } }
    /// The 16:10 sizes fill a MacBook screen.
    func size(fill: Bool) -> (width: Int, height: Int) {
        switch self {
        case .p720: fill ? (1280, 800) : (1280, 720)
        case .p1080: fill ? (1728, 1080) : (1920, 1080)
        case .p1440: fill ? (2304, 1440) : (2560, 1440)
        case .p2160: fill ? (3456, 2160) : (3840, 2160)
        }
    }
}

enum Sharpness: String, Codable, CaseIterable, Identifiable {
    case fastest = "44%", fast = "50%", balanced, sharp = "62%", sharpest = "quality"
    var id: String { rawValue }
    var title: String { switch self { case .fastest: "Fastest"; case .fast: "Faster"; case .balanced: "Balanced"; case .sharp: "Sharper"; case .sharpest: "Sharpest" } }
    /// How much of each side the game draws itself, before upscaling.
    var share: Double { switch self { case .fastest: 0.44; case .fast: 0.5; case .balanced: 0.58; case .sharp: 0.62; case .sharpest: 2.0 / 3 } }
}

enum Prompts: String, Codable, CaseIterable, Identifiable {
    case playstation, xbox, nintendo, keyboard, auto
    var id: String { rawValue }
    var title: String { switch self { case .playstation: "PlayStation"; case .xbox: "Xbox"; case .nintendo: "Nintendo"; case .keyboard: "Keyboard"; case .auto: "Automatic" } }
}

enum AppIcon: String, Codable, CaseIterable, Identifiable {
    case launcher, game
    var id: String { rawValue }
    var title: String { self == .launcher ? "VIceMac" : "Grand Theft Auto VI" }
}

struct Options: Codable, Equatable {
    var icon = AppIcon.launcher
    var console = Console.seriesS
    var lighting = Lighting.standard()
    /// Raised when defaults change in a way older saved settings should pick up once.
    var revision = 2
    var sharpness = Sharpness.sharp
    var fillScreen = true
    /// Nil follows the console.
    var resolution: Resolution?
    /// The game's own limit is 30.
    var frameLimit = 30
    /// WinMac leaves it out by itself where macOS or the Mac doesn’t have it.
    var frameGeneration = true
    /// Frames a second that frame generation keeps up, whatever the game makes. 0 shows one made-up frame for each real one.
    var steadyRate = Options.standardSteadyRate()
    /// AMD's Redstone makes the frames, where it is installed. Otherwise Apple's MetalFX does.
    var redstone = false
    /// Reads the controller and the keys as late as possible.
    var antiLag = true
    /// Less grain and flicker in fast motion. Only for MetalFX, not FSR 4.
    var calmMotion = false
    /// Plays without Rosetta where that Wine is installed.
    var arm64 = true
    var motionBlur = true
    var hdr = false
    /// How bright plain white is in HDR, in nits. Nil keeps the game's own.
    var hdrWhite: Int?
    /// Lifts dark places in HDR. 0 leaves them alone.
    var hdrShadows = 0.0
    /// Shares of the game's own number. Nil leaves it to WinMac, which uses half.
    var traffic: Double?
    var crowds: Double?
    var fsr4 = true
    var viewDistance = 0.7
    var depthOfField = true
    var vignette = true
    var heatHaze = true
    var cleanEdges = false
    var lampFix = false
    var counter = true
    var darkEdges = true
    var aimVignette = true
    var firstPerson = false
    /// Degrees. Nil keeps the game's own.
    var firstPersonFOV: Int?
    /// WinMac's rain while roaming, drawn after upscaling so it stays visible.
    var rainFix = false
    var skipIntro = false
    var prompts = Prompts.playstation
    var vibration = true
    var autoBackup = true
    var autoUpdateCheck = true
    /// WinMac's own switches for Macs with 16 GB. Does nothing on bigger ones.
    var memorySaver = true
    /// WinMac switches set on the Advanced page. They win over everything above.
    var extra: [String: String] = [:]
    var useExtra = true
    /// Mods run other people's programs inside the game, so they start off.
    var useMods = false
    var game = Paths.home.appendingPathComponent("Downloads/Grand Theft Auto VI").path

    init() {}
    /// Missing keys keep their defaults, so a newer version of the app reads older settings.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ v: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? v }
        console = get(.console, console); lighting = get(.lighting, lighting); sharpness = get(.sharpness, sharpness)
        resolution = get(.resolution, resolution); frameLimit = get(.frameLimit, frameLimit)
        fillScreen = get(.fillScreen, fillScreen); frameGeneration = get(.frameGeneration, frameGeneration)
        // Someone with saved settings keeps what they had, so this starts off for them.
        steadyRate = get(.steadyRate, 0); redstone = get(.redstone, redstone); antiLag = get(.antiLag, antiLag)
        calmMotion = get(.calmMotion, calmMotion); arm64 = get(.arm64, arm64)
        hdrWhite = get(.hdrWhite, hdrWhite); hdrShadows = get(.hdrShadows, hdrShadows); traffic = get(.traffic, traffic); crowds = get(.crowds, crowds)
        hdr = get(.hdr, hdr); fsr4 = get(.fsr4, fsr4); viewDistance = get(.viewDistance, viewDistance)
        depthOfField = get(.depthOfField, depthOfField); vignette = get(.vignette, vignette); heatHaze = get(.heatHaze, heatHaze)
        cleanEdges = get(.cleanEdges, cleanEdges); lampFix = get(.lampFix, lampFix); counter = get(.counter, counter)
        darkEdges = get(.darkEdges, darkEdges); aimVignette = get(.aimVignette, aimVignette); rainFix = get(.rainFix, rainFix)
        firstPerson = get(.firstPerson, firstPerson); firstPersonFOV = get(.firstPersonFOV, firstPersonFOV); skipIntro = get(.skipIntro, skipIntro)
        prompts = get(.prompts, prompts); vibration = get(.vibration, vibration); autoBackup = get(.autoBackup, autoBackup)
        autoUpdateCheck = get(.autoUpdateCheck, autoUpdateCheck)
        memorySaver = get(.memorySaver, memorySaver)
        extra = get(.extra, extra); useExtra = get(.useExtra, useExtra); useMods = get(.useMods, useMods)
        icon = get(.icon, icon); game = get(.game, game); motionBlur = get(.motionBlur, motionBlur)
        // Revision 2: less ghosting, cleaner edges, and the game's own vibration.
        if get(.revision, 1) < 2 {
            let new = Options()
            sharpness = new.sharpness; frameGeneration = new.frameGeneration; vibration = new.vibration
        }
        revision = 2
    }

    /// What the game gets: the choice, or the best the console allows when that is out of reach.
    var picture: Resolution {
        let can = console.resolutions(fill: fillScreen), want = resolution ?? console.standard
        return can.contains(want) ? want : can.last!
    }
    /// About the size the game draws itself.
    var drawn: String {
        let full = picture.size(fill: fillScreen)
        return "\(Int(Double(full.width) * sharpness.share)) × \(Int(Double(full.height) * sharpness.share))"
    }

    var executable: URL { URL(fileURLWithPath: game).appendingPathComponent("game_scarlett_master.exe") }
    var artwork: URL { URL(fileURLWithPath: game).appendingPathComponent("xbs_splash.png") }

    /// The game's cover as a Mac icon, drawn from the player's own copy. Nil when the picture isn't there.
    var gameIcon: NSImage? {
        // A copy is kept, so the icon survives the game being moved or deleted.
        let kept = Paths.support.appendingPathComponent("VIceMacCover.png")
        if let data = try? Data(contentsOf: URL(fileURLWithPath: game).appendingPathComponent("xbs_logo_480.png")), data != (try? Data(contentsOf: kept)) {
            try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
            try? data.write(to: kept, options: .atomic)
        }
        guard let cover = NSImage(contentsOf: kept) else { return nil }
        // The same margin and corners as icon.swift.
        return NSImage(size: NSSize(width: 512, height: 512), flipped: false) { all in
            let box = all.insetBy(dx: 51.2, dy: 51.2)
            NSBezierPath(roundedRect: box, xRadius: box.width * 0.225, yRadius: box.width * 0.225).addClip()
            cover.draw(in: box)
            return true
        }
    }

    static let steadyRates = [0, 60, 80, 120]
    /// WinMac measured the steady rate on M5 only, and advises 60 there.
    static func hasSteadyRate(_ chip: String = Lighting.macChip) -> Bool { (Lighting.generation(chip) ?? 0) >= 5 }
    static func standardSteadyRate(chip: String = Lighting.macChip) -> Int { hasSteadyRate(chip) ? 60 : 0 }

    static let macMemoryGB = Int(ProcessInfo.processInfo.physicalMemory >> 30)
    /// WinMac's own app uses its 16 GB set up to here.
    static func smallMemory(_ gb: Int = macMemoryGB) -> Bool { gb <= 16 }

    /// Series S in 16:10 gets Series X's picture memory, about 1.3 GB more, even in 720p (WinMac #674).
    var wideCostsMemory: Bool {
        console == .seriesS && fillScreen && !(useExtra && ["WINMAC_OUTPUT", "WINMAC_CONSOLE", "WINMAC_SERIES_S_POOLS"].contains { extra[$0] != nil })
    }

    /// The switches WinMac's launch script understands.
    func switches(fsrInstalled: Bool, memoryGB: Int = macMemoryGB, chip: String = Lighting.macChip) -> [String: String] {
        var e = [
            "RAYS": lighting == .rays ? "1" : "0",
            "WINMAC_UPSCALER_MODE": sharpness.rawValue,
            "WINMAC_CONSOLE": (console == .ps5Pro ? Console.seriesX : console).rawValue,
            "WINMAC_OUTPUT": "\(picture.size(fill: fillScreen).width)x\(picture.size(fill: fillScreen).height)",
            "WINMAC_METALFX_FG": frameGeneration ? "1" : "0",
            "WINMAC_ANTI_LAG": antiLag ? "1" : "0",
            "WINMAC_HDR": hdr ? "1" : "0",
            "WINMAC_FSR4": fsr4 && fsrInstalled ? "1" : "0",
            "WINMAC_DRAW_SCALE": String(format: "%.2f", viewDistance),
            "WINMAC_DEPTH_OF_FIELD": depthOfField ? "1" : "0",
            "WINMAC_VIGNETTE": vignette ? "1" : "0",
            "WINMAC_MOTION_BLUR": motionBlur ? "1" : "0",
            "WINMAC_HEAT_HAZE": heatHaze ? "1" : "0",
            "WINMAC_METALFX_TEMPORAL_CLAMP": cleanEdges ? "1" : "0",
            "WINMAC_CONSERVATIVE_GRID": lampFix ? "1" : "0",
            "WINMAC_METAL_FPS_OVERLAY": counter ? "1" : "0",
            "WINMAC_DARK_EDGES": darkEdges ? "1" : "0",
            "WINMAC_AIM_VIGNETTE": aimVignette ? "1" : "0",
            "WINMAC_FIRST_PERSON": firstPerson ? "1" : "0",
            "WINMAC_PROMPTS": prompts.rawValue,
            "WINMAC_PAD_RUMBLE": vibration ? "1" : "0",
            "WINMAC_PREWARM_WINDOW": "0",
            // SDL reads a Nintendo controller by its letters, WinMac's Nintendo pictures go by place. With these on both go by place.
            "SDL_GAMECONTROLLER_USE_BUTTON_LABELS": prompts == .nintendo ? "0" : "1",
        ]
        if console == .ps5Pro { e["WINMAC_PRO_LOOK"] = "1" }
        // Also sent when it is off, so a rate saved in the game's own menu doesn't win.
        if Self.hasSteadyRate(chip) { e["WINMAC_METALFX_FG_TARGET"] = String(frameGeneration ? steadyRate : 0) }
        if frameGeneration, redstone { e["WINMAC_REDSTONE_FG"] = "1" }
        // The last two need the first two.
        if calmMotion, Self.hasSteadyRate(chip), !(fsr4 && fsrInstalled) {
            e.merge(["WINMAC_METALFX_CALM": "0.8", "WINMAC_METALFX_RIM": "1", "WINMAC_METALFX_UNDITHER": "1", "WINMAC_METALFX_FAST": "1"]) { $1 }
        }
        if hdr, let hdrWhite { e["WINMAC_HDR_SCENE_WHITE"] = String(hdrWhite) }
        if hdr, hdrShadows > 0 { e["WINMAC_HDR_SHADOWS"] = String(hdrShadows) }
        if let traffic { e["WINMAC_TRAFFIC_DENSITY"] = String(traffic) }
        if let crowds { e["WINMAC_CROWD_DENSITY"] = String(crowds) }
        if frameLimit != 30 { e["WINMAC_FRAME_RATE"] = String(frameLimit) }
        if let firstPersonFOV { e["WINMAC_FIRST_PERSON_FOV"] = String(firstPersonFOV) }
        if rainFix { e["WINMAC_RAIN_FIX"] = "1"; e["WINMAC_RAIN_LAYER"] = "1" }
        // SKIP_MOVIES only covers loose film files. SKIP_INTRO is for the films inside movies.rpf, from WinMac 0.1.22 on.
        if skipIntro { e["WINMAC_SKIP_MOVIES"] = "all"; e["WINMAC_SKIP_INTRO"] = "1" }
        if lighting == .rays { e["WINMAC_CONES_SMOOTH"] = "1" }
        if memorySaver, Self.smallMemory(memoryGB) { e["WINMAC_SET"] = "16gb" }
        if useMods { e["WINMAC_MODS_DIR"] = Mod.windowsFolder }
        if useExtra { e.merge(extra) { $1 } }
        return e
    }
}

/// What to prepare without starting the game.
enum Prepare: String {
    /// What earlier sessions used, or every pipeline of the game.
    case recent, all = "pipelines"
    /// All crashed Apple's converter before this WinMac.
    static let allSince = "0.1.22"
}

/// What the game is doing, read from the end of its log.
enum Activity: Equatable {
    case idle, starting, preparing(Int), playing(Double?)

    static func read(_ text: String) -> Activity {
        let plain = text.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
        for line in plain.split(separator: "\n").reversed() {
            if line.contains("metal frame summary"), let r = line.range(of: "fps=") {
                return .playing(Double(line[r.upperBound...].prefix { $0.isNumber || $0 == "." }))
            }
            if line.contains("frame presented") { return .playing(nil) }
            if let r = line.range(of: " containers (") ?? line.range(of: " pipelines to make (") {
                let percent = Int(line[r.upperBound...].prefix { $0.isNumber }) ?? 0
                return percent >= 100 ? .starting : .preparing(percent)
            }
        }
        return .starting
    }
}

/// How far WinMac's FSR 4 script is, read from what it prints.
struct FSRInstall: Equatable {
    static let log = Paths.home.appendingPathComponent("Library/Logs/VIceMac/fsr4.log")
    var text = "Step 1 of 4: checking this Mac"
    /// Nil while there is no way to tell.
    var part: Double?
    private(set) var tested = 0
    private(set) var failed: [String] = []

    mutating func read(_ line: String) {
        if line.contains("downloading the port") { text = "Step 1 of 4: downloading"; part = 0 }
        else if line.contains("compiling graphs") { text = "Step 2 of 4: preparing it for your Mac, about a minute"; part = nil }
        else if line.hasSuffix("runs on this GPU") || line.contains("failed its check") {
            tested += 1
            if line.contains("failed"), let mode = line.split(separator: " ").dropFirst().first { failed.append(String(mode)) }
            // The newest port has seven models. More than that only means the last step starts a little early.
            text = tested < 7 ? "Step 3 of 4: testing, \(tested) of 7" : "Step 4 of 4: finishing"
            part = tested < 7 ? Double(tested) / 7 : nil
        }
        // curl's own progress, and Apple's for the Metal toolchain.
        else if part != nil, tested == 0, let r = line.range(of: #"^ *\d{1,3} "#, options: .regularExpression), let n = Double(line[r].trimmingCharacters(in: .whitespaces)) { part = min(1, n / 100) }
        else if line.contains("Metal Toolchain"), let r = line.range(of: #"[\d.]+(?=%)"#, options: .regularExpression), let n = Double(line[r]) { text = "Step 1 of 4: getting Apple’s Metal toolchain"; part = min(1, n / 100) }
    }

    /// Lite is the model the game uses unless Advanced says otherwise.
    var done: String {
        failed.contains("lite") ? "FSR 4 is installed, but its normal model didn’t pass the test on this Mac. The game uses Apple’s MetalFX instead."
                                : "FSR 4 is installed and passed its test. The game uses it from the next start."
    }
}

struct Backup: Identifiable, Equatable {
    let url: URL
    let date: Date
    var id: URL { url }
}

@MainActor
final class Model: ObservableObject {
    @Published var options: Options { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(options), forKey: "options") } }
    /// Kept apart from the options, so a profile never changes the weather.
    @Published var world: World {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(world), forKey: "world")
            if WorldMod.ready() { do { try WorldMod.write(world) } catch { message = "The change couldn’t reach the game: \(error.localizedDescription)" } }
        }
    }
    @Published var gettingHook = false
    @Published var activity = Activity.idle
    @Published var message: String?
    @Published var backups: [Backup] = []
    @Published var lastSave: Date?
    /// The graphics parts with FSR 4 in them. Each Wine has its own.
    @Published private var fsrFolders: Set<String> = []
    var fsrInstalled: Bool { fsrFolders.contains(arm64 ? "metal-arm64-fsr4" : "metal-fsr4") }
    /// FSR 4 is there for one Wine at least, so the other gets it too.
    var fsrAnywhere: Bool { !fsrFolders.isEmpty }
    @Published var arm64Ready = false
    /// Whether the game runs without Rosetta.
    var arm64: Bool { arm64Ready && options.arm64 }
    @Published var redstoneReady = false
    /// What its setup is doing. Nil when it isn't running.
    @Published var redstoneStep: String?
    @Published var metalToolchain = false
    @Published var hasXcode = false
    @Published var fsr: FSRInstall?
    @Published var fsrFailure: String?
    var installingFSR: Bool { fsr != nil }
    @Published var profiles: [Profile] { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(profiles), forKey: "profiles") } }
    /// The settings before and after the last switch, for Undo.
    @Published private var switched: (before: Options, after: Options)?
    @Published var crash: CrashHelp?
    @Published var showCrash = false
    @Published var game = GameCheck.complete
    @Published var free: Int64?
    @Published var storage: Storage?
    @Published var clearing = false
    /// Nil unless a benchmark runs.
    @Published var bench: BenchProgress?
    @Published var benchRuns: [BenchRun] = []
    @Published var sessions: [Session] = []
    /// What the running game was started with, and how hot the Mac got since.
    private var played: (options: Options, summary: String)?
    private var heats: [Session.Heat] = []
    private var benchProcess: Process?
    private var quitting = false
    private var timer: Timer?
    private var startedAt = Date.distantPast
    private var sawGame = false
    private(set) var preparing: Prepare?
    private var preparation: Process?

    init() {
        options = UserDefaults.standard.data(forKey: "options").flatMap { try? JSONDecoder().decode(Options.self, from: $0) } ?? Options()
        world = UserDefaults.standard.data(forKey: "world").flatMap { try? JSONDecoder().decode(World.self, from: $0) } ?? World()
        profiles = UserDefaults.standard.data(forKey: "profiles").flatMap { try? JSONDecoder().decode([Profile].self, from: $0) } ?? []
        game = GameCheck.look(options.game)
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.poll() } }
        poll()
    }

    var running: Bool { activity != .idle || bench != nil }

    /// The first thing standing in the way of a start, in words the player can act on.
    var problem: String? {
        let fm = FileManager.default
        guard let version = Installed.winmacVersion() else { return "WinMac isn’t installed yet." }
        if !Installed.engineReady(for: version) { return Paths.added ? "The WinMac in \(AddedWinMac.short(Paths.winmac.path)) has no engine for its version." : "WinMac’s engine isn’t installed yet." }
        if !fm.fileExists(atPath: options.executable.path) { return "The game isn’t in its folder. Choose the folder again." }
        return nil
    }

    /// Something that doesn't stop a start, but will likely spoil it.
    var caution: String? {
        if let warning = game.warning { return warning }
        if let free, free < 5_000_000_000 { return "Only \(Storage.text(free)) free. The game writes graphics files as you play, so make room first." }
        return nil
    }

    func measure() async {
        let folder = options.game
        let found = await Task.detached { Storage.measure(game: folder) }.value
        if folder == options.game { storage = found }
    }

    /// Gets ViceHook if it isn't there, and puts VIceMac's mod beside it.
    func setUpWorld() {
        guard !gettingHook, !running else { return }
        gettingHook = true
        let world = world
        Task {
            defer { gettingHook = false }
            do {
                if !WorldMod.hooked() {
                    let zip = try await WorldMod.download()
                    defer { try? FileManager.default.removeItem(at: zip) }
                    try await Task.detached { try WorldMod.add(zip) }.value
                }
                try WorldMod.place(world)
                options.useMods = true
            } catch { message = error.localizedDescription }
        }
    }

    // MARK: Profiles

    var canUndoProfile: Bool { switched?.after == options }
    var profileName: String {
        profiles.first { options.same(as: $0.applied(to: options)) }?.name ?? Preset.allCases.first { options.same(as: $0.applied(to: options)) }?.rawValue ?? "Own settings"
    }
    func use(_ new: Options) {
        guard !new.same(as: options) else { return }
        switched = (options, new); options = new
    }
    func undoProfile() { if canUndoProfile, let switched { options = switched.before; self.switched = nil } }
    func saveProfile(_ name: String, options: Options? = nil) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { profiles.append(Profile(name: name, options: options ?? self.options)) }
    }
    func rename(_ p: Profile, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, let i = profiles.firstIndex(where: { $0.id == p.id }) { profiles[i].name = name }
    }
    func update(_ p: Profile) { if let i = profiles.firstIndex(where: { $0.id == p.id }) { profiles[i].options = options } }

    /// Saved in the game's own F10 menu.
    @Published var menu: [String: String] = [:]
    /// The part of it that wins over this app.
    var menuWins: [MenuChoice] { MenuChoice.wins(menu, over: options.switches(fsrInstalled: fsrInstalled)) }

    private var menuFile: URL? {
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        return ((try? FileManager.default.contentsOfDirectory(at: Paths.saves, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.range(of: "^[0-9A-Fa-f]{8}$", options: .regularExpression) != nil }
            .map { $0.appendingPathComponent("settings.ini") }.filter { FileManager.default.fileExists(atPath: $0.path) }.max { date($0) < date($1) }
    }

    /// Puts those back to default, so this app's settings count.
    func clearMenuWins() {
        guard !running, !Self.gameRunning() else { message = "Close the game first."; return }
        guard let file = menuFile else { return }
        do { try MenuChoice.clear(menuWins.map(\.id), in: String(contentsOf: file, encoding: .utf8)).write(to: file, atomically: true, encoding: .utf8) }
        catch { message = "The choices in the game’s menu couldn’t be changed: \(error.localizedDescription)" }
        refresh()
    }

    func refresh() {
        let fm = FileManager.default
        menu = menuFile.flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map(MenuChoice.read) ?? [:]
        let found = (try? fm.contentsOfDirectory(at: Paths.backups, includingPropertiesForKeys: [.creationDateKey])) ?? []
        backups = found.compactMap { url in Self.stamp.date(from: String(url.lastPathComponent.prefix(15))).map { Backup(url: url, date: $0) } }
            .sorted { $0.date > $1.date }
        var newest: Date?
        if let titles = try? fm.contentsOfDirectory(at: Paths.saves, includingPropertiesForKeys: nil) {
            for title in titles where title.lastPathComponent != "Backups" {
                let walk = fm.enumerator(at: title.appendingPathComponent("saves"), includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
                while let f = walk?.nextObject() as? URL {
                    guard let v = try? f.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]), v.isRegularFile == true, let d = v.contentModificationDate else { continue }
                    newest = max(newest ?? d, d)
                }
            }
        }
        lastSave = newest
        fsrFolders = Set([("metal-fsr4", "x86_64-unix"), ("metal-arm64-fsr4", "aarch64-unix")].filter { fm.fileExists(atPath: Paths.winmac.appendingPathComponent("target/\($0.0)/\($0.1)/winmac_metal.so").path) }.map(\.0))
        arm64Ready = ARM64.supported && ARM64.ready()
        redstoneReady = Redstone.ready()
        Task.detached {
            let ok = Self.shell("/usr/bin/xcrun", ["metal", "--version"], env: Paths.xcode).status == 0
            let xcode = Self.shell("/usr/bin/xcrun", ["-f", "xcodebuild"], env: Paths.xcode).status == 0
            await MainActor.run { self.metalToolchain = ok; self.hasXcode = xcode }
        }
    }

    // MARK: Playing

    func clearGraphics(everything: Bool) {
        guard !clearing else { return }
        guard !running, !Self.gameRunning() else { message = "Close the game first."; return }
        clearing = true
        Task {
            let failed = await Task.detached { () -> String? in do { for cache in Storage.caches { try Storage.clear(everything: everything, in: cache) }; return nil } catch { return error.localizedDescription } }.value
            clearing = false
            if let failed { message = "Some prepared graphics couldn’t be removed: \(failed)" }
            await measure()
        }
    }

    /// Whether the game may start now. Says why when it can't.
    private func canStart() -> Bool {
        guard !running else { return false }
        if redstoneStep != nil { message = "AMD Redstone is being set up. Try again in a moment."; return false }
        if clearing { message = "The prepared graphics are being removed. Try again in a moment."; return false }
        if let problem { message = problem; return false }
        if Self.gameRunning() { message = "The game is already open."; poll(); return false }
        if Florida.running() { message = "Close Florida Driving Sim first. Two copies of the game don’t fit on one Mac."; return false }
        return true
    }

    /// The surroundings of WinMac's scripts, with the player's settings in them.
    private func environment() -> [String: String] {
        var env = Paths.env.filter { !$0.key.hasPrefix("WINMAC_") && !$0.key.hasPrefix("RAYS") && !$0.key.hasPrefix("VICEMAC_") }
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["WINMAC_METAL_HITCH_MS"] = "100"
        env.merge(options.switches(fsrInstalled: fsrInstalled)) { $1 }
        if arm64 { env["WINMAC_WINE_ARM64"] = "1" }
        if redstoneReady { env["WINMAC_REDSTONE_ROOT"] = Redstone.folder.path } else { env["WINMAC_REDSTONE_FG"] = nil }
        return Paths.added ? AddedWinMac.switches(for: Paths.winmac, env) : env
    }

    /// Starts the game. With `prepare` WinMac only makes the graphics and stops there.
    func play(prepare: Prepare? = nil) {
        guard canStart() else { return }
        guard keepSaves() else { return }
        if prepare == nil, options.autoBackup, lastSave != nil, !backUp(automatic: true) { return }
        if options.useMods, WorldMod.ready() { try? WorldMod.place(world) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [Paths.winmac.appendingPathComponent("tools/macos/repro-native.sh").path, options.executable.path]
        p.currentDirectoryURL = Paths.winmac
        var env = environment()
        if let prepare { env["WINMAC_PREWARM"] = prepare.rawValue }
        p.environment = env
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: Paths.log.deletingLastPathComponent(), withIntermediateDirectories: true)
            let previous = Paths.log.deletingPathExtension().appendingPathExtension("previous.log")
            if fm.fileExists(atPath: Paths.log.path) {
                try? fm.removeItem(at: previous)
                try? fm.moveItem(at: Paths.log, to: previous)
            }
            try Data().write(to: Paths.log)
            let out = try FileHandle(forWritingTo: Paths.log)
            p.standardOutput = out; p.standardError = out; p.standardInput = FileHandle.nullDevice
            p.terminationHandler = { [weak self] proc in
                let status = proc.terminationStatus
                Task { @MainActor in self?.ended(status) }
            }
            try p.run()
            try? out.close()
            heats = []; played = prepare == nil ? (options, options.summary(fsrInstalled: fsrInstalled) + (arm64 ? ", ARM64 Wine" : "")) : nil
            startedAt = Date(); sawGame = false; preparing = prepare; preparation = prepare == nil ? nil : p; quitting = false; crash = nil
            activity = .starting
        } catch { message = "The game couldn’t start: \(error.localizedDescription)" }
    }

    private func ended(_ status: Int32) {
        activity = .idle
        refresh()
        keepSession()
        if status == 0, preparing != nil { message = "The graphics are ready." }
        guard status != 0, status != 143, status != 137, !quitting else { return }
        var run = CrashHelp.Run()
        run.options = options; run.opened = sawGame; run.preparing = preparing != nil; run.fsr = fsrInstalled; run.arm64 = arm64
        run.mods = Mod.list().filter(\.on).map(\.name)
        let since = startedAt
        Task {
            let help = await Task.detached { [run] in
                var run = run
                run.log = (try? String(decoding: Data(contentsOf: Paths.log), as: UTF8.self)) ?? ""
                let titles = (try? FileManager.default.contentsOfDirectory(at: Paths.saves, includingPropertiesForKeys: nil)) ?? []
                run.record = titles.compactMap { try? Data(contentsOf: $0.appendingPathComponent("crashes.log")) }
                    .map { CrashHelp.records(String(decoding: $0, as: UTF8.self), since: since) }.joined(separator: "\n")
                run.game = GameCheck.look(run.options.game); run.free = Storage.free()
                return CrashHelp.read(run)
            }.value
            // A new start means the player has moved on.
            if !running { crash = help; showCrash = true }
        }
    }

    /// Reads only the lines about speed, since the log of a long evening is big.
    private func keepSession() {
        guard sawGame, let played, UserDefaults.standard.object(forKey: "recordSessions") as? Bool ?? true else { return }
        self.played = nil
        let start = startedAt, heats = heats
        Task {
            let kept = await Task.detached { () -> [Session]? in
                let lines = Self.shell("/usr/bin/grep", ["-aE", "metal frame (summary|times)", Paths.log.path]).output
                guard let new = Session.read(lines, start: start, heats: heats, options: played.options, summary: played.summary, winmac: Installed.winmacVersion()) else { return nil }
                do { try new.save() } catch { return nil }
                return Session.all()
            }.value
            if let kept { sessions = kept }
        }
    }

    func remove(_ session: Session) {
        do { try FileManager.default.trashItem(at: session.url, resultingItemURL: nil) } catch { message = "The session couldn’t be moved to the Trash: \(error.localizedDescription)" }
        sessions = Session.all()
    }

    /// Every 10 seconds while playing. One look at the sensors takes about 30 ms, mostly waiting.
    private func feelHeat() {
        let at = Date().timeIntervalSince(startedAt)
        guard played != nil, at - (heats.last?.at ?? -10) >= 9 else { return }
        let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        heats.append(.init(at: at, celsius: nil, hot: hot))
        let n = heats.count - 1, start = startedAt
        Task {
            let celsius = await Task.detached(priority: .utility) { Sensors.hottest() }.value
            if start == startedAt, heats.indices.contains(n) { heats[n] = .init(at: at, celsius: celsius, hot: hot) }
        }
    }

    /// Ends a preparation. It runs in a chain of scripts, so everything below them goes too. What is finished stays.
    func stopPreparing() {
        guard let top = preparation, top.isRunning else { return }
        quitting = true
        let all = Self.shell("/bin/ps", ["-axo", "pid=,ppid="]).output.split(separator: "\n").map { $0.split(separator: " ").compactMap { pid_t($0) } }
        for pid in Self.below(top.processIdentifier, all) { kill(pid, SIGTERM) }
    }
    /// The process and all its descendants, from pairs of process and parent.
    nonisolated static func below(_ top: pid_t, _ all: [[pid_t]]) -> [pid_t] {
        [top] + all.filter { $0.count == 2 && $0[1] == top && $0[0] != top }.flatMap { below($0[0], all) }
    }

    func forceQuit() {
        quitting = true
        let target = Paths.winmac.appendingPathComponent("target")
        Task.detached {
            for (wine, prefix) in ARM64.wines where FileManager.default.fileExists(atPath: target.appendingPathComponent(prefix).path) {
                _ = Self.shell(target.appendingPathComponent("\(wine)/bin/wineserver").path, ["-k"], env: ["WINEPREFIX": target.appendingPathComponent(prefix).path])
            }
        }
    }

    // MARK: Benchmark

    /// Has WinMac's own script play a route with the current settings and score it.
    func benchmark(_ scene: BenchScene) {
        guard canStart() else { return }
        guard lastSave != nil else { message = "The benchmark needs a save. Play until you can move around freely, save, then try again."; return }
        let script = Paths.winmac.appendingPathComponent("tools/macos/benchmark.py")
        guard (try? String(contentsOf: script, encoding: .utf8))?.contains("winmac-scene") == true else { message = "This WinMac can’t run benchmarks yet. Update it on the Setup page."; return }
        guard keepSaves() else { return }
        bench = BenchProgress()
        let used = options
        let name = profileName.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(80)
        let about = (Paths.added ? "from \(AddedWinMac.short(Paths.winmac.path)), " : "") + options.summary(fsrInstalled: fsrInstalled)
        var env = options.benchmark(environment()); env["PYTHONDONTWRITEBYTECODE"] = "1"
        let game = options.executable.path
        Task {
            let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Benchmark")
            defer { ProcessInfo.processInfo.endActivity(awake); benchProcess = nil; bench = nil; benchRuns = BenchRun.all() }
            do {
                // Python comes with Apple's command line tools. Without them macOS would offer to install them mid-run.
                guard await Task.detached(operation: { Self.shell("/usr/bin/xcode-select", ["-p"]).status == 0 }).value else {
                    message = "The benchmark needs Apple’s command line tools. Run xcode-select --install in Terminal, then try again."; return
                }
                let file = try await scene.fetch()
                guard bench?.stopping == false else { return }
                // Into a file, not a pipe: if VIceMac quits, the script carries on and still cleans up after itself.
                let log = Paths.log.deletingLastPathComponent().appendingPathComponent("vicemac-benchmark.log")
                try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data().write(to: log)
                let out = try FileHandle(forWritingTo: log), p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                p.arguments = [script.path, "scene", file.path, "--exe", game, "--from-env", "--timeout", "3600", "--name=\(name)", "--comment=\(about)"]
                p.currentDirectoryURL = Paths.winmac; p.environment = env
                p.standardOutput = out; p.standardError = out; p.standardInput = FileHandle.nullDevice
                try p.run()
                try? out.close()
                benchProcess = p
                func said() -> String { (try? String(contentsOf: log, encoding: .utf8)) ?? "" }
                while p.isRunning {
                    var now = bench; now?.read(said())
                    if now != bench { bench = now }
                    try? await Task.sleep(for: .milliseconds(500))
                }
                BenchRun.keep(used, output: said())
                guard p.terminationStatus != 0, bench?.stopping == false else { return }
                let why = said().split(separator: "\n").last.map { $0.replacingOccurrences(of: "Unscored benchmark: ", with: "") } ?? "It stopped without a reason."
                message = "The benchmark has no score.\n\n\(why)"
            } catch { message = "The benchmark couldn’t start: \(error.localizedDescription)" }
        }
    }

    /// The script closes the game and removes the unfinished run.
    func stopBenchmark() {
        bench?.stopping = true; bench?.text = "Stopping"; bench?.part = nil
        benchProcess?.terminate()
    }

    func remove(_ run: BenchRun) {
        do { try FileManager.default.trashItem(at: run.url, resultingItemURL: nil) } catch { message = "The run couldn’t be moved to the Trash: \(error.localizedDescription)" }
        benchRuns = BenchRun.all()
    }

    private func poll() {
        Task.detached { [weak self] in
            let open = Self.gameRunning(), free = Storage.free()
            if let folder = await self?.options.game {
                let game = GameCheck.look(folder)
                await self?.note(game, for: folder, free: free)
            }
            await self?.update(open: open)
        }
    }

    /// A copy in progress changes from one look to the next. Only news is published.
    private func note(_ found: GameCheck, for folder: String, free: Int64?) {
        if folder == options.game, found != game { game = found }
        if free.map({ $0 / 100_000_000 }) != self.free.map({ $0 / 100_000_000 }) { self.free = free }
    }

    private func update(open: Bool) {
        // A benchmark has its own log.
        guard bench == nil else { return }
        guard open else {
            // Give the script time to reach the game before calling it closed.
            if running, Date().timeIntervalSince(startedAt) > 20 { activity = .idle; refresh() }
            return
        }
        guard let file = try? FileHandle(forReadingFrom: Paths.log), let end = try? file.seekToEnd() else { activity = .playing(nil); return }
        defer { try? file.close() }
        try? file.seek(toOffset: end > 120_000 ? end - 120_000 : 0)
        activity = Activity.read(String(decoding: (try? file.readToEnd()) ?? Data(), as: UTF8.self))
        if case .playing = activity { sawGame = true; feelHeat() }
    }

    nonisolated static func gameRunning() -> Bool {
        let folders = Paths.env["VICEMAC_WINMAC"] != nil ? [Paths.winmac.path] : [Paths.official.path] + AddedWinMac.all.map(\.path)
        return shell("/usr/bin/pgrep", ["-f", AddedWinMac.pattern(folders)]).status == 0
    }

    // MARK: Saves

    static let stamp: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"; return f
    }()

    /// Before an added WinMac runs for the first time. This copy isn't thinned out, and doesn't depend on the backup setting.
    private func keepSaves() -> Bool {
        guard Paths.added, lastSave != nil, let n = AddedWinMac.all.firstIndex(where: { $0.path == Paths.winmac.path && !$0.savesKept }) else { return true }
        guard backUp() else { return false }
        AddedWinMac.all[n].savesKept = true
        return true
    }

    /// Takes effect when VIceMac opens again. Nil for the official WinMac.
    func useWinMac(_ path: String?) {
        guard !running, !Self.gameRunning() else { message = "Close the game first."; return }
        guard !installingFSR, redstoneStep == nil, !clearing, !gettingHook else { message = "Wait until VIceMac has finished what it’s doing."; return }
        if let path {
            do { _ = try AddedWinMac.check(URL(fileURLWithPath: path)) } catch { message = error.localizedDescription; return }
        }
        AddedWinMac.chosen = path
        AddedWinMac.restart()
    }

    @discardableResult
    func backUp(automatic: Bool = false) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: Paths.backups, withIntermediateDirectories: true)
            let name = Self.stamp.string(from: Date()) + (automatic ? "-auto" : "")
            let target = Paths.backups.appendingPathComponent(name)
            guard !fm.fileExists(atPath: target.path) else { return true }
            try fm.copyItem(at: Paths.saves, to: target)
            // Only the automatic copies are thinned out; the ones made by hand stay until the player deletes them.
            let old = try fm.contentsOfDirectory(at: Paths.backups, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasSuffix("-auto") }.sorted { $0.lastPathComponent > $1.lastPathComponent }.dropFirst(10)
            for url in old { try? fm.removeItem(at: url) }
            refresh()
            return true
        } catch { message = "Your saves couldn’t be backed up: \(error.localizedDescription)"; return false }
    }

    func importSave(from source: URL) {
        guard !running, !Self.gameRunning() else { message = "Close the game before importing a save."; return }
        guard let title = SaveImport.titleID(game: options.game) else { message = "Choose your game folder on the Setup page first."; return }
        Task {
            do {
                let found = try await Task.detached { try SaveImport.find(in: source, title: title) }.value
                defer { found.cleanUp() }
                let when = found.date.formatted(date: .abbreviated, time: .shortened)
                refresh()
                if let lastSave {
                    let ask = NSAlert()
                    ask.messageText = "Replace your saves with this one?"
                    ask.informativeText = "The one you chose was last saved \(when). Yours was last saved \(lastSave.formatted(date: .abbreviated, time: .shortened)), and is backed up first."
                    ask.addButton(withTitle: "Replace"); ask.addButton(withTitle: "Cancel")
                    guard ask.runModal() == .alertFirstButtonReturn else { return }
                    guard !Self.gameRunning() else { message = "Close the game before importing a save."; return }
                    guard backUp() else { return }
                }
                try found.install(title: title, saves: Paths.saves)
                refresh()
                message = "Save imported. It was last saved \(when)."
            } catch { message = error.localizedDescription }
        }
    }

    func restore(_ backup: Backup) {
        guard !running, !Self.gameRunning() else { message = "Close the game before restoring a backup."; return }
        guard backUp() else { return }
        let fm = FileManager.default
        let fresh = Paths.saves.deletingLastPathComponent().appendingPathComponent(".restoring-\(UUID().uuidString)")
        do {
            // Copy first, then swap, so a failed copy leaves the current saves in place.
            try fm.copyItem(at: backup.url, to: fresh)
            _ = try fm.replaceItemAt(Paths.saves, withItemAt: fresh)
            message = "Backup restored. The saves you had before were backed up too."
        } catch {
            try? fm.removeItem(at: fresh)
            message = "The backup couldn’t be restored: \(error.localizedDescription)"
        }
        refresh()
    }

    // MARK: App icon

    /// Changes the Dock at once, and the app's file so the icon stays after quitting.
    func useIcon(_ icon: AppIcon) {
        let image = icon == .game ? options.gameIcon : nil
        if icon == .game, image == nil { message = "The game’s picture isn’t in its folder. Choose the folder again on this page."; return }
        options.icon = icon
        NSApp.applicationIconImage = image
        if NSWorkspace.shared.setIcon(image, forFile: Bundle.main.bundlePath) { NSWorkspace.shared.noteFileSystemChanged(Bundle.main.bundlePath) } else {
            message = "The icon changes only while VIceMac is open, because macOS didn’t allow changing the app itself."
        }
    }

    /// At opening: a new build of the app comes with its own icon again.
    func restoreIcon() {
        guard options.icon == .game, let image = options.gameIcon else { return }
        NSApp.applicationIconImage = image
        if !FileManager.default.fileExists(atPath: Bundle.main.bundlePath + "/Icon\r"), NSWorkspace.shared.setIcon(image, forFile: Bundle.main.bundlePath) { NSWorkspace.shared.noteFileSystemChanged(Bundle.main.bundlePath) }
    }

    // MARK: Setup

    func installFSR() {
        guard !installingFSR, !running else { return }
        fsr = FSRInstall(); fsrFailure = nil
        let script = Paths.winmac.appendingPathComponent("tools/macos/fsr4/install.sh").path
        Task {
            let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Installing FSR 4")
            defer { ProcessInfo.processInfo.endActivity(awake) }
            let env = Paths.xcode.merging(["PATH": "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"]) { $1 }
            try? FileManager.default.createDirectory(at: FSRInstall.log.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data().write(to: FSRInstall.log)
            // Apple ships the Metal toolchain apart from Xcode since Xcode 26.
            let hasMetal = await Task.detached { Self.shell("/usr/bin/xcrun", ["metal", "--version"], env: env).status == 0 }.value
            if !hasMetal {
                fsr?.text = "Step 1 of 4: getting Apple’s Metal toolchain"
                _ = await follow("/usr/bin/xcodebuild", ["-downloadComponent", "MetalToolchain"], env)
            }
            let r = await follow("/bin/sh", [script], env)
            if r.status == 0 { message = fsr?.done } else {
                let said = r.output.split(separator: "\n").last { $0.hasPrefix("fsr4: ") }.map { String($0.dropFirst(6)) } ?? String(r.output.suffix(300))
                fsrFailure = said
                message = "FSR 4 couldn’t be installed. The game uses Apple’s MetalFX instead.\n\n\(said)"
            }
            fsr = nil
            refresh()
            NSApplication.shared.requestUserAttention(.informationalRequest)
        }
    }

    /// Gets Redstone ready, and with ARM64 Wine its Neural Engine part for the picture size in use. Nothing is loaded twice.
    func setUpRedstone() {
        guard redstoneStep == nil, !running else { return }
        let size = options.switches(fsrInstalled: fsrInstalled)["WINMAC_OUTPUT"] ?? ""
        let neural = redstoneNeedsNeural
        let first = !redstoneReady
        redstoneStep = first ? "Loading it from AMD and converting it for your Mac" : "Checking it"
        let script = Paths.winmac.appendingPathComponent(Redstone.script).path
        let env = Paths.xcode.merging(["PATH": "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin", "WINMAC_REDSTONE_ROOT": Redstone.folder.path]) { $1 }
        Task {
            let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Setting up AMD Redstone")
            defer { ProcessInfo.processInfo.endActivity(awake); redstoneStep = nil; refresh() }
            let made = await Task.detached { Self.shell("/bin/sh", [script, "--yes"], env: env) }.value
            guard made.status == 0 else { message = "AMD Redstone couldn’t be set up. The game uses Apple’s MetalFX instead.\n\n\(Redstone.reason(made.output))"; return }
            if first { options.redstone = true }
            guard neural else { return }
            redstoneStep = "Preparing the Neural Engine for \(size.replacingOccurrences(of: "x", with: " × "))"
            let tried = await Task.detached { Self.shell("/bin/sh", [script, "--neural", size], env: env) }.value
            if tried.status != 0 { message = "The Neural Engine can’t be used for AMD Redstone at this size, so the graphics chip does all of the work.\n\n\(Redstone.reason(tried.output))" }
        }
    }

    /// macOS gives the Neural Engine to no program under Rosetta, and WinMac uses it from M3 on.
    var redstoneNeedsNeural: Bool {
        let size = options.switches(fsrInstalled: fsrInstalled)["WINMAC_OUTPUT"] ?? ""
        return arm64 && (Lighting.generation() ?? 0) >= 3 && Redstone.sizes.contains(size) && Redstone.neural(size) == nil
    }

    /// Runs a part of the FSR 4 install, keeping its output in a log and its progress on the page.
    private func follow(_ path: String, _ args: [String], _ env: [String: String]) async -> (status: Int32, output: String) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.environment = Paths.env.merging(env) { $1 }
        p.standardOutput = pipe; p.standardError = pipe; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let log = try? FileHandle(forWritingTo: FSRInstall.log)
        _ = try? log?.seekToEnd()
        defer { try? log?.close() }
        var output = ""
        do {
            for try await line in pipe.fileHandleForReading.bytes.lines {
                output += line + "\n"
                try? log?.write(contentsOf: Data((line + "\n").utf8))
                var now = fsr; now?.read(line)
                if now != fsr { fsr = now }
            }
        } catch { output += error.localizedDescription }
        await Task.detached { p.waitUntilExit() }.value
        return (p.terminationStatus, output)
    }

    func chooseGame() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.message = "Choose your Grand Theft Auto VI folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        useGame(at: url)
    }

    @discardableResult
    func useGame(at url: URL) -> Bool {
        guard let folder = Self.findGame(in: url) else {
            message = "The game isn’t in that folder. Choose the one that holds your copy, with game_scarlett_master.exe and shaders.rpf in it."
            return false
        }
        options.game = folder.path
        return true
    }

    /// The folder with the game's program: the chosen one, or one up to two levels below it.
    nonisolated static func findGame(in url: URL, depth: Int = 2) -> URL? {
        let fm = FileManager.default
        if ["game_scarlett_master.exe", "shaders.rpf"].allSatisfy({ fm.fileExists(atPath: url.appendingPathComponent($0).path) }) { return url }
        guard depth > 0 else { return nil }
        let inside = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])) ?? []
        for folder in inside where (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            if let found = findGame(in: folder, depth: depth - 1) { return found }
        }
        return nil
    }

    /// Everything a bug report needs, without the player's name in the paths.
    func report() -> String {
        func sysctl(_ k: String) -> String { Self.shell("/usr/sbin/sysctl", ["-n", k]).output.trimmingCharacters(in: .whitespacesAndNewlines) }
        let log = (try? String(contentsOf: Paths.log, encoding: .utf8)) ?? "No log yet."
        let switches = options.switches(fsrInstalled: fsrInstalled).sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        return """
        \(sysctl("machdep.cpu.brand_string")), \((Int(sysctl("hw.memsize")) ?? 0) >> 30) GB, macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        WinMac \(Installed.winmacVersion() ?? "not installed"), engine \(Installed.readyBuiltVersion() ?? "built from source or missing"), \(arm64 ? "ARM64 Wine" : "Rosetta 2")\(Paths.added ? ", not the official copy: \(Paths.winmac.path)" : "")
        \(switches)
        \(crash.map { "\n\($0.title)\n\($0.details)\n" } ?? "")

        \(log.split(separator: "\n", omittingEmptySubsequences: false).suffix(120).joined(separator: "\n"))
        """.replacingOccurrences(of: Paths.home.path, with: "~").replacingOccurrences(of: NSUserName(), with: "user")
    }

    nonisolated static func shell(_ path: String, _ args: [String], env: [String: String] = [:]) -> (status: Int32, output: String) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
        p.standardOutput = pipe; p.standardError = pipe; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
