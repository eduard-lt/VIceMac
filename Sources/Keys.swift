import Foundation

/// WinMac's keyboard and mouse file, controls.ini in the saves folder. Only the lines that change are touched, so
/// comments and settings VIceMac doesn't know stay. WinMac picks up a saved change even while the game is open.
struct KeyFile: Equatable {
    enum Group: String, CaseIterable { case foot = "On foot", car = "Driving", air = "Flying", menu = "Phone, map and menus", mini = "Minigames and break-ins", other = "Other" }
    struct Action: Equatable { let name: String, standard: [String] }

    static let file = Paths.saves.appendingPathComponent("controls.ini")
    static let standards = Paths.winmac.appendingPathComponent("crates/winmac-hle/src/modules/controls-defaults.txt")

    private(set) var text: String { didSet { index() } }
    let actions: [Action]
    /// Every value the file sets, by name, so drawing the page doesn't read the text again for each key.
    private var values: [String: [String]] = [:]

    /// The actions and their standard keys come from the installed WinMac, so an update brings its new ones.
    init(text: String, standards: String) {
        self.text = text
        actions = Self.lines(standards).compactMap { Self.pair($0) }.filter { !$0.0.hasPrefix("pad_") }.map { Action(name: $0.0, standard: Self.list($0.1) ?? []) }
        index()
    }

    private mutating func index() { values = Dictionary(grouping: Self.lines(text).compactMap { Self.pair($0) }, by: \.0).mapValues { $0.map(\.1) } }

    static func load() -> KeyFile? {
        guard let standards = try? String(contentsOf: standards, encoding: .utf8) else { return nil }
        let map = KeyFile(text: (try? read()) ?? "", standards: standards)
        return map.actions.isEmpty ? nil : map
    }

    /// Empty when there is no file yet. Throws when there is one that can't be read, so it is never written over.
    static func read() throws -> String {
        FileManager.default.fileExists(atPath: file.path) ? try String(contentsOf: file, encoding: .utf8) : ""
    }

    /// Takes in what the game or a text editor changed since.
    mutating func reload() throws { text = try Self.read() }
    mutating func restore(_ text: String) { self.text = text }

    func save() throws {
        try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: Self.file, options: .atomic)
    }

    // MARK: Reading

    /// The keys of an action, or nil when the file leaves it standard.
    func own(_ action: String) -> [String]? {
        guard let keys = (values[action] ?? []).compactMap(Self.list).last, keys != standard(action) else { return nil }
        return keys
    }
    func standard(_ action: String) -> [String] { actions.first { $0.name == action }?.standard ?? [] }
    func keys(_ action: String) -> [String] { own(action) ?? standard(action) }
    func number(_ option: Option) -> Double { (values[option.name] ?? []).compactMap { Double($0) }.last { $0.isFinite } ?? option.standard }
    var changed: Bool { actions.contains { own($0.name) != nil } || Self.options.contains { number($0) != $0.standard } }

    /// Other actions that use one of this action's keys at the same time. Sharing that WinMac itself does is left out.
    func clashes(_ action: String) -> [(key: String, with: String)] {
        let group = Self.group(action)
        return keys(action).flatMap { key in
            actions.filter { other in
                guard other.name != action, keys(other.name).contains(where: { Self.side($0) == Self.side(key) }) else { return false }
                let theirs = Self.group(other.name), always: Set<Group> = [.menu, .mini, .other]
                guard theirs == group || always.contains(theirs) || always.contains(group) else { return false }
                return !(standard(action).contains(key) && other.standard.contains(key))
            }.map { (key, $0.name) }
        }
    }
    /// Shift stands for either side's Shift, and so on.
    private static func side(_ key: String) -> String { ["SHIFT", "CTRL", "ALT"].first { key == "L" + $0 || key == "R" + $0 } ?? key }

    // MARK: Changing

    /// Nil or the standard keys comment the line out, so WinMac's own keys apply, now and after updates.
    mutating func set(_ action: String, _ keys: [String]?) {
        rewrite(action, keys.flatMap { $0 == standard(action) ? nil : $0.isEmpty ? "NONE" : $0.joined(separator: ", ") })
    }
    mutating func set(_ option: Option, _ value: Double) {
        rewrite(option.name, value == option.standard ? nil : String(format: "%g", value))
    }
    mutating func reset() {
        for a in actions { set(a.name, nil) }
        for o in Self.options { set(o, o.standard) }
    }

    private mutating func rewrite(_ name: String, _ value: String?) {
        let windows = text.contains("\r\n")
        var all = Self.lines(text)
        let mine = all.indices.filter { Self.pair(all[$0])?.0 == name }
        if mine.isEmpty && value == nil { return }
        for i in mine { all[i] = "; " + all[i] }
        if let value {
            if let i = mine.last { all[i] = "\(name) = \(value)" } else {
                if all == [""] { all = ["; WinMac's keys. Lines here replace the standard ones.", ""] }
                all.insert("\(name) = \(value)", at: all.last == "" ? all.count - 1 : all.count)
            }
        }
        text = all.joined(separator: windows ? "\r\n" : "\n")
    }

    static func lines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }
    /// "name = value ; comment", or nil for any other line.
    static func pair(_ line: String, comment: Set<Character> = [";"]) -> (String, String)? {
        let parts = line.prefix { !comment.contains($0) }.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: CharacterSet.whitespaces.union(["\u{FEFF}"])) }
        return parts.count == 2 && !parts[0].isEmpty ? (parts[0].lowercased(), parts[1]) : nil
    }
    /// The keys WinMac knows in a list, or nil when it would ignore the line.
    static func list(_ value: String) -> [String]? {
        if value.lowercased() == "none" { return [] }
        let keys = value.uppercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter(names.contains)
        return keys.isEmpty ? nil : keys
    }

    // MARK: Names

    static let keyList: [(String, [String])] = [
        ("Letters", "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)),
        ("Numbers", (0...9).map(String.init)),
        ("Mouse", (1...5).map { "MOUSE\($0)" }),
        ("Special", ["SPACE", "SHIFT", "CTRL", "ALT", "TAB", "ENTER", "ESC", "BACKSPACE", "CAPSLOCK", "UP", "DOWN", "LEFT", "RIGHT",
                     "LSHIFT", "RSHIFT", "LCTRL", "RCTRL", "LALT", "RALT", "INSERT", "DELETE", "HOME", "END", "PAGEUP", "PAGEDOWN"]),
        ("Keypad", (0...9).map { "NUM\($0)" } + ["NUMADD", "NUMSUBTRACT", "NUMMULTIPLY", "NUMDIVIDE", "NUMDECIMAL"]),
        ("Function keys", (1...12).map { "F\($0)" }),
    ]
    static let names = Set(keyList.flatMap(\.1))
    /// WinMac uses these itself: on-foot keys, releasing the mouse, its settings menu.
    static let reserved: Set = ["F5", "F6", "F10"]

    static func title(key: String) -> String {
        let words = ["MOUSE1": "Left click", "MOUSE2": "Right click", "MOUSE3": "Middle click", "MOUSE4": "Mouse 4", "MOUSE5": "Mouse 5",
                     "CTRL": "Control", "ALT": "Option", "LCTRL": "Left Control", "RCTRL": "Right Control", "LALT": "Left Option", "RALT": "Right Option",
                     "LSHIFT": "Left Shift", "RSHIFT": "Right Shift", "ENTER": "Return", "BACKSPACE": "Delete", "DELETE": "Forward Delete", "CAPSLOCK": "Caps Lock",
                     "UP": "↑", "DOWN": "↓", "LEFT": "←", "RIGHT": "→", "PAGEUP": "Page Up", "PAGEDOWN": "Page Down", "NUMADD": "Keypad +", "NUMSUBTRACT": "Keypad −",
                     "NUMMULTIPLY": "Keypad ×", "NUMDIVIDE": "Keypad ÷", "NUMDECIMAL": "Keypad ."]
        if let word = words[key] { return word }
        if key.hasPrefix("NUM") { return "Keypad " + key.dropFirst(3) }
        return key.count <= 3 && key != "TAB" && key != "ESC" && key != "END" ? key : key.capitalized
    }

    /// The file names actions after pad buttons, so `sprint` is the jump button. These say what happens in the game.
    private static let actionNames: [(Group, [(String, String)])] = [
        (.foot, [("move_up", "Walk forward"), ("move_down", "Walk back"), ("move_left", "Walk left"), ("move_right", "Walk right"), ("walk", "Walk slowly (hold)"),
                 ("crouch", "Sprint"), ("sprint", "Jump"), ("reload", "Crouch, reload"), ("shoot_key", "Shoot"), ("aim_key", "Aim"), ("jump", "Melee, climb"), ("melee", "Melee, extra key"),
                 ("weapon_wheel", "Weapon wheel"), ("cover", "Take cover"), ("look_behind", "Look behind"), ("focus", "Focus"), ("enter_vehicle", "Get in or out of a vehicle"), ("interact", "Interact")]),
        (.car, [("handbrake", "Handbrake"), ("horn", "Horn"), ("headlights", "Headlights"), ("radio_wheel", "Radio"),
                ("drive_gas", "Accelerate, extra key"), ("drive_brake", "Brake, extra key"), ("drive_left", "Steer left, extra key"), ("drive_right", "Steer right, extra key")]),
        (.air, [("flight_throttle_up", "Throttle up"), ("flight_throttle_down", "Throttle down"), ("flight_pitch_down", "Nose down"), ("flight_pitch_up", "Nose up"),
                ("flight_yaw_left", "Turn left (rudder)"), ("flight_yaw_right", "Turn right (rudder)"), ("flight_roll_left", "Roll left"), ("flight_roll_right", "Roll right"),
                ("flight_fire", "Fire"), ("flight_gear", "Landing gear")]),
        (.menu, [("menu", "Pause, back"), ("pause", "Pause, extra key"), ("view", "Map"), ("map", "Map, extra key"), ("confirm", "Confirm"), ("cancel", "Back, cancel"),
                 ("dpad_up", "Phone, D-pad up"), ("dpad_down", "D-pad down"), ("dpad_left", "D-pad left"), ("dpad_right", "D-pad right")]),
        (.mini, [("spin", "Hotwire (hold)"), ("right_stick_drag", "Right stick with the mouse (hold)"), ("left_stick_drag", "Left stick with the mouse (hold)"),
                 ("right_stick_mouse", "Mouse as right stick (hold)"), ("soft_trigger", "Light trigger press (hold)"),
                 ("right_stick_up", "Right stick up"), ("right_stick_down", "Right stick down"), ("right_stick_left", "Right stick left"), ("right_stick_right", "Right stick right")]),
    ]
    static func title(_ action: String) -> String {
        actionNames.flatMap(\.1).first { $0.0 == action }?.1 ?? action.replacingOccurrences(of: "_", with: " ").capitalized
    }
    static func group(_ action: String) -> Group { actionNames.first { $0.1.contains { $0.0 == action } }?.0 ?? .other }
    func names(in group: Group) -> [String] {
        let known = Set(actions.map(\.name))
        return group == .other ? actions.map(\.name).filter { Self.group($0) == .other }
                               : Self.actionNames.first { $0.0 == group }?.1.map(\.0).filter(known.contains) ?? []
    }

    // MARK: Options

    struct Option: Equatable, Identifiable {
        let name: String, title: String, detail: String, standard: Double
        /// Nil for an on/off switch.
        var range: ClosedRange<Double>? = nil
        var id: String { name }
    }
    static let options = [
        Option(name: "sensitivity", title: "Mouse speed", detail: "How fast the camera turns. In the game, [ and ] change it too.", standard: 1, range: 0.1...3),
        Option(name: "ads_sensitivity", title: "Mouse speed when aiming", detail: "On top of the mouse speed.", standard: 1, range: 0.25...1.5),
        Option(name: "invert_y", title: "Invert up and down", detail: "Moving the mouse up looks down.", standard: 0),
        Option(name: "wheel_invert", title: "Reverse the scroll wheel", detail: "For changing weapons and zooming.", standard: 0),
        Option(name: "scroll_zoom", title: "Scroll to zoom while aiming", detail: "Off changes weapons instead.", standard: 1),
        Option(name: "lmb_melee", title: "Left click fights", detail: "With no weapon out, the left button punches.", standard: 1),
        Option(name: "keyboard_driving", title: "PC driving keys", detail: "W and S are gas and brake, and the left button shoots.", standard: 1),
        Option(name: "vehicle_auto_center", title: "Camera returns behind the vehicle", detail: "Off leaves it where you point it.", standard: 1),
        Option(name: "flight_mouse", title: "Fly with the mouse", detail: "Off flies with I, J, K and L.", standard: 1),
        Option(name: "walk_scale", title: "Slow walk speed", detail: "Used while you hold the slow walk key.", standard: 0.4, range: 0.1...0.95),
    ]
}

// MARK: Bringing in a bindings.ini

/// A bindings.ini from VODKA, which names keys by pad button. What has a counterpart in WinMac is brought over.
struct KeyImport {
    private(set) var keys: [(action: String, keys: [String])] = []
    private(set) var options: [(KeyFile.Option, Double)] = []
    /// Lines with a key that WinMac has no place for.
    private(set) var left: [String] = []

    /// VODKA's name, the WinMac action on the same button, and the one it means with AutoPadLayout on: that setting moves
    /// run, jump, crouch and melee to fit the game's Default controls, which WinMac always plays with.
    private static let table: [(String, String, String)] = [
        ("a", "sprint", "crouch"), ("b", "reload", "jump"), ("x", "jump", "sprint"), ("ls", "crouch", "reload"),
    ] + [("y", "enter_vehicle"), ("lb", "weapon_wheel"), ("rb", "cover"), ("rs", "look_behind"), ("rt", "shoot_key"), ("lt", "aim_key"),
         ("menu", "menu"), ("view", "view"), ("dpadup", "dpad_up"), ("dpaddown", "dpad_down"), ("dpadleft", "dpad_left"), ("dpadright", "dpad_right"),
         ("moveup", "move_up"), ("movedown", "move_down"), ("moveleft", "move_left"), ("moveright", "move_right"),
         ("lookup", "right_stick_up"), ("lookdown", "right_stick_down"), ("lookleft", "right_stick_left"), ("lookright", "right_stick_right"),
         ("focus", "focus"), ("horn", "horn"), ("handbrake", "handbrake"), ("headlights", "headlights"), ("rightstickmouse", "right_stick_mouse"),
         ("aircraftyawleft", "flight_yaw_left"), ("aircraftyawright", "flight_yaw_right"), ("aircraftrollleft", "flight_roll_left"), ("aircraftrollright", "flight_roll_right"),
         ("aircraftpitchforward", "flight_pitch_down"), ("aircraftpitchback", "flight_pitch_up"), ("aircraftfire", "flight_fire"), ("aircraftgear", "flight_gear"),
    ].map { ($0.0, $0.1, $0.1) }
    private static let noPlace = ["quickthrow": "Quick throw", "switchshoulder": "Switch shoulder", "dive": "Dive", "vehicleaim": "Aim in a vehicle", "sprint": "Sprint, extra key"]
    private static let other = ["ESCAPE": "ESC", "RETURN": "ENTER", "CONTROL": "CTRL", "LCONTROL": "LCTRL", "RCONTROL": "RCTRL", "BACK": "BACKSPACE", "BKSP": "BACKSPACE", "SPACEBAR": "SPACE",
                                "PGUP": "PAGEUP", "PGDN": "PAGEDOWN", "CAPS": "CAPSLOCK", "INS": "INSERT", "DEL": "DELETE", "LMB": "MOUSE1", "RMB": "MOUSE2", "MMB": "MOUSE3"]

    init?(_ text: String, into map: KeyFile) {
        var lines: [String: String] = [:]
        for (name, value) in KeyFile.lines(text).compactMap({ KeyFile.pair($0, comment: ["#", ";"]) }) { lines[name] = value }
        // Any two of its own names tell it from other .ini files.
        guard Set(lines.keys).intersection(["rt", "lt", "moveup", "aimsensitivity", "autopadlayout", "nativeaim"]).count >= 2 else { return nil }
        func on(_ name: String) -> Bool? { lines[name].map { !["0", "off", "false", "no"].contains($0.lowercased()) } }
        let moved = on("autopadlayout") ?? true
        let known = Set(map.actions.map(\.name))
        for (theirs, plain, auto) in Self.table {
            let action = moved ? auto : plain
            // "none" there means the pad button has no key. WinMac's own key stays, so nothing becomes unreachable.
            guard known.contains(action), let value = lines[theirs], !value.isEmpty, value.lowercased() != "none" else { continue }
            var found: [String] = []
            for part in value.uppercased().split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                let key = Self.other[part] ?? part.replacingOccurrences(of: "NUMPAD", with: "NUM")
                // WinMac has separate actions for confirm and back, on these keys already.
                if ["sprint", "crouch"].contains(action), map.keys("confirm").contains(key) { continue }
                if ["reload", "jump"].contains(action), map.keys("cancel").contains(key) { continue }
                if KeyFile.names.contains(key), !KeyFile.reserved.contains(key) { found.append(key) } else { left.append("\(KeyFile.title(action)): \(part)") }
            }
            if !found.isEmpty { keys.append((action, found)) }
        }
        for (name, title) in Self.noPlace.sorted(by: { $0.value < $1.value }) {
            if let value = lines[name], !value.isEmpty, value.lowercased() != "none" { left.append("\(title): \(value)") }
        }
        func option(_ name: String) -> KeyFile.Option { KeyFile.options.first { $0.name == name }! }
        if let v = on("inverty") { options.append((option("invert_y"), v ? 1 : 0)) }
        if let v = on("keyboarddriving") { options.append((option("keyboard_driving"), v ? 1 : 0)) }
        if let v = on("vehicleautocenter") { options.append((option("vehicle_auto_center"), v ? 1 : 0)) }
        // Different units: VODKA's own standard, 0.0015, counts as WinMac's 1.
        if let v = lines["aimsensitivity"].flatMap(Double.init), v.isFinite, v > 0 {
            options.append((option("sensitivity"), min(3, max(0.1, (v / 0.0015 * 100).rounded() / 100))))
        }
    }

    func apply(to map: inout KeyFile) {
        for (action, list) in keys { map.set(action, list) }
        for (option, value) in options { map.set(option, value) }
    }
}
