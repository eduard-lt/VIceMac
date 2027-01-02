import Foundation

/// Picture settings under a name. What belongs to the player and the Mac stays out: the game folder, controller, mods, backups and icon.
struct Profile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var options: Options

    func applied(to now: Options) -> Options {
        var o = options
        o.game = now.game; o.icon = now.icon; o.prompts = now.prompts; o.vibration = now.vibration; o.useMods = now.useMods
        o.arm64 = now.arm64
        o.autoBackup = now.autoBackup; o.autoUpdateCheck = now.autoUpdateCheck; o.memorySaver = now.memorySaver
        return o
    }
}

/// The profiles that come with VIceMac. They leave fixes, screen effects, HDR and advanced switches as they are.
enum Preset: String, CaseIterable, Identifiable {
    case balanced = "Balanced", smooth = "Smooth", best = "Best looking", battery = "On battery"
    var id: String { rawValue }
    var symbol: String { switch self { case .balanced: "circle.lefthalf.filled"; case .smooth: "hare.fill"; case .best: "sparkles"; case .battery: "battery.75percent" } }
    var detail: String {
        switch self {
        case .balanced: "Where VIceMac starts"
        case .smooth: "Simple lighting, up to 60"
        case .best: "Richest picture, slowest"
        case .battery: "Lightest, up to 30"
        }
    }
    /// Series X wants more than 24 GB of memory. Smaller Macs get Series S in 1440p.
    func applied(to now: Options, memoryGB: Int = Options.macMemoryGB, chip: String = Lighting.macChip) -> Options {
        var o = now
        o.console = .seriesS; o.lighting = .standard(chip: chip, memoryGB: memoryGB); o.resolution = nil; o.sharpness = .sharp
        o.frameLimit = 30; o.frameGeneration = self != .battery; o.steadyRate = Options.standardSteadyRate(chip: chip); o.viewDistance = 0.7; o.fsr4 = true
        switch self {
        case .balanced: break
        case .smooth: o.lighting = .fill; o.sharpness = .fast; o.frameLimit = 60
        case .best: o.lighting = .rays; o.console = memoryGB > 24 ? .seriesX : .seriesS; o.resolution = .p1440; o.sharpness = .sharpest; o.viewDistance = 1
        case .battery: o.lighting = .fill; o.sharpness = .fastest
        }
        return o
    }
}

extension Options {
    /// Whether both give the game the same settings. "The console's own resolution" equals that resolution picked by hand.
    func same(as other: Options) -> Bool {
        var a = self, b = other
        a.resolution = a.picture; b.resolution = b.picture
        return a == b
    }
}
