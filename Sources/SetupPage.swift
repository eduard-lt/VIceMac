import SwiftUI

/// First-time setup, updates and help, on one page.
struct SetupPage: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var installer: Installer
    @Binding var page: Page
    @State private var dropping = false
    @State private var copied = false

    private var has: Installed { installer.installed }
    private var gameReady: Bool { FileManager.default.fileExists(atPath: model.options.executable.path) }
    private var ready: Bool { has.complete && gameReady }

    var body: some View {
        Scroller(title: ready ? "Setup" : "Set up your Mac") {
            if let new = installer.newApp { newApp(new) }
            if let new = installer.available, !installer.busy, ready { update(new) }
            main
            if installer.looked { parts; StoragePanel() }
            updates
            icon
            help
        }
        .task { await installer.look() }
        .dropDestination(for: URL.self) { urls, _ in
            guard !installer.busy, !model.running, let url = urls.first, model.useGame(at: url) else { return false }
            if !has.complete { installer.setUp(model) }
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
                                  : "Pick the folder with your own copy, or drop it here. VIceMac then installs everything it needs. Your game files are never moved, changed or uploaded.")
                    .foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                big("Choose Game Folder…") { choose() }
            } else if !has.complete {
                Text("Your game is found").font(.system(size: 19, weight: .semibold))
                Text("VIceMac installs what is missing. It takes a few minutes and about 4 GB.\(has.toolkit == nil && !has.appleFiles ? " One file has to come from you: Apple’s Game Porting Toolkit. Setup shows you where when it’s needed." : "")\(has.rosetta ? "" : " Installing Rosetta 2 accepts Apple’s licence for it, and macOS asks for your password.")")
                    .foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                big(installer.failure == nil ? "Install Everything" : "Try Again") { installer.setUp(model) }
            } else {
                Text(model.game.warning == nil ? "Everything is ready" : "Your game isn’t complete yet").font(.system(size: 19, weight: .semibold))
                Text(model.game.warning ?? "Preparing the graphics now saves the long wait at the first start. It can take several minutes and uses the whole Mac.")
                    .foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    big("Go to Play") { page = .play }
                    Button("Prepare Graphics") { model.play(prepareOnly: true); page = .play }.controlSize(.large).disabled(model.running || model.game.warning != nil)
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
        if gameReady, !has.complete { installer.setUp(model) }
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
            part("WinMac", has.winmac != nil, has.winmac.map { "Version \($0)" } ?? "Installed from GitHub into \(Paths.winmac.path.replacingOccurrences(of: Paths.home.path, with: "~"))") {}
            part("Engine", has.engine, has.engine ? "Matches this version of WinMac" : "Wine and the graphics parts, ready-built") {}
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
            if has.winmac != nil { Row(title: "WinMac \(has.winmac ?? "")", detail: installer.checkResult ?? "Looks for a newer version on GitHub.") {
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
