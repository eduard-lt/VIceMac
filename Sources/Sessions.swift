import Foundation

/// How one evening of playing went. Made from the game's log once it closes, with the temperatures VIceMac noted meanwhile.
struct Session: Codable, Identifiable, Equatable {
    struct Speed: Codable, Equatable { let at: Double, fps: Double }
    /// `hot` is when macOS slows the chip down to cool it.
    struct Heat: Codable, Equatable { let at: Double, celsius: Double?, hot: Bool }
    var start: Date
    /// Seconds from the start of the game, like every `at`.
    var seconds: Double
    /// Real frames, without the made-up ones. Each covers about five seconds.
    var speeds: [Speed]
    var heats: [Heat]
    /// 99 of 100 frames come at least this fast, in the middle one of the five-second stretches. Loading would spoil a total.
    var low: Double?
    /// Frames that took longer than a tenth of a second.
    var stutters: Int
    var options: Options
    var summary: String
    var winmac: String?

    var id: Date { start }
    var fps: Double { speeds.map(\.fps).reduce(0, +) / Double(max(1, speeds.count)) }
    var hottest: Double? { heats.compactMap(\.celsius).max() }
    /// The share of the time the Mac was held back by its heat.
    var hotShare: Double { heats.isEmpty ? 0 : Double(heats.filter(\.hot).count) / Double(heats.count) }

    static var folder: URL { Paths.support.appendingPathComponent("Sessions") }
    private static func file(_ start: Date, in folder: URL) -> URL { folder.appendingPathComponent("\(Int(start.timeIntervalSince1970)).json") }
    var url: URL { Self.file(start, in: Self.folder) }

    /// Nil for less than about half a minute of play.
    static func read(_ log: String, start: Date, heats: [Heat], options: Options, summary: String, winmac: String?) -> Session? {
        let clock = ISO8601DateFormatter(); clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var speeds: [Speed] = [], lows: [Double] = [], stutters = 0
        for line in log.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression).split(separator: "\n") {
            func value(_ key: String) -> Substring? { line.range(of: " \(key)=").map { line[$0.upperBound...].prefix { $0 != " " } } }
            if line.contains("metal frame summary"), let fps = value("fps").flatMap({ Double($0) }), let word = line.split(separator: " ").first, let now = clock.date(from: String(word)) {
                speeds.append(Speed(at: now.timeIntervalSince(start), fps: fps))
                stutters += value("hitches").flatMap { Int($0) } ?? 0
            } else if line.contains("metal frame times"), let all = value("tenths_ms") {
                let took = all.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: ["\""])) }.sorted()
                if took.count >= 20, let slow = Optional(took[Int(Double(took.count - 1) * 0.99)]), slow > 0 { lows.append(10_000 / slow) }
            }
        }
        guard speeds.count >= 6, let end = speeds.last?.at else { return nil }
        return Session(start: start, seconds: end, speeds: speeds, heats: heats, low: lows.isEmpty ? nil : lows.sorted()[lows.count / 2],
                       stutters: stutters, options: options, summary: summary, winmac: winmac)
    }

    static let kept = 50
    /// Keeps it, and lets go of the oldest beyond fifty.
    func save(in folder: URL = folder) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: Self.file(start, in: folder), options: .atomic)
        for old in Self.all(in: folder).dropFirst(Self.kept) { try? fm.removeItem(at: Self.file(old.start, in: folder)) }
    }
    /// Newest first.
    static func all(in folder: URL = folder) -> [Session] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
            .compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONDecoder().decode(Session.self, from: $0) } }.sorted { $0.start > $1.start }
    }
}

/// The chip's temperature sensors. Apple has no public way to read them, so every step may fail, and then there is no number.
enum Sensors {
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias Match = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias Services = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias Property = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias Event = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias Value = @convention(c) (AnyObject, Int32) -> Double
    private static let kit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
    private static func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(kit, name).map { unsafeBitCast($0, to: type) } }

    /// The client has to stay, or its sensors stop answering.
    private static let found: (client: AnyObject, chip: [AnyObject])? = {
        guard let create = find("IOHIDEventSystemClientCreate", Create.self), let match = find("IOHIDEventSystemClientSetMatching", Match.self),
              let services = find("IOHIDEventSystemClientCopyServices", Services.self), let property = find("IOHIDServiceClientCopyProperty", Property.self),
              let client = create(nil)?.takeRetainedValue() else { return nil }
        _ = match(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        let all = (services(client)?.takeRetainedValue() as [AnyObject]?) ?? []
        return (client, all.filter { chip(property($0, "Product" as CFString)?.takeRetainedValue() as? String ?? "") })
    }()
    /// The names differ from chip to chip. Battery, storage and calibration don't count.
    static func chip(_ name: String) -> Bool { name.contains("tdie") || name.contains("MTR Temp") }
    static func sensible(_ celsius: Double) -> Bool { (1..<130).contains(celsius) }

    /// The hottest spot on the chip.
    static func hottest() -> Double? {
        guard let found, let event = find("IOHIDServiceClientCopyEvent", Event.self), let value = find("IOHIDEventGetFloatValue", Value.self) else { return nil }
        return found.chip.compactMap { event($0, 15, 0, 0)?.takeRetainedValue() }.map { value($0, 15 << 16) }.filter(sensible).max()
    }
}
