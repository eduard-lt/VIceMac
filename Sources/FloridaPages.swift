import SwiftUI

/// The choice of port, above the pages.
struct PortPicker: View {
    @Binding var port: Port
    var body: some View {
        Menu {
            Picker("Port", selection: $port) { ForEach(Port.allCases) { Text($0.title).tag($0) } }.pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Play with").font(.caption).foregroundStyle(Theme.soft)
                    Text(port.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.soft)
            }.padding(.horizontal, 12).padding(.vertical, 8).background(Theme.panel, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("Play with \(port.title)")
    }
}

struct FloridaPlayPage: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var florida: Florida
    @Binding var page: Page
    private var blocked: Bool { florida.app == nil || florida.working != nil || model.running }

    private var status: (String, String) {
        if let working = florida.working { return ("Setting up", working) }
        if florida.app == nil { return ("Not ready yet", "Florida Driving Sim isn’t installed yet.") }
        if model.running { return ("WinMac is playing", "Close the game there first.") }
        if florida.open, !florida.hasApple, florida.setup.canShare { return ("Close it once", "Quit Florida Driving Sim, then open it from here. VIceMac then fills in Apple’s files and your game.") }
        if florida.open { return ("Florida Driving Sim is open", "Press Play in its window.") }
        return ("Ready to open", florida.lastSave.map { "Last saved \($0.formatted(.relative(presentation: .named)))" } ?? "The first time, it prepares the graphics in its own window. That takes about 10 minutes.")
    }

    var body: some View {
        VStack(spacing: 0) {
            GameArt()
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(status.0).font(.system(size: 24, weight: .bold))
                    Text(status.1).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if florida.app == nil { Button("Finish Setup") { page = .setup }.controlSize(.large) }
                else if let new = florida.available { Button("Version \(new.version) is out") { page = .setup }.controlSize(.large) }
                Button { florida.play(backUpFirst: model.options.autoBackup, game: model.options.game) } label: {
                    Label("Open", systemImage: "play.fill").font(.system(size: 19, weight: .bold)).foregroundStyle(Theme.night).frame(width: 178, height: 54)
                        .background(Theme.sunset, in: RoundedRectangle(cornerRadius: 14)).opacity(blocked ? 0.45 : 1)
                }.buttonStyle(.plain).disabled(blocked).keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 28).padding(.top, 14).padding(.bottom, 26)
        }.onAppear { florida.refresh() }
    }
}

struct FloridaSavesPage: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var florida: Florida
    @State private var restoring: Backup?
    var body: some View {
        Scroller(title: "Saves") {
            Panel {
                Row(title: "Your Florida Driving Sim saves", detail: florida.lastSave.map { "Last saved \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Nothing saved yet") {
                    HStack {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([florida.saves.data]) }.disabled(florida.lastSave == nil)
                        Button("Back Up Now") { florida.backUp() }.disabled(florida.open || florida.lastSave == nil)
                    }
                }
                Text("These are separate from your WinMac saves.").font(.callout).foregroundStyle(Theme.soft)
                Switch(title: "Back up before every start", detail: "Works when you open it from VIceMac. Keeps the 10 newest automatic copies. Backups you make yourself are never removed.", on: $model.options.autoBackup)
            }
            Panel {
                Text("Backups").font(.headline)
                if florida.backups.isEmpty { Text("The first one is made when you open the game from VIceMac and have a save.").foregroundStyle(Theme.soft) }
                ForEach(florida.backups) { b in
                    Row(title: b.date.formatted(date: .abbreviated, time: .shortened), detail: b.url.lastPathComponent.hasSuffix("-auto") ? "Automatic" : "Made by you") {
                        Button("Restore…") { restoring = b }.disabled(florida.open)
                    }
                }
            }
        }
        .onAppear { florida.refresh() }
        .confirmationDialog("Go back to this backup?", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }), presenting: restoring) { b in
            Button("Restore") { florida.restore(b) }
        } message: { b in Text("Your saves go back to \(b.date.formatted(date: .abbreviated, time: .shortened)). The current ones are backed up first.") }
    }
}

struct FloridaSetupPage: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var florida: Florida
    @EnvironmentObject var installer: Installer
    @Binding var page: Page
    private let releases = URL(string: FloridaRelease.home + "/releases")!

    var body: some View {
        Scroller(title: "Setup") {
            Panel {
                Text(title).font(.system(size: 19, weight: .semibold))
                Text(detail).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                if florida.working != nil { ProgressView().progressViewStyle(.linear) }
                else if florida.app == nil { big("Install Florida Driving Sim") { florida.install() } }
                else if florida.available != nil { big("Update") { florida.install() } }
                else { big("Go to Play") { page = .play } }
                if let failure = florida.failure, florida.working == nil {
                    Label { Text(failure).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.orange) }
                    Button("Open Release Page") { NSWorkspace.shared.open(releases) }
                }
            }
            if florida.app != nil { needs }
            Panel {
                Text("Updates").font(.headline)
                if let new = installer.newApp {
                    Row(title: "VIceMac \(new.version) is out", detail: "Download it, quit VIceMac and replace the old one in Applications.") {
                        Button("Open Download Page") { NSWorkspace.shared.open(new.page) }
                    }
                }
                if let have = florida.version {
                    Row(title: "Florida Driving Sim \(have)", detail: florida.checkResult ?? "Looks for a newer version on Codeberg.") {
                        if florida.checking { ProgressView().controlSize(.small) } else { Button("Check Now") { florida.check(manual: true) }.disabled(florida.working != nil) }
                    }
                }
                Switch(title: "Check when VIceMac opens", detail: "Tells you about new versions. It never installs one by itself.", on: $model.options.autoUpdateCheck)
            }
            Panel {
                Text("Help").font(.headline)
                Row(title: "Picture, mods and controls", detail: "Florida Driving Sim has its own settings for these. The ones in VIceMac are for WinMac.") {}
                Row(title: "Report a problem", detail: "Problems inside the game belong to Florida Driving Sim. It has its own report button.") {
                    Button("Open Issues") { NSWorkspace.shared.open(URL(string: FloridaRelease.home + "/issues")!) }
                }
            }
        }.onAppear { florida.refresh() }
    }

    private var needs: some View {
        Panel {
            Text("What it needs").font(.headline)
            let game = GameCheck.look(model.options.game) != .missing, share = florida.setup.canShare
            part("Your game", game, game ? "The one you play with WinMac. VIceMac fills it in the first time." : "Choose it in its window, or on WinMac’s Setup page first.") {}
            part("Apple’s Game Porting Toolkit", florida.hasApple || share, florida.hasApple ? "Installed" : share ? "Copied from WinMac’s engine when you open it" : "Its window asks for the free download from Apple. With WinMac installed, VIceMac can fill it in.") {}
            if florida.hasFSR { part("FSR 4", true, "Installed") {} }
            else if let fsr = Paths.fsr {
                part("FSR 4, optional", false, "In its Settings, choose the folder WinMac already uses. It then prepares its own copy.") { Button("Show Folder") { NSWorkspace.shared.activateFileViewerSelecting([fsr]) } }
            }
        }
    }
    private func part<C: View>(_ title: String, _ ok: Bool, _ detail: String, @ViewBuilder _ control: @escaping () -> C) -> some View {
        HStack(spacing: 14) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed").font(.system(size: 18)).foregroundStyle(ok ? Theme.pink : Theme.soft).accessibilityLabel(ok ? "Ready" : "Missing")
            Row(title: title, detail: detail, control: control)
        }
    }

    private var title: String {
        if let working = florida.working { return working }
        if florida.app == nil { return "Install Florida Driving Sim" }
        return florida.available.map { "Florida Driving Sim \($0.version) is out" } ?? "Florida Driving Sim is installed"
    }
    private var detail: String {
        if florida.working != nil { return "Keep VIceMac open. You can use your Mac for other things." }
        if florida.app == nil { return "Another way to play your own copy, with its own app and saves. It needs macOS 26 or newer and is about 140 MB. VIceMac fills in your game and Apple’s files if WinMac has them, and the first time it prepares the graphics in its own window. WinMac stays as it is." }
        return florida.available != nil ? "You have \(florida.version ?? "an older version"). Your saves are backed up first." : "Open it from the Play page. The first time, it prepares the graphics in its own window."
    }
    private func big(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.night).padding(.horizontal, 20).frame(height: 40)
                .background(Theme.sunset, in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(.plain)
    }
}
