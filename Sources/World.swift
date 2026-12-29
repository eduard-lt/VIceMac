import CryptoKit
import Foundation

/// What the player picked for the running game: the weather, the hour and a colour look. VIceMac's own Lua mod reads it
/// from a small file twice a second, so it changes while the game runs. ViceHook (MIT) runs the mod.
struct World: Codable, Equatable {
    /// The game's names. Nil leaves the weather to the story.
    var weather: String?
    /// The clock is held at this hour. Nil lets it run.
    var hour: Int?
    var look: Look?
    var strength = 1.0
    /// No camera shake.
    var steady = false

    static let weathers: [(title: String, name: String)] = [
        ("Sunny", "am_sunny"), ("Clear", "am_clear"), ("Cloudy", "am_clouds"), ("Overcast", "am_overcast"), ("Fog", "am_fog"), ("Thick fog", "am_veryfoggy"),
        ("Drizzle", "am_drizzle"), ("Rain", "am_rain"), ("Heavy rain", "am_heavyrain"), ("Thunderstorm", "am_thunder_storm"), ("Tropical storm", "am_tropical_storm"), ("Hurricane", "am_hurricane"),
    ]

    enum Look: String, Codable, CaseIterable, Identifiable {
        case neon = "Vice neon", pink = "Miami pink", golden = "Golden hour", cold = "Cold blue", film = "Old film", noir = "Black and white"
        var id: String { rawValue }
        /// The game's own colour grading. Every value here is 1 in the normal picture.
        var grading: [String: Double] {
            switch self {
            case .neon: ["shadows_gain_r": 0.95, "shadows_gain_b": 1.35, "highlights_gain_r": 1.2, "highlights_gain_g": 0.88, "highlights_gain_b": 1.15, "global_saturation_a": 1.35]
            case .pink: ["global_gain_r": 1.15, "global_gain_g": 0.92, "global_gain_b": 1.08, "global_saturation_a": 1.15]
            case .golden: ["global_gain_r": 1.16, "global_gain_b": 0.8, "global_saturation_a": 1.1]
            case .cold: ["global_gain_r": 0.86, "global_gain_b": 1.18, "global_saturation_a": 0.85]
            case .film: ["global_gain_r": 1.08, "global_gain_b": 0.86, "global_saturation_a": 0.55, "global_contrast_a": 1.08]
            case .noir: ["global_saturation_a": 0, "global_contrast_a": 1.1]
            }
        }
    }

    /// What the mod reads. A strength of 0 is the normal picture.
    var message: Data {
        struct Message: Encodable { let weather: String?, hour: Int?, look: [String: Double], steady: Bool }
        var values: [String: Double] = [:]
        if let look {
            for (key, value) in look.grading { values["postfx_color_grading_" + key] = 1 + (value - 1) * min(1, max(0, strength)) }
            values["postfx_color_grading_enabled"] = 1
        }
        let coder = JSONEncoder(); coder.outputFormatting = .sortedKeys
        return (try? coder.encode(Message(weather: weather, hour: hour.map { min(23, max(0, $0)) }, look: values, steady: steady))) ?? Data("{}".utf8)
    }
}

/// ViceHook and VIceMac's mod for it, in the mods folder.
enum WorldMod {
    static let name = "vicemac"
    static func script(_ folder: URL) -> URL { folder.appendingPathComponent("scripts/\(name)") }

    /// ViceHook needs one of these beside it to run Lua mods.
    static func hooked(_ folder: URL = Mod.folder) -> Bool {
        let on = Set(Mod.list(folder).filter { $0.kind == .plugin && $0.on }.map { $0.name.lowercased() })
        return on.contains("vicehook.dll") && (on.contains("vicelua.asi") || on.contains("vicemenu.asi"))
    }
    static func ready(_ folder: URL = Mod.folder) -> Bool {
        hooked(folder) && FileManager.default.fileExists(atPath: script(folder).appendingPathComponent("main.lua").path)
    }
    /// The mod writes this when it starts, which is when a save has opened.
    static func connected(_ folder: URL = Mod.folder) -> Bool { FileManager.default.fileExists(atPath: script(folder).appendingPathComponent("connected.txt").path) }

    static func write(_ world: World, to folder: URL = Mod.folder) throws {
        try world.message.write(to: script(folder).appendingPathComponent("world.json"), options: .atomic)
    }

    /// Puts this version's mod in place. Also done before every start, so an updated VIceMac brings its own along.
    static func place(_ world: World, in folder: URL = Mod.folder) throws {
        let script = script(folder), fm = FileManager.default
        try fm.createDirectory(at: script, withIntermediateDirectories: true)
        try? fm.removeItem(at: script.appendingPathComponent("connected.txt"))
        try write(world, to: folder)
        try Data(manifest.utf8).write(to: script.appendingPathComponent("manifest.ini"), options: .atomic)
        try Data(lua.utf8).write(to: script.appendingPathComponent("main.lua"), options: .atomic)
        // ViceHook's console can't be seen on WinMac, so its key would only get in the way.
        let ini = folder.appendingPathComponent("ViceHook.ini")
        if !fm.fileExists(atPath: ini.path) { try Data("[keys]\nconsole_key=none\nreload_key=none\n".utf8).write(to: ini) }
    }

    // MARK: Getting ViceHook

    /// The version VIceMac was tested with, so a later one can't change what runs in the game.
    static let hookVersion = "0.36.0", hookSum = "327f61c78a29b6a2cea4ffe23f5f874ee2fd238bcc43ca085907a323a97c41f0"

    static func download() async throws -> URL {
        let url = URL(string: "https://github.com/0x000NULL/vicehook/releases/download/v\(hookVersion)/ViceHook-\(hookVersion)-windows-x64.zip")!
        let (file, response) = try await URLSession.shared.download(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Mod.Refusal("ViceHook couldn’t be downloaded. Try again later.") }
        return file
    }

    /// Adds only the hook and what runs Lua. ViceMenu stays out: WinMac can't show it, and a controller could open it unseen.
    static func add(_ zip: URL, to folder: URL = Mod.folder, sum: String = hookSum) throws {
        let hash = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
        guard hash == sum else { throw Mod.Refusal("The ViceHook download doesn’t match its checksum. Try again.") }
        let fm = FileManager.default, work = fm.temporaryDirectory.appendingPathComponent("vicemac-hook-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        guard Model.shell("/usr/bin/unzip", ["-q", "-o", zip.path, "bin/ViceHook.dll", "bin/ViceLua.asi", "-d", work.path]).status == 0 else { throw Mod.Refusal("ViceHook couldn’t be unpacked.") }
        for file in ["ViceHook.dll", "ViceLua.asi"] {
            _ = try Mod.add(work.appendingPathComponent("bin/\(file)"), to: folder)
            if let off = Mod.list(folder).first(where: { !$0.on && $0.name.lowercased() == file.lowercased() }) { try off.turn(on: true) }
        }
    }

    // MARK: The mod

    static let manifest = "id = \(name)\nname = VIceMac\nversion = 1.0.0\nmin_vicehook = 0.19.0\n"
    static let lua = #"""
    -- VIceMac's own mod: the weather, the hour, the colours and the steady camera picked on its Enhanced page, and gyro aiming.
    -- VIceMac writes world.json and puts this file back before every start, so edits here don't last.
    local text, now = nil, {}
    local heldWeather, heldHour = false, false
    local heldLook = {}

    local function weather()
      if now.weather then
        vh.native("MISC::SET_WEATHER_TYPE", vh.joaat(now.weather), true, true, true, 0.0, true, false)
        heldWeather = true
      elseif heldWeather then
        vh.native("MISC::CLEAR_WEATHER_TYPE_PERSIST")
        heldWeather = false
      end
    end

    local function hour()
      if now.hour then
        -- Loading a save or a mission can move the clock.
        if not heldHour or vh.native("CLOCK::GET_CLOCK_HOURS") ~= now.hour then
          vh.native("CLOCK::SET_CLOCK_TIME", now.hour, 0, 0, false)
          vh.native("CLOCK::PAUSE_CLOCK", true, false)
          heldHour = true
        end
      elseif heldHour then
        vh.native("CLOCK::PAUSE_CLOCK", false, false)
        heldHour = false
      end
    end

    local function look()
      local want = now.look or {}
      -- Only what differs: clearing first would show the normal picture for a frame.
      for name in pairs(heldLook) do
        if not want[name] then vh.timecycle_var_clear(name) end
      end
      for name, value in pairs(want) do
        if heldLook[name] ~= value and not vh.timecycle_var_set(name, value) then vh.log("this game has no " .. name) end
      end
      heldLook = want
    end

    local function read()
      local new = vh.read_file("world.json")
      if new and new ~= text then
        local world = vh.json.decode(new)
        if type(world) == "table" then
          text = new
          local before = now.weather
          now = world
          if now.weather ~= before then weather() end
          look()
          vh.log("changed to " .. new)
        end
      end
      hour()
    end

    -- gyro.txt: how far the controller has turned since VIceMac opened, left and up in degrees, and whether that counts now.
    -- Only the change since the last frame moves the view. The game's camera counts in radians.
    local gyro, yaw, pitch = false, nil, nil
    local function aim()
      local y, p, when = (vh.read_file("gyro.txt") or ""):match("^(%S+) (%S+) (%a+)")
      y, p = tonumber(y), tonumber(p)
      if not y or not p then return end
      local left, up = y - (yaw or y), p - (pitch or p)
      yaw, pitch = y, p
      -- More than this in one frame is VIceMac starting over, or a long pause.
      if (left == 0 and up == 0) or math.abs(left) > 60 or math.abs(up) > 60 or when == "no" then return end
      if not vh.native("CAM::IS_GAMEPLAY_CAM_RENDERING") then return end
      -- "aim" is ZL held. The game stops calling it aiming after a second, so it is only asked in a car, where ZL brakes.
      if when == "aim" and vh.native("PED::IS_PED_IN_ANY_VEHICLE", vh.native("PLAYER::PLAYER_PED_ID"), false, false, false)
        and not vh.native("PLAYER::IS_PLAYER_FREE_AIMING", 0) then return end
      vh.native("CAM::VI_SET_GAMEPLAY_CAM_RELATIVE_HEADING_AND_PITCH",
        vh.native("CAM::GET_GAMEPLAY_CAM_RELATIVE_HEADING") + math.rad(left), vh.native("CAM::GET_GAMEPLAY_CAM_RELATIVE_PITCH") + math.rad(up))
    end

    vh.every(500, function()
      read()
      gyro = vh.read_file("gyro.txt") ~= nil
    end)
    vh.on_frame(function()
      if now.steady then vh.native("CAM::SET_GAMEPLAY_CAM_SHAKE_AMPLITUDE", 0.0) end
      if gyro then aim() end
    end)
    -- A save that was just opened brings its own weather.
    vh.on("player_spawned", function() vh.after(2000, weather) end)
    vh.on_unload(function()
      now = {}
      weather() hour() vh.timecycle_var_clear()
    end)
    vh.write_file("connected.txt", "1")
    """#
}
