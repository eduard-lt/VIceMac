import GameController
import CryptoKit
import Foundation

// check            quick checks, no network
// check install    installs WinMac into $VICEMAC_WINMAC, then stops at the engine
// check update     updates the WinMac in $VICEMAC_WINMAC to the newest release
// check arm64      adds Native ARM64 Wine there
// check redstone   sets up AMD Redstone in $VICEMAC_SUPPORT
@main struct Check {
    static func expect(_ ok: Bool, _ what: String) { print(ok ? "ok    \(what)" : "FAIL  \(what)"); if !ok { exit(1) } }

    @MainActor static func main() async throws {
        switch CommandLine.arguments.dropFirst().first {
        case "install", "update", "arm64", "redstone":
            guard Paths.env["VICEMAC_WINMAC"] != nil, Paths.env["VICEMAC_SUPPORT"] != nil else { print("Set VICEMAC_WINMAC and VICEMAC_SUPPORT to test folders."); exit(2) }
            let model = Model(), installer = Installer()
            if CommandLine.arguments[1] == "update" {
                installer.available = try await Release.latest()
                installer.update(model)
            } else if CommandLine.arguments[1] == "arm64" { installer.installARM64(model)
            } else if CommandLine.arguments[1] == "redstone" { model.setUpRedstone()
            } else { installer.setUp(model) }
            var last = ""
            while installer.busy || model.installingFSR || model.redstoneStep != nil {
                let now = installer.stage.map { "\($0) \(installer.detail) \(installer.percent.map { "\(Int($0))%" } ?? "")" } ?? model.redstoneStep ?? model.fsr?.text ?? ""
                if now != last { print(now); last = now }
                if installer.stage == .toolkit { installer.cancelWaiting() }
                try await Task.sleep(for: .milliseconds(200))
            }
            print("failure:", installer.failure ?? "none"); print("message:", model.message ?? "none"); print("ARM64 Wine \(model.arm64), FSR 4 \(model.fsrInstalled), Redstone \(model.redstoneReady), needs the Neural Engine prepared \(model.redstoneNeedsNeural)"); print(installer.installed)
        default:
            let p = Process(), pipe = Pipe(), start = Date()
            p.executableURL = URL(fileURLWithPath: "/bin/bash"); p.arguments = ["-c", "sleep 20 & echo one; echo; printf two"]
            p.standardOutput = pipe
            let lines = Installer.lines(of: p, pipe.fileHandleForReading)
            try p.run()
            var got: [String] = []
            for await line in lines { got.append(line) }
            expect(got.first == "one" && Date().timeIntervalSince(start) < 10, "a helper left running doesn’t keep setup waiting")
            try quick()
        }
    }

    @MainActor static func quick() throws {
        expect(Release.newer("0.1.19", than: "0.1.9"), "0.1.19 is newer than 0.1.9")
        expect(!Release.newer("0.1.19", than: "0.1.19"), "the same version is not newer")
        func release(_ tag: String, engine: Bool = true, pre: Bool = false) -> Release {
            let names = ["WinMac-\(tag)-macOS-arm64.zip"] + (engine ? ["WinMac-engine-\(tag).tar.xz", "WinMac-engine-\(tag).tar.xz.sha256"] : [])
            return Release(tag_name: tag, body: "## Highlights\n- One\n\n## What's Changed\n* abc", draft: false, prerelease: pre, assets: names.map { .init(name: $0, digest: nil) })
        }
        let all = [release("v0.1.9"), release("v0.1.21", engine: false), release("v0.1.20"), release("v0.2.0", pre: true), release("v9;rm")]
        expect(Release.newest(all)?.tag_name == "v0.1.20", "releases without an engine, previews and odd tags are passed over")
        expect(release("v0.1.9").notes == "Highlights\n- One", "notes leave the commits out")
        expect(Installer.Progress("STEP 2 5 Downloading the engine") == .step("Downloading the engine"), "STEP lines")
        expect(Installer.Progress("PROGRESS 140") == .percent(100), "PROGRESS lines stay within 100")
        expect(Installer.Progress("warning: x") == nil, "other lines are not progress")
        expect(Installer.reason("STEP 1 5 Checking\nerror: No space.\nPROGRESS 3") == "No space.", "the script's reason is shown")

        let old = try JSONDecoder().decode(Options.self, from: Data(#"{"revision":2,"fillScreen":true}"#.utf8))
        expect(old.console == .seriesS, "settings from before the console choice stay on Series S")
        expect(old.icon == .launcher && old.gameIcon != nil || !FileManager.default.fileExists(atPath: old.game), "the game's own icon is found in its folder")
        var x = old; x.console = .seriesX
        x = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(x))
        let e = x.switches(fsrInstalled: false)
        expect(e["WINMAC_CONSOLE"] == "series-x" && e["WINMAC_OUTPUT"] == "2304x1440", "Series X is saved and reaches WinMac")

        var s = Options(); func out(_ o: Options) -> String? { o.switches(fsrInstalled: false)["WINMAC_OUTPUT"] }
        expect(out(s) == "1728x1080" && s.switches(fsrInstalled: false)["WINMAC_FRAME_RATE"] == nil, "Series S starts at 1080p and the game's own 30")
        s.resolution = .p1440; s.frameLimit = 60; s.sharpness = .fastest
        s = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(s))
        let sharp = s.switches(fsrInstalled: false)
        expect(sharp["WINMAC_OUTPUT"] == "2304x1440" && sharp["WINMAC_UPSCALER_MODE"] == "44%" && sharp["WINMAC_FRAME_RATE"] == "60" && sharp["WINMAC_CONSOLE"] == "series-s", "Series S can play in 1440p")
        s.fillScreen = false
        expect(out(s) == "1920x1080" && !s.console.resolutions(fill: false).contains(.p1440), "but not in 16:9, which it can't hold")
        s.console = .seriesX; s.resolution = .p2160
        expect(out(s) == "3840x2160", "Series X goes up to 4K")
        s.console = .ps5Pro
        s = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(s))
        let pro = s.switches(fsrInstalled: false)
        expect(pro["WINMAC_CONSOLE"] == "series-x" && pro["WINMAC_PRO_LOOK"] == "1" && pro["WINMAC_OUTPUT"] == "3840x2160" && e["WINMAC_PRO_LOOK"] == nil, "the PS5 Pro look is Series X with WinMac's switch, and only when chosen")
        expect(Console.offered(memoryGB: 24).contains(.ps5Pro) && !Console.offered(memoryGB: 18).contains(.ps5Pro), "the PS5 Pro look needs 24 GB")
        var f = FSRInstall()
        f.read("fsr4: downloading the port's v4.7 release (31 MB) into /x"); f.read(" 42 31.0M   42 13.1M    0     0  9.8M      0  0:00:03")
        expect(f.part == 0.42, "the FSR 4 download shows its percent")
        f.read("fsr4: compiling graphs (about a minute the first time)"); f.read("  7 things")
        expect(f.part == nil && f.text.hasPrefix("Step 2"), "then its next step")
        f.read("fsr4: lite runs on this GPU"); f.read("fsr4: full-rg failed its check (target/fsr4-smoke.log); MetalFX")
        expect(f.tested == 2 && f.failed == ["full-rg"] && f.done.contains("passed"), "tests are counted, and a spare model may fail")
        f.read("fsr4: lite failed its check (x)"); expect(f.done.contains("MetalFX"), "but not the normal one")

        func set(_ o: Options, _ gb: Int) -> String? { o.switches(fsrInstalled: false, memoryGB: gb)["WINMAC_SET"] }
        var m = Options(); expect(old.memorySaver && set(m, 16) == "16gb" && set(m, 8) == "16gb" && set(m, 18) == nil, "16 GB Macs get WinMac's memory settings, bigger ones don't")
        m.extra = ["WINMAC_SET": "m4max-seriesx"]; expect(set(m, 16) == "m4max-seriesx", "a set chosen in Advanced wins")
        m.extra = [:]; m.memorySaver = false
        m = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(m))
        expect(set(m, 16) == nil && !Preset.smooth.applied(to: m).memorySaver && !Profile(name: "A", options: Options()).applied(to: m).memorySaver, "turning them off is saved, and profiles leave that alone")

        x.extra = ["WINMAC_OUTPUT": "1280x720", "WINMAC_TRAFFIC_DENSITY": "1.2"]
        x = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(x))
        expect(x.switches(fsrInstalled: false)["WINMAC_OUTPUT"] == "1280x720", "advanced settings are saved and win")
        x.useExtra = false
        expect(x.switches(fsrInstalled: false)["WINMAC_TRAFFIC_DENSITY"] == nil && x.extra.count == 2, "they can be paused without losing them")
        func knob(_ values: String) -> Knob { Knob(key: "WINMAC_X", name: "", summary: "", group: "", values: values, status: "stable", default: "1", needs: nil) }
        expect(knob("0|1").choices == ["0", "1"] && knob("0|1, or a list").choices == nil, "menus only for plain choices")
        expect(knob("0 to 1.5").problem("1.6") != nil && knob("0 to 1.5").problem("1.2") == nil && knob("text").problem("a\nb") != nil, "typed values are checked")
        expect(Knob.validCustom("WINMAC_ABC") && !Knob.validCustom("PATH") && !Knob.validCustom("WINMAC_SAVES_FOLDER"), "own switches are WinMac's only")
        if FileManager.default.fileExists(atPath: Knob.file.path) {
            let all = Knob.load(), keys = Set(all.map(\.key))
            // The last four came with WinMac 0.1.20.
            let has = Release.newer("0.1.20", than: Installed.winmacVersion() ?? "0") ? Array(Knob.goodToTry.dropLast(4)) : Knob.goodToTry
            expect(all.count > 300 && has.allSatisfy(keys.contains), "WinMac's catalogue loads (\(all.count)) and has every suggestion")
            expect(Set(all.map(\.group)).isSubset(of: Knob.groups), "every group can be chosen")
            expect(keys.isDisjoint(with: Knob.refused) && Knob.refused.count == 5, "refused switches are left out")
        } else { print("skip  WinMac's catalogue: no WinMac at \(Paths.winmac.path)") }

        try keys()

        let fm = FileManager.default, top = fm.temporaryDirectory.appendingPathComponent("vicemac-check-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: top) }
        let game = top.appendingPathComponent("a/b")
        try fm.createDirectory(at: game, withIntermediateDirectories: true)
        try Data().write(to: game.appendingPathComponent("game_scarlett_master.exe"))
        expect(Model.findGame(in: top) == nil, "a folder without the shaders is not the game")
        try Data().write(to: game.appendingPathComponent("shaders.rpf"))
        expect(Model.findGame(in: top)?.lastPathComponent == "b", "the game is found two folders down")
        expect(Model.findGame(in: top.deletingLastPathComponent().appendingPathComponent("none")) == nil, "a missing folder is not the game")
        try mods(top)
        try saves(top)
    }

    /// The history of play sessions.
    static func sessions(_ top: URL) throws {
        let began = ISO8601DateFormatter().date(from: "2027-01-02T13:00:00Z")!
        func played(_ n: Int) -> String { (1...n).map { i in
            let stamp = "\u{1B}[2m2027-01-02T13:00:\(String(format: "%02d", i * 5)).500000Z\u{1B}[0m INFO winmac_gpu::metal: metal frame "
            return stamp + "summary \u{1B}[3mframe\u{1B}[0m=9 fps=\(i * 10).0 frame_ms=1 hitches=2 held_poll=0\n" + stamp + "times frame=9 count=100 tenths_ms=" + (Array(repeating: "250", count: 97) + ["500", "500", "9999"]).joined(separator: ",")
        }.joined(separator: "\n") }
        func session(_ n: Int, _ start: Date = began) -> Session? { Session.read(played(n), start: start, heats: [.init(at: 5, celsius: 80, hot: false), .init(at: 15, celsius: 95.5, hot: true)], options: Options(), summary: "x", winmac: "0.1.23") }
        let one = session(6)!
        expect(one.fps == 35 && one.low == 20 && one.stutters == 12 && one.seconds == 30.5 && one.speeds.count == 6, "a session is read from the log")
        expect(one.hottest == 95.5 && one.hotShare == 0.5 && session(5) == nil, "with its heat, and very short ones are left out")
        let past = top.appendingPathComponent("sessions")
        for i in 0..<Session.kept + 2 { try session(6, began.addingTimeInterval(Double(i) * 100))!.save(in: past) }
        let had = Session.all(in: past)
        expect(had.count == Session.kept && had[0].start == began.addingTimeInterval(Double(Session.kept + 1) * 100) && had[0].speeds == session(6, had[0].start)!.speeds, "the newest 50 are kept")
        expect(Sensors.chip("PMU tdie1") && !Sensors.chip("gas gauge battery") && !Sensors.chip("PMU tcal") && !Sensors.sensible(-9201), "only real chip temperatures count")
        let began2 = Date(), celsius = Sensors.hottest(), first = Date().timeIntervalSince(began2), again = Date(); _ = Sensors.hottest()
        print("info  the chip has \(celsius.map { String(format: "%.1f °C", $0) } ?? "no readable sensors"), first look \(Int(first * 1000)) ms, then \(Int(Date().timeIntervalSince(again) * 1000)) ms")
        // The player's last log, only read.
        if FileManager.default.fileExists(atPath: Paths.log.path) {
            let lines = Model.shell("/usr/bin/grep", ["-aE", "metal frame (summary|times)", Paths.log.path]).output, from = Date()
            let real = Session.read(lines, start: from, heats: [], options: Options(), summary: "", winmac: nil)
            print("info  the last log gives \(real.map { String(format: "%.1f fps, 1%% low %.1f, %d stutters", $0.fps, $0.low ?? 0, $0.stutters) } ?? "no session") from \(lines.utf8.count / 1000) kB in \(Int(Date().timeIntervalSince(from) * 1000)) ms")
        }
    }

    static func keys() throws {
        let standards = "sprint = SPACE\nconfirm = ENTER\njump = B\ncrouch = SHIFT\nreload = CTRL\ncancel = BACKSPACE\ncover = Q, MOUSE5\nspin = V\nview = M\nmelee = none\nhandbrake = SPACE\n\npad_a = A\n"
        let file = "; mine\r\nsensitivity = 2\r\njump = X ; note\r\n; cover = Q\r\nfuture = 1\r\n"
        var map = KeyFile(text: file, standards: standards)
        expect(map.actions.count == 11 && map.keys("jump") == ["X"] && map.own("cover") == nil && map.keys("melee") == [], "keys are read over the standard ones")
        map.set("cover", ["MOUSE5"]); map.set("melee", []); map.set("spin", [])
        expect(map.text == file + "cover = MOUSE5\r\nspin = NONE\r\n", "only changed keys are written, and the rest of the file stays")
        map.set("jump", ["B"]); map.set("cover", nil)
        expect(map.text.contains("; jump = X ; note") && map.keys("jump") == ["B"] && map.keys("cover") == ["Q", "MOUSE5"], "standard keys comment the line out")
        map.reset()
        expect(!map.changed && map.text.contains("future = 1"), "a reset keeps lines VIceMac doesn't know")
        var fresh = KeyFile(text: "", standards: standards)
        expect(fresh.clashes("sprint").isEmpty, "jump and handbrake may share a key")
        fresh.set("jump", ["LSHIFT"])
        expect(fresh.clashes("jump").map(\.with) == ["crouch"], "a key with two jobs is noticed, left Shift too")
        expect(KeyFile(text: fresh.text, standards: standards) == fresh && KeyFile.list("typo") == nil, "a new file reads back, and unknown keys are ignored")

        let vodka = "# note\nAutoPadLayout = 1\nAimSensitivity = 0.003\nInvertY = 1\nA = Shift, Enter\nB = R, Backspace\nX = Space, X\nLS = Ctrl\nView = V\nRB = none\nQuickThrow = G\nHandbrake = WheelUp\nMoveUp = W\n"
        let come = KeyImport(vodka, into: KeyFile(text: "", standards: standards))!
        var to = KeyFile(text: "", standards: standards); come.apply(to: &to)
        expect(to.keys("crouch") == ["SHIFT"] && to.keys("sprint") == ["SPACE", "X"] && to.keys("reload") == ["CTRL"] && to.keys("jump") == ["R"], "VODKA's run, jump, crouch and melee land on the right buttons")
        expect(to.keys("cover") == ["Q", "MOUSE5"] && to.number(KeyFile.options[0]) == 2 && to.number(KeyFile.options[2]) == 1, "its unset keys and its options come over")
        expect(come.left == ["Handbrake: WHEELUP", "Quick throw: G"] && to.clashes("view").map(\.with) == ["spin"], "what has no place is reported")
        expect(KeyImport("[section]\na = 1\n", into: to) == nil, "another .ini is not taken for one")
        if let real = KeyFile.load() {
            expect(KeyFile.names.isSuperset(of: real.actions.flatMap(\.standard)) && real.names(in: .other).isEmpty, "WinMac's \(real.actions.count) actions all have a name and a group")
            var clean = real; clean.reset()
            expect(clean.actions.allSatisfy { clean.clashes($0.name).isEmpty }, "WinMac's standard keys show no clashes")
        } else { print("skip  WinMac's standard keys: no WinMac at \(Paths.winmac.path)") }
    }

    static func saves(_ top: URL) throws {
        let fm = FileManager.default, from = top.appendingPathComponent("vodka"), to = top.appendingPathComponent("Saves"), service = "00000000-0000-0000-0000-0000abcdef12"
        func slot(_ root: URL, _ service: String, _ text: String) throws {
            let v = root.appendingPathComponent("data/0009000000000001/\(service)/Player~333dc56ddffd8ea0/v4")
            try fm.createDirectory(at: v, withIntermediateDirectories: true)
            for f in ["manifest", "0"] { try Data(text.utf8).write(to: v.appendingPathComponent(f)) }
        }
        let game = top.appendingPathComponent("game"); try fm.createDirectory(at: game, withIntermediateDirectories: true)
        try Data("<Game><TitleId>ABCDEF12</TitleId></Game>".utf8).write(to: game.appendingPathComponent("MicrosoftGame.Config"))
        expect(SaveImport.titleID(game: game.path) == "ABCDEF12" && SaveImport.titleID(game: top.path) == nil, "the game's id is read")
        let placed = to.appendingPathComponent("ABCDEF12/saves/0009000000000001/\(service)/Player~333dc56ddffd8ea0/v4/0")
        try slot(from, service, "one")
        try SaveImport.find(in: from, title: "ABCDEF12").install(title: "ABCDEF12", saves: to)
        expect(try String(contentsOf: placed, encoding: .utf8) == "one", "a save goes where WinMac looks")
        try slot(from, service, "two")
        let zip = top.appendingPathComponent("save.7z")
        expect(Model.shell("/usr/bin/tar", ["-a", "-cf", zip.path, "-C", from.path, "data"]).status == 0, "a test .7z is made")
        let packed = try SaveImport.find(in: zip, title: "ABCDEF12")
        try packed.install(title: "ABCDEF12", saves: to); packed.cleanUp()
        expect(try String(contentsOf: placed, encoding: .utf8) == "two" && !fm.fileExists(atPath: packed.work!.path), "a .7z replaces it and leaves nothing behind")
        expect(try fm.contentsOfDirectory(atPath: to.path) == ["ABCDEF12"], "no half-made copy stays")
        func refused(_ work: () throws -> Void) -> Bool { do { try work(); return false } catch { return true } }
        expect(refused { _ = try SaveImport.find(in: from, title: "11111111") } && refused { _ = try SaveImport.find(in: game, title: "ABCDEF12") }, "other games and empty folders are refused")
        expect(refused { try SaveImport.find(in: to, title: "ABCDEF12").install(title: "ABCDEF12", saves: to) }, "the save in use can't replace itself")
        try fm.createSymbolicLink(at: from.appendingPathComponent("data/0009000000000001/\(service)/link"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        expect(refused { _ = try SaveImport.find(in: from, title: "ABCDEF12") }, "a save with links in it is refused")
    }

    static func mods(_ top: URL) throws {
        let fm = FileManager.default, from = top.appendingPathComponent("from"), to = top.appendingPathComponent("mods")
        func put(_ path: String, _ text: String) throws {
            let url = from.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(text.utf8).write(to: url)
        }
        func text(_ path: String) -> String? { try? String(contentsOf: to.appendingPathComponent(path), encoding: .utf8) }
        func refused(_ path: String) -> Bool { do { _ = try Mod.add(from.appendingPathComponent(path), to: to); return false } catch { return true } }
        try put("hook/install.bat", "x"); try put("hook/bin/ViceHook.dll", "MZ1"); try put("hook/bin/Menu.asi", "MZ1"); try put("hook/bin/Menu.ini", "new"); try put("hook/bin/scripts/a/main.lua", "x")
        let zip = from.appendingPathComponent("hook.zip")
        expect(Model.shell("/usr/bin/ditto", ["-c", "-k", from.appendingPathComponent("hook").path, zip.path]).status == 0, "a test zip is made")
        expect(try Mod.add(zip, to: to) == ["Menu.asi", "ViceHook.dll"], "a .zip's plugins are found and added")
        expect(Mod.list(to).map(\.name) == ["Menu.asi", "ViceHook.dll", "a"] && text("install.bat") == nil, "plugins and scripts are listed, installers left behind")
        try Data("mine".utf8).write(to: to.appendingPathComponent("Menu.ini"))
        try Mod.list(to)[0].turn(on: false)
        expect(Mod.list(to)[0].on == false && text("Menu.asi") == nil, "a mod turned off is no longer loaded")
        try put("hook/bin/Menu.asi", "MZ2"); _ = try Mod.add(from.appendingPathComponent("hook"), to: to)
        expect(text("Menu.asi.off") == "MZ2" && text("Menu.asi") == nil && text("Menu.ini") == "mine", "updating keeps it off and keeps its settings")
        try Mod.list(to)[0].turn(on: true)
        expect(text("Menu.asi") == "MZ2", "and it can be turned on again")
        try put("lua/main.lua", "x"); expect(try Mod.add(from.appendingPathComponent("lua"), to: to) == ["lua"] && text("scripts/lua/main.lua") == "x", "a Lua mod goes to scripts")
        try put("rpf/x.asi", "MZ"); try put("rpf/data/a.rpf", "x"); try put("fake.asi", "#!"); try put("none/a.txt", "x")
        expect(refused("rpf") && refused("fake.asi") && refused("none") && text("x.asi") == nil && text("fake.asi") == nil, "game file mods, fakes and empty folders are refused")
        try fm.createSymbolicLink(at: from.appendingPathComponent("hook/bin/link.ini"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        _ = try Mod.add(from.appendingPathComponent("hook"), to: to)
        expect(!fm.fileExists(atPath: to.appendingPathComponent("link.ini").path), "links are not followed")
        let log = "mod            loaded Z:\\m\\ViceHook.dll\nWARN mods: LoadLibraryW failed path=Z:\\m\\Menu.asi code=126\n"
        let list = Mod.list(to)
        expect(list[1].result(in: log) == .loaded && list[0].result(in: log) == .failed("It needs another file that isn’t here.") && list[0].result(in: "") == nil, "the log says which mods loaded")
        var o = Options(); expect(o.switches(fsrInstalled: false)["WINMAC_MODS_DIR"] == nil, "mods start off")
        o.useMods = true; expect(o.switches(fsrInstalled: false)["WINMAC_MODS_DIR"]?.hasPrefix("Z:\\") == true, "and reach WinMac as a Windows path")

        func app(_ tag: String, _ file: String = "VIceMac.zip") -> AppRelease { AppRelease(tag_name: tag, body: nil, assets: [.init(name: file, digest: nil)]) }
        expect(app("v1.1").isUpdate(for: "1.0") && app("v1.10").isUpdate(for: "1.9") && app("v1.1.1").isUpdate(for: "1.1"), "a newer VIceMac is an update")
        expect(!app("v1.1").isUpdate(for: "1.1") && !app("v1.0").isUpdate(for: "1.1") && !app("v2.0", "x.zip").isUpdate(for: "1.1") && !app("v2/../x").isUpdate(for: "1.1"), "the same, an older, an empty or an odd one is not")

        var capped = Options(); capped.frameLimit = 60
        expect(capped.switches(fsrInstalled: false)["WINMAC_FRAME_RATE"] == "60" && Options().switches(fsrInstalled: false)["WINMAC_FRAME_RATE"] == nil, "a higher frame rate limit reaches the game, and 30 leaves it alone")

        let menu = "[picture]\n; frame_rate = 90\nframe_rate = 30 ; note\nhdr = on\n"
        expect(MenuChoice.read(menu)["frame_rate"] == "30" && MenuChoice.read("frame_rate = default\n").isEmpty, "choices saved in the game’s F10 menu are found")
        expect(MenuChoice.clear(["frame_rate"], in: menu) == "[picture]\n; frame_rate = 90\nframe_rate = default ; note\nhdr = on\n", "taking one out leaves the rest alone")
        var sender = Options(); sender.frameLimit = 60
        func beaten(_ saved: [String: String]) -> [String] { MenuChoice.wins(saved, over: sender.switches(fsrInstalled: false)).map(\.id) }
        expect(beaten(["frame_rate": "30", "hdr": "on", "vignette": "off"]) == ["frame_rate", "hdr"], "the ones that beat this app are named")
        expect(beaten(["frame_rate": "60", "detail_distance": "0.7", "frame_counter": "on", "hdr": "off", "hdr_shadows": "2"]).isEmpty, "equal ones, and HDR details without HDR, are not")
        // The screen example, and the tips on the Play page
        var shape = Options(); shape.resolution = .p1080; shape.fillScreen = false; shape.sharpness = .fast
        expect(shape.sizes.finished == CGSize(width: 1920, height: 1080) && shape.sizes.drawn == CGSize(width: 960, height: 540), "the example shows the sizes")
        shape.extra = ["WINMAC_OUTPUT": "2560x1440", "WINMAC_UPSCALER_MODE": "55%"]
        expect(shape.sizes.finished.width == 2560 && shape.sizes.drawn.height == 792, "with the Advanced switches")
        shape.extra = ["WINMAC_OUTPUT": "0xq", "WINMAC_UPSCALER_MODE": "?"]
        expect(shape.sizes.finished.width == 1920 && shape.sizes.drawn.width == 960, "and without the ones that make no sense")
        let panel = CGSize(width: 3456, height: 2234)
        expect(Options.bars(CGSize(width: 1920, height: 1080), on: panel) != nil && Options.bars(CGSize(width: 2304, height: 1440), on: panel) == nil, "black bars are foreseen")
        var plain = Options(); plain.hdr = false; plain.frameGeneration = true
        func tip(_ o: Options, menu: [String: String] = [:], _ chip: String = "Apple M5 Pro", bright: Bool = true) -> Bool { HDRTip.fits(o, menu: menu, generation: Lighting.generation(chip), brightScreen: bright) }
        var lit = plain; lit.hdr = true
        expect(tip(plain) && !tip(lit) && !tip(plain, menu: ["hdr": "off"]) && !tip(plain, "Apple M4 Max") && !tip(plain, bright: false), "HDR is suggested only where it helps")
        lit.hdrWhite = 300; lit.hdrShadows = 2; lit.traffic = 0.25
        let bright = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(lit)).switches(fsrInstalled: false)
        expect(bright["WINMAC_HDR_SCENE_WHITE"] == "300" && bright["WINMAC_HDR_SHADOWS"] == "2.0" && bright["WINMAC_TRAFFIC_DENSITY"] == "0.25" && bright["WINMAC_CROWD_DENSITY"] == nil, "HDR and street settings are kept and sent")
        let near = Neighbour.large([(1, "Big", "/A/Big.app"), (2, "Small", "/A/Small.app")], ps: " 700000 /A/Big.app/Contents/MacOS/Big\n900000 /A/Big.app/Contents/Frameworks/x y/Helper\n 9000 /A/Small.app/Contents/MacOS/Small\n9999999 /usr/bin/other\n")
        expect(near.map(\.name) == ["Big"] && near[0].bytes == 1_600_000 * 1024 && Neighbour.crowded(near, memoryGB: 8) && !Neighbour.crowded(near, memoryGB: 48), "an app counts with its helpers, and only when it matters")

        expect(Options().frameGeneration && Preset.balanced.applied(to: Options()).same(as: Options()) && !Preset.battery.applied(to: Options()).frameGeneration, "frame generation starts on, and off on battery")
        var off = Options(); off.frameGeneration = false
        expect(try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(off)) == off, "someone who turned it off keeps it off")

        // The Enhanced page
        let normal = Options().switches(fsrInstalled: false)
        expect(normal["WINMAC_FIRST_PERSON"] == "0" && normal["WINMAC_RAIN_FIX"] == nil && normal["WINMAC_SKIP_MOVIES"] == nil && normal["WINMAC_SKIP_INTRO"] == nil && normal["WINMAC_FIRST_PERSON_FOV"] == nil, "the extras start off")
        var extras = Options(); extras.firstPerson = true; extras.firstPersonFOV = 100; extras.rainFix = true; extras.skipIntro = true; extras.darkEdges = false; extras.aimVignette = false
        extras = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(extras))
        let on = extras.switches(fsrInstalled: false)
        expect(["WINMAC_FIRST_PERSON": "1", "WINMAC_FIRST_PERSON_FOV": "100", "WINMAC_RAIN_FIX": "1", "WINMAC_RAIN_LAYER": "1", "WINMAC_SKIP_MOVIES": "all", "WINMAC_SKIP_INTRO": "1", "WINMAC_DARK_EDGES": "0", "WINMAC_AIM_VIGNETTE": "0"].allSatisfy { on[$0] == $1 }, "they are saved and reach the game")
        func sent(_ w: World) throws -> NSDictionary { try JSONSerialization.jsonObject(with: w.message) as! NSDictionary }
        expect(try sent(World()) == ["look": [:], "steady": false], "a normal world asks for nothing")
        expect(try sent(World(weather: "am_rain", hour: 99, look: .noir, strength: 0.5, steady: true)) == ["steady": true, "weather": "am_rain", "hour": 23, "look": ["postfx_color_grading_enabled": 1, "postfx_color_grading_global_saturation_a": 0.5, "postfx_color_grading_global_contrast_a": 1.05]], "half a look is half way to normal")
        let mods = FileManager.default.temporaryDirectory.appendingPathComponent("vicemac-world-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: mods) }
        let hook = mods.appendingPathComponent("hook"), dir = mods.appendingPathComponent("mods")
        try FileManager.default.createDirectory(at: hook.appendingPathComponent("bin"), withIntermediateDirectories: true)
        for f in ["ViceHook.dll", "ViceLua.asi", "ViceMenu.asi"] { try Data("MZ".utf8).write(to: hook.appendingPathComponent("bin/\(f)")) }
        let zipped = mods.appendingPathComponent("hook.zip")
        expect(Model.shell("/usr/bin/ditto", ["-c", "-k", hook.path, zipped.path]).status == 0, "zipped a hook")
        expect({ do { try WorldMod.add(zipped, to: dir); return false } catch { return !WorldMod.hooked(dir) } }(), "a hook that isn't the tested one is refused")
        let sum = SHA256.hash(data: try Data(contentsOf: zipped)).map { String(format: "%02x", $0) }.joined()
        try WorldMod.add(zipped, to: dir, sum: sum)
        expect(WorldMod.hooked(dir) && !WorldMod.ready(dir) && Mod.list(dir).count == 2, "the hook comes without its menu")
        try Data("mine".utf8).write(to: dir.appendingPathComponent("ViceHook.ini"))
        try WorldMod.place(World(hour: 5), in: dir)
        try Data().write(to: WorldMod.script(dir).appendingPathComponent("connected.txt"))
        expect(WorldMod.ready(dir) && WorldMod.connected(dir) && (try? String(contentsOf: dir.appendingPathComponent("ViceHook.ini"), encoding: .utf8)) == "mine", "the mod is placed, and the player's hook settings stay")
        try WorldMod.place(World(), in: dir)
        expect(!WorldMod.connected(dir), "a new start isn't connected yet")
        try Mod.list(dir).first { $0.name == "ViceHook.dll" }!.turn(on: false)
        expect(!WorldMod.ready(dir), "a hook that is off doesn't count")

        // Profiles
        var mine = Options(); mine.game = "/mine"; mine.vibration = false; mine.hdr = true; mine.lampFix = true; mine.extra = ["WINMAC_A": "1"]
        let smooth = Preset.smooth.applied(to: mine)
        expect(smooth.frameLimit == 60 && smooth.game == "/mine" && !smooth.vibration && smooth.hdr && smooth.lampFix && smooth.extra == mine.extra, "a preset changes the picture and leaves the rest")
        expect(Preset.best.applied(to: mine, memoryGB: 48).console == .seriesX && Preset.best.applied(to: mine, memoryGB: 24).console == .seriesS, "Best looking fits the Mac's memory")
        expect(Options().same(as: Preset.balanced.applied(to: Options())), "a fresh start is Balanced")
        expect(Set(Preset.allCases.map { $0.applied(to: mine).switches(fsrInstalled: true) }).count == 4, "the presets differ")
        func light(_ chip: String, _ gb: Int) -> Lighting { Preset.balanced.applied(to: mine, memoryGB: gb, chip: chip).lighting }
        expect(["Apple M1", "Apple M2 Ultra", "Apple M3 Pro", "Apple M4 Max", "", "VirtualApple"].allSatisfy { light($0, 64) == .fill } && light("Apple M5", 16) == .fill, "M1 to M4, 16 GB and unknown Macs start without ray tracing")
        expect(light("Apple M5", 24) == .rays && light("Apple M10 Pro", 48) == .rays, "newer ones with more memory start with it")
        expect(Preset.best.applied(to: mine, memoryGB: 16, chip: "Apple M1").lighting == .rays, "Best looking always has it")
        var chosen = Options(); chosen.lighting = .rays
        expect(try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(chosen)).lighting == .rays, "a saved choice stays")
        let kept = try JSONDecoder().decode([Profile].self, from: JSONEncoder().encode([Profile(name: "A", options: smooth)]))[0]
        var other = Options(); other.game = "/other"; other.useMods = true
        let used = kept.applied(to: other)
        expect(used.frameLimit == 60 && used.extra == mine.extra && used.game == "/other" && used.useMods && used.vibration, "an own profile brings its picture and advanced settings only")

        // The game's folder
        let sizes = GameCheck.known.first!
        func judge(_ change: [String: Int64?]) -> GameCheck { GameCheck.judge { n in change[n] ?? (n == GameCheck.program ? sizes.key : sizes.value[n]) } }
        expect(judge([:]) == .complete && Set(sizes.value.keys) == Set(GameCheck.archives), "a whole copy is complete")
        expect(judge([GameCheck.program: nil]) == .missing, "no program, no game")
        expect(judge(["levels.rpf": 40_000_000_000]).warning?.contains("levels.rpf has 40") == true, "a half-copied file is noticed")
        expect(judge(["audio.rpf": nil]) == .incomplete(["audio.rpf is missing"]) && judge(["data.rpf": 999_999_999]) == .complete, "a missing one too, but a bigger one is fine")
        expect(judge([GameCheck.program: 5, "levels.rpf": 9]) == .complete, "another version's sizes aren't guessed")

        // Why the game closed
        func why(_ log: String, _ change: (inout CrashHelp.Run) -> Void = { _ in }) -> CrashHelp { var r = CrashHelp.Run(); r.log = log; r.free = 50_000_000_000; r.macOS = 27; change(&r); return CrashHelp.read(r) }
        expect(why("WinMac: the host allocator refused 9 bytes of APU heap memory.").title.contains("memory"), "out of memory")
        let full = why("commit limit reached") { $0.options.memorySaver = false; $0.memoryGB = 16 }
        var eased = Options(); eased.memorySaver = false; full.tips.forEach { $0.change?(&eased) }
        expect(eased.memorySaver && !eased.fillScreen, "out of memory offers the memory settings and the smaller shape")
        expect(!why("commit limit reached") { $0.options.fillScreen = false; $0.memoryGB = 16 }.tips.contains { $0.text.contains("Fill the") || $0.text.contains("16 GB Macs") }, "but not when both are set already")
        expect(why("a\nwinmac_metal: mtl4 halting further submissions after x (code=1 iogpu=3)") { $0.fsr = true }.tips.contains { $0.text.contains("FSR 4") }, "a stuck graphics chip suggests FSR 4 off")
        expect(why("2026 \u{1B}[31mERROR\u{1B}[0m host GPU hang: the submission waited on").details == "2026 ERROR host GPU hang: the submission waited on", "details are the error, without colours")
        let blamed = why("mod  loaded Z:\\m\\Menu.asi\nWinMac: unhandled 0xc0000005 at Menu.asi+0x12") { $0.options.useMods = true; $0.mods = ["Hook.dll", "Menu.asi"] }
        expect(blamed.why.contains("Menu.asi"), "a crash inside a mod names it")
        expect(!why("mod  loaded Z:\\m\\Menu.asi") { $0.options.useMods = true; $0.mods = ["Menu.asi"] }.title.contains("mod"), "a mod that only loaded isn't blamed")
        expect(why("x") { $0.game = .incomplete(["a.rpf is missing"]) }.title.contains("isn’t complete") && why("x") { $0.free = 1 }.title.contains("storage"), "files and space come first")
        expect(why("0xc0000094") { $0.macOS = 26 }.title.contains("macOS 26") && !why("0xc0000094").title.contains("macOS 26"), "macOS 26's own problem stays there")
        expect(why("x containers (100%)").title.contains("preparing"), "closing after new graphics is explained")
        var paused = Options(); paused.extra = ["WINMAC_A": "1"]; paused.useExtra = false
        expect(!why("host GPU hang") { $0.options = paused }.tips.contains { $0.text.contains("older graphics") }, "paused switches aren't turned back on")
        let old = "unix time 100, process 1\nWinMac: old\n\nunix time 900, process 2\nWinMac: new\n"
        expect(CrashHelp.records(old, since: Date(timeIntervalSince1970: 500)).contains("new") && !CrashHelp.records(old, since: Date(timeIntervalSince1970: 500)).contains("old"), "older crashes don't count")

        // Switch 2 Pro Controller
        var raw = [UInt8](repeating: 0, count: 0x3C)
        raw[4] = 0x04 | 0x80; raw[5] = 0x02; raw[6] = 0x02; raw[7] = 0x02  // B, ZR, plus, d-pad up, GL
        func put(_ at: Int, _ v: Int16) { raw[at] = UInt8(truncatingIfNeeded: v); raw[at + 1] = UInt8(truncatingIfNeeded: v >> 8) }
        raw.replaceSubrange(10..<13, with: [0x00, 0x08, 0x80]); raw.replaceSubrange(13..<16, with: [0xFF, 0x0F, 0x00])  // left in the middle, right far right and down
        put(0x34, 4096); put(0x3A, 1638)  // lying flat, turning left at 100 degrees a second
        let r = PadReading(raw)!
        expect(r.buttons == 0x1000 | 0x10 | 0x1 && r.zr && !r.zl && r.backLeft && !r.backRight, "buttons are where the game expects them")
        expect(r.sticks == [2048, 2048, 4095, 0] && abs(r.turn!.y - 100) < 0.1 && abs(r.up!.y - 1) < 0.01, "sticks and motion are read")
        expect(PadReading([1, 2, 3]) == nil && PadReading([UInt8](repeating: 0, count: 0x3C))?.turn == nil, "a short or empty report is no motion")
        expect(StickRange([UInt8](repeating: 0xFF, count: 9)) == nil, "a blank stick measurement is ignored")
        let sent12 = [UInt8](PadFile.gamepad(r, left: StickRange(), right: StickRange(), PadSettings()))
        expect(sent12 == [0x51, 0x10, 0, 255, 0, 0, 0, 0, 0xFF, 0x7F, 0x01, 0x80], "the game gets XInput's twelve bytes")
        expect(SwitchLink.recognise(Data([0x53, 5, 1, 0, 3, 0x7E, 5, 0x69, 0x20, 0, 1, 0x81, 0, 0, 0, 0, 0, 0])) == (true, false) && SwitchLink.recognise(Data([0x53, 5, 1, 0, 3, 0x7E, 5, 0x69, 0x20, 0, 1, 0x81, 9, 0, 0, 0, 0, 0])) == (true, true) && !SwitchLink.recognise(Data([0x4C, 0, 0x69, 0x20, 0])).ours, "the controller is told from others, and from one calling its console")
        func turned(_ turn: SIMD3<Double>, _ up: SIMD3<Double>, drift: Double = 0, flip: Bool = false) -> GyroAim {
            var a = GyroAim(); var t = 0.0
            for _ in 0..<400 { t += 0.008; a.add(turn: SIMD3(repeating: drift), up: up, at: t, speed: 2, flip: flip) }
            let y = a.yaw, p = a.pitch
            for _ in 0..<125 { t += 0.008; a.add(turn: turn + SIMD3(repeating: drift), up: up, at: t, speed: 2, flip: flip) }
            for _ in 0..<125 { t += 0.008; a.add(turn: SIMD3(repeating: drift), up: up, at: t, speed: 2, flip: flip) }
            expect(abs(y) < 5 && abs(p) < 5, "lying still doesn't move the view")
            return a
        }
        expect(abs(turned(SIMD3(0, 20, 0), SIMD3(0, 1, 0)).yaw - 40) < 0.5, "turning left turns the view left")
        expect(abs(turned(SIMD3(0, 0, 20), SIMD3(0, 0, 1)).yaw - 40) < 0.5, "also with the controller held upright")
        expect(abs(turned(SIMD3(10, 0, 0), SIMD3(0, 1, 0), flip: true).pitch + 20) < 0.5, "up and down can be flipped")
        let flat = SwitchLink.axes(GCRotationRate(x: 1, y: 0, z: 2), GCAcceleration(x: 0, y: 0, z: -1))
        expect(flat.up == SIMD3(0, 1, 0) && abs(flat.turn.x - 57.3) < 0.1 && abs(flat.turn.y - 114.6) < 0.1, "an ordinary controller's motion is turned the same way")
        // Two reports of a real one lying flat. The second repeats two moments of the first.
        let bytes = { (t: String) in t.split(separator: " ").map { UInt8($0, radix: 16)! } }
        let first = bytes("30 68 40 00 00 80 00 f8 7f 00 08 80 0b 2a fe 39 00 e9 0f 04 00 14 00 ee ff 14 fe 29 00 ea 0f 05 00 11 00 ef ff 42 fe 40 00 f7 0f 04 00 10 00 f0 ff")
        let second = bytes("30 6a 40 00 00 00 00 f8 7f 00 08 80 0b 3e fe 45 00 e8 0f 06 00 11 00 f0 ff 2a fe 39 00 e9 0f 04 00 14 00 ee ff 14 fe 29 00 ea 0f 05 00 11 00 ef ff")
        let one = SwitchLink.pro(first, after: [])!, two = SwitchLink.pro(second, after: Array(first[13..<25]))!
        expect(abs(one.up.y - 0.996) < 0.01 && abs(one.up.z - 0.113) < 0.01 && abs(one.turn.y + 1.19) < 0.02, "a Switch Pro's own report is read, all three moments")
        expect(abs(two.turn.x + 17 * 0.07) < 0.001 && abs(two.turn.z + 6 * 0.07) < 0.001, "a moment that was there before doesn't count twice")
        expect(SwitchLink.pro([0x30] + [UInt8](repeating: 0, count: 48), after: []) == nil, "a sensor that is off is no motion")
        var steering = first; steering[10] = 0x0C; steering[11] = 0x80  // right stick far to the right
        expect(!SwitchLink.pushed(SwitchLink.rightStick(first)) && SwitchLink.pushed(SwitchLink.rightStick(steering)) && SwitchLink.rightStick(steering).x > 0.5, "a pushed right stick is seen, so it can go before the gyro")
        expect(PadSettings().gyro == .off && SwitchLink.aimLine(GyroAim(), .off, zl: true).range(of: Data("no".utf8)) != nil, "the gyro is off until it is tried")
        func swing(_ size: Double) -> Double {  // how far the view swings while the hand trembles five times a second
            var a = GyroAim(), low = 0.0, high = 0.0
            for i in 0..<400 { let t = Double(i) * 0.015; a.add(turn: SIMD3(0, size * cos(t * 10 * .pi), 0), up: SIMD3(0, 1, 0), at: t, speed: 1, flip: false); if i > 200 { low = min(low, a.yaw); high = max(high, a.yaw) } }
            return (high - low) / (size / (10 * .pi) * 2)
        }
        expect(swing(5) < 0.35 && swing(80) > 0.85, "a trembling hand hardly moves the view, a quick one does")
        var moving = GyroAim()
        for i in 0..<100 { moving.add(turn: SIMD3(0, 20, 0), up: SIMD3(0, 1, 0), at: Double(i) * 0.015, speed: 1, flip: false) }
        let end = 99 * 0.015
        expect(abs(moving.now(end + 0.01).yaw - moving.yaw - 0.2) < 0.001 && moving.now(end + 5).yaw - moving.yaw < 0.41, "the view goes on evenly between two readings, and stops when they do")
        var still = GyroAim(), t = 0.0
        for _ in 0..<600 { t += 0.008; still.add(turn: SIMD3(2, 2, 2), up: SIMD3(0, 1, 0), at: t, speed: 1, flip: false) }
        let before = still.yaw
        for _ in 0..<600 { t += 0.008; still.add(turn: SIMD3(2, 2, 2), up: SIMD3(0, 1, 0), at: t, speed: 1, flip: false) }
        expect(abs(still.yaw - before) < 0.01, "drift is found and taken out")
        expect(SwitchLink.aimLine(still, .aiming, zl: true).count == 48 && SwitchLink.aimLine(still, .always, zl: false).count == 48 && String(decoding: SwitchLink.aimLine(GyroAim(), .aiming, zl: false), as: UTF8.self).hasPrefix("0.000 0.000 no "), "the aim file never changes its length, and waits for ZL")
        expect([UInt8](PadRumble.report(low: 0, high: 0, count: 1))[1..<7].elementsEqual([0x51, 0x87, 0x01, 0x20, 0x11, 0]) && PadRumble.report(low: 9, high: 9, count: 0).count == 42, "rumble is packed as SDL does it")
        let pads = FileManager.default.temporaryDirectory.appendingPathComponent("vicemac-pads-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: pads) }
        try PadFile.place(in: pads)
        let ours = PadFile(in: pads)!
        ours.write(connected: true, Data(sent12))
        let seen = [UInt8](try Data(contentsOf: pads.appendingPathComponent(PadFile.name)))
        expect(Array(seen[0..<4]) == Array("VPD1".utf8) && seen[8] == 1 && Array(seen[12..<24]) == sent12, "the plugin finds it in the shared file")
        expect((try? Data(contentsOf: pads.appendingPathComponent(PadFile.plugin)))?.prefix(2) == Data("MZ".utf8) && Mod.list(pads).map(\.name) == [PadFile.plugin], "the plugin is put in place")
        expect(SHA256.hash(data: try Data(contentsOf: URL(fileURLWithPath: "Plugin/pad.c"))).map { String(format: "%02x", $0) }.joined() == PadPlugin.source, "the built plugin is from the current pad.c")

        // What came with WinMac 0.1.23
        func m5(_ o: Options, _ chip: String = "Apple M5 Pro", fsr: Bool = false) -> [String: String] { o.switches(fsrInstalled: fsr, chip: chip) }
        var new = Options(); new.steadyRate = 80; new.antiLag = false; new.calmMotion = true; new.redstone = true; new.arm64 = false
        new = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(new))
        expect(m5(new)["WINMAC_METALFX_FG_TARGET"] == "80" && m5(new)["WINMAC_ANTI_LAG"] == "0" && m5(new)["WINMAC_REDSTONE_FG"] == "1" && !new.arm64, "the steady rate, anti-lag, Redstone and the Wine are kept and sent")
        expect(m5(new)["WINMAC_METALFX_FAST"] == "1" && m5(new, fsr: true)["WINMAC_METALFX_FAST"] == nil, "calmer motion is left out with FSR 4")
        expect(m5(new, "Apple M4 Max")["WINMAC_METALFX_FG_TARGET"] == nil && m5(new, "Apple M4 Max")["WINMAC_METALFX_FAST"] == nil, "M1 to M4 don’t get what was made for M5")
        new.frameGeneration = false
        expect(m5(new)["WINMAC_METALFX_FG_TARGET"] == "0" && m5(new)["WINMAC_REDSTONE_FG"] == nil, "nothing of it without frame generation")
        expect(Preset.balanced.applied(to: new, chip: "Apple M5").steadyRate == 60 && Preset.balanced.applied(to: new, chip: "Apple M3").steadyRate == 0, "the profiles hold 60 on M5 only")
        let earlier = try JSONDecoder().decode(Options.self, from: Data(#"{"revision":2}"#.utf8))
        expect(earlier.steadyRate == 0 && earlier.antiLag && !earlier.redstone && earlier.arm64, "saved settings from before don’t change by themselves")
        expect(Profile(name: "A", options: Options()).applied(to: new).arm64 == false, "profiles leave the Wine alone")
        expect(MenuChoice.wins(["anti_lag": "off"], over: Options().switches(fsrInstalled: false)).map(\.id) == ["anti_lag"], "anti-lag turned off in the game is named")
        let wm = top.appendingPathComponent("arm64"), wine = wm.appendingPathComponent("target/wine-arm64/bin/wine"), stamp = wm.appendingPathComponent("target/wine-arm64/winmac-arm64.json")
        func put(_ text: String, _ url: URL) throws { try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(text.utf8).write(to: url) }
        try put("", wm.appendingPathComponent("tools/macos/repro-native.sh")); try put("version = \"0.1.23\"\n", wm.appendingPathComponent("Cargo.toml"))
        expect(!ARM64.ready(in: wm), "no ARM64 Wine, no switch")
        try put("x", wine); try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wine.path)
        expect(ARM64.ready(in: wm), "one built from source counts")
        try put(#"{"version":"0.1.22"}"#, stamp); let stale = ARM64.ready(in: wm)
        try put(#"{"version":"0.1.23"}"#, stamp)
        expect(!stale && ARM64.ready(in: wm), "a ready-built one only for its own WinMac")
        let red = top.appendingPathComponent("redstone")
        try put(#"{"tested":{}}"#, red.appendingPathComponent("redstone.json")); let untested = Redstone.ready(in: red)
        try put(#"{"tested":{"ok":true}}"#, red.appendingPathComponent("redstone.json")); try put(#"{"tested":{"ok":false,"build":"26A1"}}"#, red.appendingPathComponent("neural/2304x1440/redstone.json"))
        expect(!untested && Redstone.ready(in: red) && Redstone.neural("2304x1440", in: red, build: "26A1") == false && Redstone.neural("1728x1080", in: red, build: "26A1") == nil, "Redstone counts once it passed its test")
        expect(Redstone.neural("2304x1440", in: red, build: "26A2") == nil && !Redstone.macOSBuild.isEmpty, "a macOS update asks for its Neural Engine part again")
        expect(Redstone.reason("x\nredstone: no space\ny") == "no space", "and its reason for stopping is shown")
        expect(why("x") { $0.arm64 = true }.tips.contains { $0.button == "Use Rosetta" } && !why("x").tips.contains { $0.button == "Use Rosetta" }, "after a crash without Rosetta, going back to it is offered")
        let timed = try JSONDecoder().decode(BenchRun.Result.self, from: Data(#"{"low1_fps":21.5,"windows":{"p99_ms_median":40}}"#.utf8))
        expect(BenchRun(url: top, result: timed).low == 21.5, "the real 1% low comes first")

        try sessions(top)

        // Prepared graphics
        let cache = fm.temporaryDirectory.appendingPathComponent("vicemac-cache-\(UUID().uuidString)"); defer { try? fm.removeItem(at: cache) }
        for (n, name) in ["metal/metal-cache-m4-v2-f1010-c1111111111111111-hd", "metal/metal-cache-m4-v2-f1010-c2222222222222222-h1", "metal/metal-cache-m4-v2-f1010-c2222222222222222-hd", "shaders/older", "shaders/old", "shaders/new", "pipelines"].enumerated() {
            let folder = cache.appendingPathComponent(name)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true); try Data("x".utf8).write(to: folder.appendingPathComponent("f"))
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(n) * 1000)], ofItemAtPath: folder.path)
        }
        try Storage.clear(everything: false, in: cache)
        expect(["metal/metal-cache-m4-v2-f1010-c2222222222222222-h1", "metal/metal-cache-m4-v2-f1010-c2222222222222222-hd", "shaders/new", "pipelines"].allSatisfy { fm.fileExists(atPath: cache.appendingPathComponent($0 + "/f").path) } && !["metal/metal-cache-m4-v2-f1010-c1111111111111111-hd", "shaders/old", "shaders/older"].contains { fm.fileExists(atPath: cache.appendingPathComponent($0).path) }, "only what older versions prepared is removed")
        try Storage.clear(everything: true, in: cache)
        expect(try fm.contentsOfDirectory(atPath: cache.path).isEmpty, "a fresh start leaves nothing prepared")

        // Benchmark
        let listed = try BenchScene.read(Data(#"{"scenes":[{"id":"rush-short","version":1,"name":"Rush","seconds":60,"bytes":9},{"id":"../x","version":1,"name":"Bad","seconds":60}]}"#.utf8))
        expect(listed.map(\.id) == ["rush-short"], "a route with an unsafe name is left out")
        let benches = FileManager.default.temporaryDirectory.appendingPathComponent("vicemac-bench-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: benches) }
        func bench(_ folder: String, _ fps: Double, scene: Int = 1, valid: Bool = true, minute: Int = 0) throws {
            let at = benches.appendingPathComponent("rush-short/runs/\(folder)")
            try FileManager.default.createDirectory(at: at, withIntermediateDirectories: true)
            try Data(#"{"name":"\#(folder)","utc":"2026-12-29T10:0\#(minute):00+00:00","valid":\#(valid),"comparable":\#(valid),"fps":\#(fps),"scene":{"id":"rush-short","version":\#(scene)},"windows":{"p99_ms_median":50.0,"hitches":2,"fps_min":25.5,"gpu_ms_mean":31.2},"app_version":"0.1.2\#(minute)","switches":{"RAYS":"1","WINMAC_UPSCALER_MODE":"\#(minute == 1 ? "50%" : "balanced")","WINMAC_PROMPTS":"\#(folder)"\#(minute == 1 ? ",\"WINMAC_NEW\":\"1\"" : "")},"series":[[5.0,29.5],[10.0,31]]}"#.utf8).write(to: at.appendingPathComponent("result.json"))
        }
        try bench("a", 30); try bench("b", 33, minute: 1); try bench("c", 31, minute: 2); try bench("d", 40, scene: 2, minute: 3); try bench("e", 40, valid: false, minute: 4)
        try FileManager.default.createDirectory(at: benches.appendingPathComponent("rush-short/runs/unfinished"), withIntermediateDirectories: true)
        let runs = BenchRun.all(in: benches), byName = Dictionary(uniqueKeysWithValues: runs.map { ($0.title, $0) })
        expect(runs.map(\.title) == ["e", "d", "c", "b", "a"], "finished runs are listed, newest first")
        expect(byName["a"]!.low == 20 && byName["a"]!.points.count == 2 && byName["e"]!.fps == nil, "a run gives its 1% low and graph, and a disturbed one no score")
        expect(BenchRun.compare(byName["a"]!, byName["b"]!) == "“b” is 3.0 fps faster, about 10%.", "the faster run is named")
        expect(BenchRun.compare(byName["a"]!, byName["c"]!).hasPrefix("Too close"), "a small gap isn’t called a difference")
        expect(BenchRun.compare(byName["a"]!, byName["d"]!).contains("different routes") && BenchRun.compare(byName["a"]!, byName["e"]!).contains("disturbed"), "other routes and disturbed runs aren’t compared")
        var tried = Options(); tried.resolution = .p1440; tried.sharpness = .fast; tried.fillScreen.toggle()
        BenchRun.keep(tried, output: "PHASE done\nResult saved: \(benches.path)/rush-short/runs/a/result.json\nDone")
        let again = BenchRun.all(in: benches)
        expect(again.last?.options == tried && again.first?.options == nil, "a run keeps the settings it was made with")
        let differ = BenchChange.between(byName["a"]!, byName["b"]!, knobs: [])!
        expect(differ.map(\.name) == ["WinMac", "Sharpness", "WINMAC_NEW"] && differ[1].a == "Balanced" && differ[1].b == "Faster" && differ[2].a == "Not set", "two runs name the settings they don’t share")
        expect(BenchChange.between(byName["a"]!, byName["a"]!, knobs: [])! == [] && byName["a"]!.result.windows?.fps_min == 25.5, "equal runs have no differences")
        expect(Activity.read("x: 26503 of 26503 containers (100%), 1 s\nx: 1893 of 25453 pipelines to make (7%), 3 s; 1893 resolved") == .preparing(7), "the second part of a full preparation is read")
        expect(Set(Model.below(10, [[10, 1], [11, 10], [12, 11], [13, 1], [14, 10]])) == [10, 11, 12, 14], "stopping reaches the scripts’ children and nothing else")
        var progress = BenchProgress(); progress.read("PHASE preparing\nPHASE loading\nPHASE measuring\nPROGRESS 15 60\n")
        expect(progress.part == 0.25 && progress.text == "Measuring, 15 of 60 seconds", "benchmark progress is read")
        var modded = Options(); modded.useMods = true
        let given = modded.benchmark(modded.switches(fsrInstalled: true))
        expect(given["WINMAC_MODS_DIR"] == nil && given["WINMAC_DATA_DIR"] == Paths.saves.path && given["WINMAC_OUTPUT"] != nil, "a benchmark keeps the settings and leaves mods out")
        // Another WinMac
        let forks = FileManager.default.temporaryDirectory.appendingPathComponent("vicemac-forks-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: forks) }
        func plant(_ path: String, _ text: String = "x") throws {
            let file = forks.appendingPathComponent(path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(text.utf8).write(to: file)
        }
        for name in ["Official", "My Fork+"] { try plant("\(name)/tools/macos/repro-native.sh"); try plant("\(name)/Cargo.toml", "version = \"0.1.21\"\n") }
        let usual = forks.appendingPathComponent("Official"), fork = forks.appendingPathComponent("My Fork+"), gone = forks.appendingPathComponent("Gone")
        func denied(_ url: URL) -> String { do { _ = try AddedWinMac.check(url, official: usual); return "" } catch { return error.localizedDescription } }
        expect(AddedWinMac.pick(env: nil, chosen: nil, official: usual) == usual && AddedWinMac.pick(env: nil, chosen: gone.path, official: usual) == usual, "without a chosen WinMac, or when it is gone, the official one runs")
        expect(AddedWinMac.pick(env: nil, chosen: fork.path, official: usual).path == fork.path && AddedWinMac.pick(env: "/test", chosen: fork.path, official: usual).path == "/test", "a chosen WinMac runs, and the test folder goes before it")
        expect(denied(usual).contains("official") && denied(gone).contains("no WinMac") && denied(fork).contains("no engine"), "the official folder, an empty one and one without an engine can't be added")
        try plant("My Fork+/target/wine-cx/bin/wine"); try plant("My Fork+/target/engine/engine.json", #"{"version":"0.1.20"}"#)
        expect(denied(fork).contains("no engine"), "an engine of another version doesn't count")
        try plant("My Fork+/target/engine/engine.json", #"{"version":"0.1.21"}"#)
        let link = forks.appendingPathComponent("link"); try fm.createSymbolicLink(at: link, withDestinationURL: fork)
        let found = try AddedWinMac.check(link, official: usual)
        expect(try found == AddedWinMac.check(fork, official: usual) && found.path.hasSuffix("/My Fork+") && !found.savesKept, "a link is followed to the real folder")
        expect(AddedWinMac.switches(for: fork, ["PATH": "/bin"]) == ["PATH": "/bin"], "a copy without git keeps its ready-built engine")
        try plant("My Fork+/.git", "gitdir: elsewhere")
        let built = AddedWinMac.switches(for: fork, ["PATH": "/bin"])
        try plant("My Fork+/target/engine/engine.json", #"{"version":"0.1.20"}"#)
        expect(denied(fork).isEmpty, "a checkout may use the engine of another version, since it builds the rest")
        try fm.removeItem(at: fork.appendingPathComponent("target/wine-cx"))
        expect(denied(fork).contains("no engine"), "but not without Wine")
        expect(built["WINMAC_PREBUILT"] == "0" && built["PATH"]!.hasSuffix("/.cargo/bin:/bin") && AddedWinMac.switches(for: fork, ["WINMAC_PREBUILT": "1"])["WINMAC_PREBUILT"] == "1", "a checkout runs its own code, unless the player says otherwise")
        func finds(_ line: String) -> Bool { line.range(of: AddedWinMac.pattern(["/a/WinMac", "/b/My Fork+"]), options: .regularExpression) != nil }
        expect(finds("/b/My Fork+/target/x/release/winmac.exe run --execute g") && finds("bash /a/WinMac/tools/macos/winmac.sh run") && !finds("/c/WinMac/tools/macos/winmac.sh run"), "a game from any WinMac in the list is noticed")
        // Florida Driving Sim
        let digest = String(repeating: "ab", count: 32), base = FloridaRelease.home + "/releases/download/"
        func florida(_ tag: String, body: String?, url: String? = nil, pre: Bool = false) -> FloridaRelease {
            FloridaRelease(tag_name: tag, body: body, draft: false, prerelease: pre, assets: [.init(name: "Florida Driving Sim.dmg", browser_download_url: url ?? base + tag + "/Florida%20Driving%20Sim.dmg")])
        }
        expect(florida("v1.2.1", body: "SHA-256: `\(digest.uppercased())`").checksum == digest && florida("v1.2.1", body: nil).image != nil, "a Florida release gives its download and checksum")
        expect(florida("v1.2.1", body: "none").checksum == nil && florida("v1.2.1", body: digest + " " + String(repeating: "cd", count: 32)).checksum == nil, "no checksum, or two, is not a checksum")
        expect(florida("v1.2.1", body: nil, url: "https://example.com/x.dmg").image == nil && florida("v1.2.1", body: nil, pre: true).image == nil && florida("v1;x", body: nil).image == nil, "other addresses, previews and odd tags are refused")
        expect(FloridaSaves.dataFolder(in: "[mods]\ndata_dir = '/no'\n[paths]\n# data_dir = '/no'\ndata_dir = \"/my data\" # x\n") == "/my data" && FloridaSaves.dataFolder(in: "[paths]\ngame_dir = '/g'\n") == nil, "a moved data folder is found")
        let box = fm.temporaryDirectory.appendingPathComponent("vicemac-check-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: box) }
        let own = FloridaSaves(support: box.appendingPathComponent("support"), backups: box.appendingPathComponent("backups"))
        let slot = own.data.appendingPathComponent("ABCD1234/saves/slot"), mod = own.data.appendingPathComponent("mods/a.txt")
        for folder in [slot.deletingLastPathComponent(), mod.deletingLastPathComponent(), own.backups] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        try Data("one".utf8).write(to: slot); try Data("mod".utf8).write(to: mod)
        try own.backUp(named: "20260101-000000")
        try Data("two".utf8).write(to: slot)
        try own.restore(own.backups.appendingPathComponent("20260101-000000"))
        expect(try String(contentsOf: slot, encoding: .utf8) == "one" && fm.fileExists(atPath: mod.path) && own.lastSave() != nil, "Florida saves go back, and its mods stay")
        let engine = box.appendingPathComponent("engine"), fresh = box.appendingPathComponent("fresh"), game = box.appendingPathComponent("My \"Game\"")
        let converter = "external/D3DMetal.framework/Versions/A/Resources/libmetalirconverter.dylib", library = "wine/aarch64-unix/libcrossarchitecture.so"
        for file in [converter, "external/CrossArchitecture.framework/A", library, "wine/aarch64-windows/libcrossarchitecture.dll"].map(engine.appendingPathComponent) + [game.appendingPathComponent(GameCheck.program)] {
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try Data("x".utf8).write(to: file)
        }
        let filler = FloridaSetup(support: fresh, engine: engine)
        try filler.fill(game: game.path, signed: { _ in false })
        expect(!filler.hasApple && !fm.fileExists(atPath: fresh.appendingPathComponent("crossarch").path), "files Apple didn't sign aren't passed on")
        let marks = fresh.appendingPathComponent("launcher-state.json"), toml = fresh.appendingPathComponent("fds.toml")
        try fm.removeItem(at: toml); try Data(#"{"defaultsVersion":1}"#.utf8).write(to: marks)
        try filler.fill(game: game.path, signed: { _ in true })
        let marked = try JSONSerialization.jsonObject(with: Data(contentsOf: marks)) as? [String: Any]
        expect(filler.hasApple && fm.fileExists(atPath: fresh.appendingPathComponent("crossarch/" + library).path) && fm.fileExists(atPath: fresh.appendingPathComponent("crossarch/external/CrossArchitecture.framework/A").path), "Florida gets Apple's files from WinMac's engine")
        expect(try marked?["executablePath"] as? String == game.appendingPathComponent(GameCheck.program).path && marked?["defaultsVersion"] as? Int == 1 && String(contentsOf: toml, encoding: .utf8) == "[paths]\ngame_dir = \"\(game.path.replacingOccurrences(of: "\"", with: "\\\""))\"\n", "and the game, with the rest of its notes kept")
        try Data("mine".utf8).write(to: toml); try Data("own".utf8).write(to: filler.converter); try filler.fill(game: "/other", signed: { _ in true })
        expect(try String(contentsOf: toml, encoding: .utf8) == "mine" && String(contentsOf: filler.converter, encoding: .utf8) == "own", "what is there already isn't changed")
        for n in 10...22 { try own.backUp(named: "202601\(n)-000000-auto") }
        let left = try fm.contentsOfDirectory(atPath: own.backups.path)
        expect(left.count == 11 && left.contains("20260101-000000") && !left.contains("20260112-000000-auto"), "only old automatic backups are thinned out")
    }
}
