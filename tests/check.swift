import Foundation

// check            quick checks, no network
// check install    installs WinMac into $VICEMAC_WINMAC, then stops at the engine
// check update     updates the WinMac in $VICEMAC_WINMAC to the newest release
@main struct Check {
    static func expect(_ ok: Bool, _ what: String) { print(ok ? "ok    \(what)" : "FAIL  \(what)"); if !ok { exit(1) } }

    @MainActor static func main() async throws {
        switch CommandLine.arguments.dropFirst().first {
        case "install", "update":
            guard Paths.env["VICEMAC_WINMAC"] != nil, Paths.env["VICEMAC_SUPPORT"] != nil else { print("Set VICEMAC_WINMAC and VICEMAC_SUPPORT to test folders."); exit(2) }
            let model = Model(), installer = Installer()
            if CommandLine.arguments[1] == "update" {
                installer.available = try await Release.latest()
                installer.update(model)
            } else { installer.setUp(model) }
            var last = ""
            while installer.busy {
                let now = "\(installer.stage!) \(installer.detail) \(installer.percent.map { "\(Int($0))%" } ?? "")"
                if now != last { print(now); last = now }
                if installer.stage == .toolkit { installer.cancelWaiting() }
                try await Task.sleep(for: .milliseconds(200))
            }
            print("failure:", installer.failure ?? "none"); print(installer.installed)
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
            expect(all.count > 300 && Knob.goodToTry.allSatisfy(keys.contains), "WinMac's catalogue loads (\(all.count)) and has every suggestion")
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
        expect(Model.menuLimit(in: menu) == 30 && Model.menuLimit(in: "frame_rate = default\n") == nil, "a limit saved in the game’s F10 menu is found")
        expect(Model.withoutMenuLimit(menu) == "[picture]\n; frame_rate = 90\nframe_rate = default ; note\nhdr = on\n", "taking it out leaves the rest alone")

        expect(Options().frameGeneration && Preset.balanced.applied(to: Options()).same(as: Options()) && !Preset.battery.applied(to: Options()).frameGeneration, "frame generation starts on, and off on battery")
        var off = Options(); off.frameGeneration = false
        expect(try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(off)) == off, "someone who turned it off keeps it off")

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

        // Florida Driving Sim
        let sum = String(repeating: "ab", count: 32), base = FloridaRelease.home + "/releases/download/"
        func florida(_ tag: String, body: String?, url: String? = nil, pre: Bool = false) -> FloridaRelease {
            FloridaRelease(tag_name: tag, body: body, draft: false, prerelease: pre, assets: [.init(name: "Florida Driving Sim.dmg", browser_download_url: url ?? base + tag + "/Florida%20Driving%20Sim.dmg")])
        }
        expect(florida("v1.2.1", body: "SHA-256: `\(sum.uppercased())`").checksum == sum && florida("v1.2.1", body: nil).image != nil, "a Florida release gives its download and checksum")
        expect(florida("v1.2.1", body: "none").checksum == nil && florida("v1.2.1", body: sum + " " + String(repeating: "cd", count: 32)).checksum == nil, "no checksum, or two, is not a checksum")
        expect(florida("v1.2.1", body: nil, url: "https://example.com/x.dmg").image == nil && florida("v1.2.1", body: nil, pre: true).image == nil && florida("v1;x", body: nil).image == nil, "other addresses, previews and odd tags are refused")
        expect(FloridaSaves.dataFolder(in: "[mods]\ndata_dir = '/no'\n[paths]\n# data_dir = '/no'\ndata_dir = \"/my data\" # x\n") == "/my data" && FloridaSaves.dataFolder(in: "[paths]\ngame_dir = '/g'\n") == nil, "a moved data folder is found")
        let fm = FileManager.default, box = fm.temporaryDirectory.appendingPathComponent("vicemac-check-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: box) }
        let own = FloridaSaves(support: box.appendingPathComponent("support"), backups: box.appendingPathComponent("backups"))
        let slot = own.data.appendingPathComponent("ABCD1234/saves/slot"), mod = own.data.appendingPathComponent("mods/a.txt")
        for folder in [slot.deletingLastPathComponent(), mod.deletingLastPathComponent(), own.backups] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        try Data("one".utf8).write(to: slot); try Data("mod".utf8).write(to: mod)
        try own.backUp(named: "20260101-000000")
        try Data("two".utf8).write(to: slot)
        try own.restore(own.backups.appendingPathComponent("20260101-000000"))
        expect(try String(contentsOf: slot, encoding: .utf8) == "one" && fm.fileExists(atPath: mod.path) && own.lastSave() != nil, "Florida saves go back, and its mods stay")
        for n in 10...22 { try own.backUp(named: "202601\(n)-000000-auto") }
        let left = try fm.contentsOfDirectory(atPath: own.backups.path)
        expect(left.count == 11 && left.contains("20260101-000000") && !left.contains("20260112-000000-auto"), "only old automatic backups are thinned out")
    }
}
