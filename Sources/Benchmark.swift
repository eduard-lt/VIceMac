import Foundation

/// A route the game drives by itself. WinMac's server lists them, and WinMac's own script plays and scores them.
struct BenchScene: Decodable, Identifiable, Hashable {
    let id: String
    let version: Int
    let name: String
    let detail: String?
    let seconds: Int

    static let server = URL(string: "https://winmac.sahib.win/v1/scenes")!
    static var folder: URL { Paths.support.appendingPathComponent("Scenes") }

    /// The name becomes a file name, so odd ones are left out.
    var usable: Bool { id.range(of: #"\A[a-z0-9][a-z0-9-]{0,39}\z"#, options: .regularExpression) != nil && version > 0 }
    var file: URL { Self.folder.appendingPathComponent("\(id)-v\(version).json") }

    private struct List: Decodable { let scenes: [BenchScene] }
    private struct Download: Decodable { let id: String, version: Int, scene: String, signature: String }

    static func read(_ data: Data) throws -> [BenchScene] { try JSONDecoder().decode(List.self, from: data).scenes.filter(\.usable) }
    static func list() async throws -> [BenchScene] { try read(await get(server)) }

    /// Downloads the route unless it is here. WinMac's script checks the signature before every run.
    func fetch() async throws -> URL {
        let fm = FileManager.default, signature = file.appendingPathExtension("sig")
        if fm.fileExists(atPath: file.path), fm.fileExists(atPath: signature.path) { return file }
        let got = try JSONDecoder().decode(Download.self, from: await Self.get(Self.server.appendingPathComponent(id)))
        guard got.id == id, got.version == version else { throw Problem("This route was just updated. Open the page again.") }
        try fm.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try Data(got.signature.utf8).write(to: signature, options: .atomic)
        try Data(got.scene.utf8).write(to: file, options: .atomic)
        return file
    }

    private static func get(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("WinMac’s server didn’t answer. Try again later.") }
        return data
    }

    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }
}

/// What WinMac's script wrote about one run. Runs made in WinMac's own app are in the same folder and count too.
struct BenchRun: Identifiable, Equatable {
    struct Result: Decodable, Equatable {
        struct Scene: Decodable, Equatable { let id: String; let version: Int?; let name: String? }
        struct Windows: Decodable, Equatable { let p99_ms_median: Double?; let hitches: Int?; let fps_min: Double?; let gpu_ms_mean: Double? }
        let name: String?, comment: String?, utc: String?, app_version: String?
        let valid: Bool?, comparable: Bool?
        let reasons: [String]?
        let fps: Double?
        /// From WinMac 0.1.23 on: the slowest hundredth of all real frames.
        let low1_fps: Double?
        let scene: Scene?
        let windows: Windows?
        let series: [[Double]]?
        /// What WinMac started the game with.
        let switches: [String: String]?
    }
    let url: URL
    let result: Result
    /// The settings it ran with. Runs made in WinMac's own app, or before VIceMac kept them, have none.
    var options: Options?
    var id: String { url.path }

    static var folder: URL { Paths.support.appendingPathComponent("Benchmarks") }
    static let settings = "vicemac.json"

    /// Keeps the settings beside the result. `said` is the script's output, which names the run's folder.
    static func keep(_ options: Options, output said: String) {
        guard let line = said.split(separator: "\n").last(where: { $0.hasPrefix("Result saved: ") }) else { return }
        let run = URL(fileURLWithPath: String(line.dropFirst(14))).deletingLastPathComponent()
        try? JSONEncoder().encode(options).write(to: run.appendingPathComponent(settings), options: .atomic)
    }

    var title: String { result.name ?? "Run" }
    var date: Date? { result.utc.flatMap { ISO8601DateFormatter().date(from: $0) } }
    /// Nil when the run was disturbed or stopped early.
    var fps: Double? { result.valid == true ? result.fps.flatMap { $0 > 0 ? $0 : nil } : nil }
    /// 99 of 100 frames come at least this fast. Older runs only have the middle one of the five-second stretches.
    var low: Double? { result.low1_fps.flatMap { $0 > 0 ? $0 : nil } ?? result.windows?.p99_ms_median.flatMap { $0 > 0 ? 1000 / $0 : nil } }
    /// Seconds into the route, and the speed over the five seconds before.
    var points: [(time: Double, fps: Double)] { (result.series ?? []).compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil } }

    /// Newest first.
    static func all(in folder: URL = folder) -> [BenchRun] {
        func inside(_ url: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] }
        return inside(folder).flatMap { inside($0.appendingPathComponent("runs")) }.compactMap { run in
            (try? Data(contentsOf: run.appendingPathComponent("result.json"))).flatMap { try? JSONDecoder().decode(Result.self, from: $0) }.map { result in
                BenchRun(url: run, result: result, options: (try? Data(contentsOf: run.appendingPathComponent(settings))).flatMap { try? JSONDecoder().decode(Options.self, from: $0) })
            }
        }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// WinMac measured that two equal runs differ by about this much.
    static let noise = 1.5
    static func compare(_ a: BenchRun, _ b: BenchRun) -> String {
        guard let x = a.fps, let y = b.fps, a.result.comparable == true, b.result.comparable == true else { return "One of these runs was disturbed, so they can’t be compared." }
        guard a.result.scene?.id == b.result.scene?.id, a.result.scene?.version == b.result.scene?.version else { return "These runs took different routes, so they can’t be compared." }
        let gap = abs(x - y)
        if gap < noise { return String(format: "Too close to call. The gap is %.1f fps, and two equal runs can differ by %.1f.", gap, noise) }
        let (fast, slow) = x > y ? (a, b) : (b, a)
        let percent = Int((gap / min(x, y) * 100).rounded())
        let names = fast.title == slow.title ? "The \(x > y ? "first" : "second") run" : "“\(fast.title)”"
        return names + String(format: " is %.1f fps faster, about ", gap) + "\(percent)%."
    }
}

/// A setting two runs don't share.
struct BenchChange: Identifiable, Equatable {
    let id: String, name: String, a: String, b: String

    /// These don't touch the picture or the speed.
    private static let silent: Set = ["WINMAC_PREWARM_WINDOW", "WINMAC_PROMPTS", "WINMAC_PAD_RUMBLE", "WINMAC_SKIP_MOVIES", "WINMAC_SKIP_INTRO"]
    /// Our own names, where the Picture page has one. The others come from WinMac's list.
    private static let names = ["RAYS": "Ray tracing", "WINMAC_UPSCALER_MODE": "Sharpness", "WINMAC_OUTPUT": "Resolution", "WINMAC_CONSOLE": "Console version",
                                "WINMAC_MOTION_BLUR": "Motion blur", "WINMAC_FIRST_PERSON": "First person", "WINMAC_DRAW_SCALE": "Object detail distance", "WINMAC_FRAME_RATE": "Frame rate limit"]

    /// Nil when one of the runs didn't keep its settings.
    static func between(_ a: BenchRun, _ b: BenchRun, knobs: [Knob]) -> [BenchChange]? {
        guard let x = a.result.switches, let y = b.result.switches else { return nil }
        let known = Dictionary(knobs.map { ($0.key, $0) }) { first, _ in first }
        func word(_ key: String, _ value: String?) -> String {
            guard let value else { return "Not set" }
            switch key {
            case "WINMAC_UPSCALER_MODE": return Sharpness(rawValue: value)?.title ?? value
            case "WINMAC_CONSOLE": return Console(rawValue: value)?.title ?? value
            case "WINMAC_OUTPUT": return value.replacingOccurrences(of: "x", with: " × ")
            case "RAYS", "WINMAC_MOTION_BLUR", "WINMAC_FIRST_PERSON": return ["0": "Off", "1": "On"][value] ?? value
            default: return known[key]?.label(value) ?? value
            }
        }
        var all = Set(x.keys).union(y.keys).subtracting(silent).filter { x[$0] != y[$0] }.map {
            BenchChange(id: $0, name: names[$0] ?? known[$0]?.name ?? $0, a: word($0, x[$0]), b: word($0, y[$0]))
        }.sorted { $0.name < $1.name }
        if let v = a.result.app_version, let w = b.result.app_version, v != w { all.insert(BenchChange(id: "version", name: "WinMac", a: v, b: w), at: 0) }
        return all
    }
}

/// How far a run is, read from what WinMac's script prints.
struct BenchProgress: Equatable {
    var text = "Copying your saves. The originals aren’t touched"
    var part: Double?
    var stopping = false

    mutating func read(_ output: String) {
        guard !stopping else { return }
        for line in output.split(separator: "\n") {
            let words = line.split(separator: " ")
            if line == "PHASE preparing" { text = "Getting ready. Preparing graphics can take several minutes" }
            else if line == "PHASE loading" { text = "Loading your save. Leave the keyboard and mouse alone" }
            else if line == "PHASE measuring" { text = "Measuring" }
            else if words.count == 3, words[0] == "PROGRESS", let now = Double(words[1]), let all = Double(words[2]), all > 0 {
                text = "Measuring, \(Int(now)) of \(Int(all)) seconds"; part = min(1, now / all)
            }
        }
    }
}

extension Options {
    /// The settings that matter most for speed, kept with a run.
    func summary(fsrInstalled: Bool) -> String {
        [console.title, picture.title, "\(Int((sharpness.share * 100).rounded()))% sharpness", lighting == .rays ? "ray tracing" : "simple lighting",
         fsr4 && fsrInstalled ? "FSR 4" : "MetalFX", frameGeneration ? "frame generation" + (steadyRate > 0 && Self.hasSteadyRate() ? " at \(steadyRate)" : "") : nil,
         useExtra && !extra.isEmpty ? "\(extra.count) advanced" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    /// What a run gets on top of the usual switches. Mods stay out: they can hold the weather and the clock, which the route sets itself.
    func benchmark(_ env: [String: String]) -> [String: String] {
        var e = env
        e["WINMAC_MODS_DIR"] = nil
        e["WINMAC_BENCHMARK_DIR"] = BenchRun.folder.path
        if e["WINMAC_DATA_DIR"] == nil { e["WINMAC_DATA_DIR"] = Paths.saves.path }
        return e
    }
}
