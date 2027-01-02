import Foundation

/// One of WinMac's launch switches, as its own catalogue describes it. Read from the installed WinMac, so an update brings its new ones.
struct Knob: Decodable, Identifiable, Equatable {
    let key: String, name: String, summary: String, group: String, values: String, status: String
    let `default`: String
    let needs: String?
    var id: String { key }

    static let file = Paths.winmac.appendingPathComponent("tools/macos/launcher/data/switches.json")
    static let groups = ["World", "Picture", "Upscaling", "Frame generation", "Lighting", "Speed", "Memory", "Shaders", "GPU work",
                         "Loading", "Sound", "Controls", "Stability", "Diagnostics", "Setup"]
    /// The ones with a visible effect and little to break, in the order they are shown.
    static let goodToTry = ["WINMAC_TRAFFIC_DENSITY", "WINMAC_CROWD_DENSITY", "WINMAC_RAIN_FIX", "WINMAC_RAIN_LAYER", "WINMAC_WAIT_FOR_CULL",
                            "WINMAC_FRAME_RATE", "RAYS", "WINMAC_OUTPUT", "WINMAC_UPSCALER_MODE", "WINMAC_FSR4_MODE", "WINMAC_METALFX_SHARPNESS",
                            "WINMAC_DARK_EDGES", "WINMAC_EXPOSURE_REALTIME", "WINMAC_HDR_SCENE_WHITE", "WINMAC_HDR_SHADOWS", "WINMAC_METAL_HUD_SCALE",
                            "WINMAC_FULL_SUN_SHADOWS", "WINMAC_FULL_REFLECTIONS", "WINMAC_METALFX_CALM", "WINMAC_HAIR_ROWS", "WINMAC_LEAN_SHADERS"]
    /// Left out: these move the saves away from the backups here, or choose the Wine, which the Setup page does.
    static let refused: Set = ["WINMAC_SAVES_FOLDER", "WINMAC_DATA_DIR", "WINMAC_CONFIG", "WINMAC_WINE_ARM64", "WINMAC_WINE_RUNTIME"]

    static func load(_ file: URL = file) -> [Knob] {
        ((try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Knob].self, from: $0) } ?? [])
            .filter { $0.status != "internal" && !refused.contains($0.key) }
    }

    /// The choices for a menu, or nil when the value is typed.
    var choices: [String]? {
        let parts = values.components(separatedBy: "|")
        return parts.count > 1 && parts.allSatisfy { $0.range(of: #"^[A-Za-z0-9._%-]+$"#, options: .regularExpression) != nil } ? parts : nil
    }

    func label(_ value: String) -> String {
        if let word = ["unset": "not set", "auto": "automatic", "unknown": "not known"][value] { return word }
        if let choices, Set(choices.filter { Double($0) != nil }) == ["0", "1"], let word = ["1": "On", "0": "Off"][value] { return word }
        return value
    }

    /// Why a typed value can't be used, or nil when it can.
    func problem(_ value: String) -> String? {
        guard Self.safe(value) else { return "Use one line of text." }
        let ends = values.components(separatedBy: " to ").map(Double.init)
        if ends.count == 2, let low = ends[0], let high = ends[1] {
            guard let n = Double(value), n >= low, n <= high else { return "Use a number from \(values)." }
        }
        return nil
    }

    static func safe(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 1000 && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }
    }

    static func validCustom(_ key: String) -> Bool {
        key.range(of: "^WINMAC_[A-Z0-9_]+$", options: .regularExpression) != nil && !refused.contains(key)
    }

    func matches(_ text: String) -> Bool {
        text.split(separator: " ").allSatisfy { "\(key) \(name) \(summary) \(group)".localizedCaseInsensitiveContains($0) }
    }
}
