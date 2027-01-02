import SwiftUI

/// First-time setup, updates and help, on one page.
struct SetupPage: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var installer: Installer
    @EnvironmentObject var florida: Florida
    @Binding var page: Page
    @State private var dropping = false
    @State private var copied = false
    @State private var folders = AddedWinMac.all
    /// The WinMac to change to, once the player agrees. Nil inside is the official one.
    @State private var next: String??

    private var has: Installed { installer.installed }
    private var gameReady: Bool { FileManager.default.fileExists(atPath: model.options.executable.path) }
    private var ready: Bool { has.complete && gameReady }

    var body: some View {
        Scroller(title: ready ? "Setup" : "Set up your Mac") {
            if let new = installer.newApp { newApp(new) }
            if let new = installer.available, !installer.busy, ready { update(new) }
            main
            if installer.looked { parts; arm64; if Paths.env["VICEMAC_WINMAC"] == nil { versions }; StoragePanel() }
            updates
            icon
            help
        }
        .task { await installer.look() }
        .dropDestination(for: URL.self) { urls, _ in
            guard !installer.busy, !model.running, let url = urls.first, model.useGame(at: url) else { return false }
            if !has.complete, !Paths.added { installer.setUp(model) }
            return true
        } isTargeted: { dropping = $0 }
    }

    // MARK: The one thing to do next

    private var main: some View {
        Panel {
            if installer.stage == .toolkit {
                Text(installer.updating ? "The update needs one file from Apple" : "One file has to come from Apple").font(.system(size: 19, weight: .semibold))
                Text("It’s the Game Porting Toolkit, which helps run Windows games on a Mac. It’s free, but only Apple may hand it out.\(installer.updating ? " Nothing has been changed yet, so you can also cancel and keep playing." : "")")
                    .foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Open Apple’s download page and sign in with your Apple Account.")
                    Text("2. Download the newest **Game Porting Toolkit**. The file ends in .dmg.")
                    Text(installer.downloadsBlocked ? "3. Come back here and choose the file." : "3. Leave it in Downloads and don’t open it. VIceMac goes on when the download is done.")
                }
                HStack(spacing: 12) {
                    big("Open Apple’s Download Page") { NSWorkspace.shared.open(URL(string: "https://developer.apple.com/download/all/?q=game%20porting%20toolkit")!) }
                    Button("Choose the File…") { installer.chooseToolkit() }.controlSize(.large)
                    Button(installer.updating ? "Cancel Update" : "Cancel") { installer.cancelWaiting() }.controlSize(.large)
                }
                if installer.downloadsBlocked {
                    Label("macOS doesn’t let VIceMac look in Downloads, so it can’t find the file by itself.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.orange)
                } else {
                    Label("Waiting for you. The file isn’t in Downloads yet.", systemImage: "hourglass").foregroundStyle(Theme.soft)
                }
            } else if installer.busy {
                Text(installer.detail + (installer.percent.map { ", \(Int($0))%" } ?? "")).font(.system(size: 19, weight: .semibold))
                if let n = installer.percent { ProgressView(value: n, total: 100) } else { ProgressView().progressViewStyle(.linear) }
                Text("Keep VIceMac open. You can use your Mac for other things.").foregroundStyle(Theme.soft)
            } else if !gameReady {
                Text("Choose your game folder").font(.system(size: 19, weight: .semibold))
                Text(has.complete ? "Everything else is ready. Your files are never moved, changed or uploaded."
                                  : Paths.added ? "Pick the folder with your own copy, or drop it here." : "Pick the folder with your own copy, or drop it here. VIceMac then installs everything it needs. Your game files are never moved, changed or uploaded.")
                    .foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                big("Choose Game Folder…") { choose() }
            } else if !has.complete, Paths.added {
                Text("This WinMac isn’t ready").font(.system(size: 19, weight: .semibold))
                Text("The one in \(AddedWinMac.short(Paths.winmac.path)) has no engine for its version, and VIceMac doesn’t install anything in folders you added. Run setup.sh or tools/macos/install-engine.sh there, or go back to the official one.")
                    .foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                big("Use the Official WinMac") { next = .some(nil) }
            } else if !has.complete {
                Text("Your game is found").font(.system(size: 19, weight: .semibold))
                Text("VIceMac installs what is missing. It takes a few minutes and about 4 GB.\(has.toolkit == nil && !has.appleFiles ? " One file has to come from you: Apple’s Game Porting Toolkit. Setup shows you where when it’s needed." : "")\(has.rosetta ? "" : " Installing Rosetta 2 accepts Apple’s licence for it, and macOS asks for your password.")")
                    .foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                big(installer.failure == nil ? "Install Everything" : "Try Again") { installer.setUp(model) }
            } else {
                Text(model.game.warning == nil ? "Everything is ready" : "Your game isn’t complete yet").font(.system(size: 19, weight: .semibold))
                Text(model.game.warning ?? "You can also prepare the graphics first. That way the game stutters less in new places.")
                    .foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    big("Go to Play") { page = .play }
                }
                if model.game.warning == nil {
                    Divider()
                    let old = has.winmac.map { Release.newer(Prepare.allSince, than: $0) } ?? false
                    Row(title: "Prepare graphics", detail: "Recent makes what you met in earlier sessions again, for example after an update. All makes everything for your picture settings. That takes about 5 minutes on an M5 Pro, longer on slower Macs, and a few GB." + (old ? " All needs WinMac \(Prepare.allSince)." : "")) {
                        HStack {
                            Button("Prepare Recent") { model.play(prepare: .recent); page = .play }
                            Button("Prepare All") { model.play(prepare: .all); page = .play }.disabled(old)
                        }.disabled(model.running)
                    }
                }
            }
            if let failure = installer.failure, !installer.busy {
                Label { Text(failure).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.orange) }
                HStack {
                    Button("Show Log") { NSWorkspace.shared.activateFileViewerSelecting([Installer.log]) }
                    Button("Use Another Toolkit .dmg…") { installer.chooseToolkit() }
                }
            }
        }.overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.pink, lineWidth: dropping ? 2 : 0))
    }

    private func choose() {
        model.chooseGame()
        if gameReady, !has.complete, !Paths.added { installer.setUp(model) }
    }

    private func big(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.night).padding(.horizontal, 20).frame(height: 40)
                .background(Theme.sunset, in: RoundedRectangle(cornerRadius: 11)).opacity(model.running ? 0.45 : 1)
        }.buttonStyle(.plain).disabled(model.running)
    }

    // MARK: What is there

    private var parts: some View {
        Panel {
            Text("What the game needs").font(.headline)
            part("Your game", gameReady && model.game.warning == nil, model.game.warning ?? (gameReady ? model.options.game.replacingOccurrences(of: Paths.home.path, with: "~") : "Your own copy, with game_scarlett_master.exe in it")) {
                if gameReady { Button("Change…") { choose() }.disabled(installer.busy || model.running) }
            }
            part("Rosetta 2", has.rosetta, has.rosetta ? "Installed" : "Apple’s translator for Intel programs") {}
            part("Game Porting Toolkit", has.toolkit != nil || has.appleFiles, has.appleFiles ? "Already in the engine, and kept when WinMac updates" : has.toolkit != nil ? "Found" : "A free download from Apple") {}
            part("WinMac", has.winmac != nil, has.winmac.map { "Version \($0)" + (Paths.added ? " in \(AddedWinMac.short(Paths.winmac.path))" : "") } ?? "Installed from GitHub into \(Paths.winmac.path.replacingOccurrences(of: Paths.home.path, with: "~"))") {}
            part("Engine", has.engine, has.engine ? (Paths.added && AddedWinMac.buildsItself(Paths.winmac) ? "Wine is there. The rest is built from the code in this folder" : "Matches this version of WinMac") : "Wine and the graphics parts, ready-built") {}
            part("Free space", has.freeGB >= 10, "\(has.freeGB) GB. The engine needs 4 GB, and graphics files grow as you play") {}
        }
    }

    private func part<C: View>(_ title: String, _ ok: Bool, _ detail: String, @ViewBuilder _ control: @escaping () -> C) -> some View {
        HStack(spacing: 14) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed").font(.system(size: 18)).foregroundStyle(ok ? Theme.pink : Theme.soft)
                .accessibilityLabel(ok ? "Ready" : "Missing")
            Row(title: title, detail: detail, control: control)
        }
    }

    // MARK: Without Rosetta

    @ViewBuilder private var arm64: some View {
        if has.complete, model.arm64Ready {
            Panel { Switch(title: "Native ARM64 Wine", detail: "Runs the game without Rosetta 2. Off goes back to Rosetta. Both use the same saves, but each prepares its own graphics.", on: $model.options.arm64).disabled(model.running || installer.busy) }
        } else if has.complete, ARM64.supported, !Paths.added {
            let known = FileManager.default.fileExists(atPath: Paths.winmac.appendingPathComponent(ARM64.script).path)
            Panel {
                Row(title: "Native ARM64 Wine", detail: known ? "Runs the game without Rosetta 2, which WinMac recommends on macOS 27. Downloads about 110 MB from GitHub and needs 4 GB. You can switch back at any time."
                                                             : "Runs the game without Rosetta 2. It comes with WinMac 0.1.23, so update first.") {
                    Button(ARM64.here() ? "Install Again" : "Install") { installer.installARM64(model) }.controlSize(.large)
                        .disabled(!known || model.running || installer.busy || model.installingFSR || model.redstoneStep != nil)
                }
            }
        }
    }

    // MARK: Which WinMac

    private var versions: some View {
        Panel {
            Row(title: "WinMac version", detail: missing ?? "Play with another WinMac you set up yourself, such as your own fork. All of them share your saves.") {
                Menu(Paths.added ? AddedWinMac.short(Paths.winmac.path) : "Official") {
                    Toggle("Official", isOn: Binding(get: { !Paths.added }, set: { _ in if Paths.added { next = .some(nil) } }))
                    ForEach(folders) { f in
                        Toggle(f.name, isOn: Binding(get: { f.path == Paths.winmac.path }, set: { _ in if f.path != Paths.winmac.path { next = f.path } }))
                    }
                    Divider()
                    Button("Add a Folder…") { add() }
                    // The one in use stays until another is chosen.
                    let others = folders.filter { $0.path != Paths.winmac.path }
                    if !others.isEmpty {
                        Menu("Remove from List") { ForEach(others) { f in Button(f.name) { remove(f) } } }
                    }
                }.fixedSize().disabled(model.running || installer.busy || florida.working != nil)
            }
            if Paths.added {
                Text("VIceMac doesn’t update this one." + (AddedWinMac.isCheckout(Paths.winmac) ? " After a change to its code, the next start builds it first, which can take minutes." : "")).font(.callout).foregroundStyle(Theme.soft)
            }
        }
        .confirmationDialog(next.map { $0.map { "Use the WinMac in \(AddedWinMac.short($0))?" } ?? "Use the official WinMac?" } ?? "", isPresented: Binding(get: { next != nil }, set: { if !$0 { next = nil } }), presenting: next) { path in
            Button("Restart VIceMac") { model.useWinMac(path) }
        } message: { path in
            Text(path == nil ? "VIceMac opens again with it."
                 : "Only use code you trust: it runs on your Mac and can change your saves. VIceMac backs them up before its first start. It also prepares its own graphics, so that start takes longer.")
        }
    }

    /// Said when the chosen folder is gone and the official one stands in.
    private var missing: String? {
        guard !Paths.added, let chosen = AddedWinMac.chosen else { return nil }
        return "\(AddedWinMac.short(chosen)) can’t be found, so VIceMac uses the official one."
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.message = "Choose a WinMac folder that is already set up"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let new = try AddedWinMac.check(url)
            if !folders.contains(where: { $0.path == new.path }) { folders.append(new); AddedWinMac.all = folders }
            if new.path != Paths.winmac.path { next = new.path }
        } catch { model.message = error.localizedDescription }
    }

    private func remove(_ f: AddedWinMac) {
        folders.removeAll { $0.path == f.path }; AddedWinMac.all = folders
        if AddedWinMac.chosen == f.path { AddedWinMac.chosen = nil }
    }

    // MARK: Updates

    private func update(_ new: Release) -> some View {
        Panel {
            Row(title: "WinMac \(new.version) is out", detail: "You have \(has.winmac ?? "an older version"). Your saves are backed up first, and your settings stay.") {
                big("Update") { installer.update(model) }
            }
            if !new.notes.isEmpty {
                DisclosureGroup("What’s new") {
                    ScrollView {
                        Text((try? AttributedString(markdown: new.notes, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(new.notes))
                            .foregroundStyle(Theme.soft).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    }.frame(maxHeight: 220).padding(.top, 6)
                }
            }
        }
    }

    private func newApp(_ new: AppRelease) -> some View {
        Panel {
            Row(title: "VIceMac \(new.version) is out", detail: "You have \(AppRelease.own ?? "an older version"). Download it, quit VIceMac and replace the old one in Applications. Your settings and saves stay.") {
                Button("Open Download Page") { NSWorkspace.shared.open(new.page) }.controlSize(.large)
            }
        }
    }

    private var updates: some View {
        Panel {
            Text("Updates").font(.headline)
            if let own = AppRelease.own {
                Row(title: "VIceMac \(own)", detail: installer.appResult ?? "Looks for a newer version on GitHub.") {
                    if installer.checkingApp { ProgressView().controlSize(.small) } else { Button("Check Now") { installer.checkApp(manual: true) } }
                }
            }
            if has.winmac != nil, !Paths.added { Row(title: "WinMac \(has.winmac ?? "")", detail: installer.checkResult ?? "Looks for a newer version on GitHub.") {
                if installer.checking { ProgressView().controlSize(.small) } else { Button("Check Now") { installer.check(manual: true) }.disabled(installer.busy) }
            } }
            Switch(title: "Check when VIceMac opens", detail: "Tells you about new versions of VIceMac and WinMac. It never installs one by itself.", on: $model.options.autoUpdateCheck)
        }
    }

    private var icon: some View {
        Panel {
            Text("App icon").font(.headline)
            HStack(spacing: 14) {
                ForEach(AppIcon.allCases) { choice in
                    let on = model.options.icon == choice
                    Button { model.useIcon(choice) } label: {
                        HStack(spacing: 12) {
                            Image(nsImage: (choice == .game ? model.options.gameIcon : NSImage(named: "AppIcon")) ?? NSImage()).resizable().frame(width: 64, height: 64)
                            Text(choice.title).font(.system(size: 14, weight: .medium))
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.pink : Theme.soft)
                        }.padding(10).padding(.trailing, 6).background(Theme.well, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.pink, lineWidth: on ? 2 : 0)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Text("The Grand Theft Auto VI one is the cover from your own copy of the game.").font(.callout).foregroundStyle(Theme.soft)
        }
    }

    private var help: some View {
        Panel {
            Text("Help").font(.headline)
            Row(title: "Report a problem", detail: "Copies your Mac’s details, your settings and the end of the last log, to paste into a WinMac issue. Read it before you post it.") {
                HStack {
                    Button(copied ? "Copied" : "Copy Report") {
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(model.report(), forType: .string); copied = true
                    }
                    Button("Open Issues") { NSWorkspace.shared.open(URL(string: "https://github.com/sahib453/WinMac/issues")!) }
                }
            }
        }
    }
}
