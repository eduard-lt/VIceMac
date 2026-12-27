import SwiftUI
import UniformTypeIdentifiers

struct ModsPage: View {
    @EnvironmentObject var model: Model
    @State private var mods: [Mod] = []
    @State private var log = ""
    @State private var removing: Mod?
    @State private var over = false

    private let viceHook = URL(string: "https://github.com/0x000NULL/vicehook/releases/latest")!
    private var hasHook: Bool { mods.contains { $0.name.lowercased() == "vicehook.dll" } }
    private var hookLog: URL { Mod.folder.appendingPathComponent("ViceHook.log") }

    var body: some View {
        Scroller(title: "Mods") {
            Text("Mods are programs other people made, and VIceMac can’t check what they do. Add only ones you trust. Your game’s own files are never changed.")
                .foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            Panel {
                Switch(title: "Use mods", detail: "Loads them from the next start. Turn this off for the normal game, without losing any.", on: $model.options.useMods)
                Row(title: "Add a mod", detail: "An .asi or .dll plugin, a .zip or a folder. You can also drop it on this page.") {
                    HStack {
                        Button("Show Folder") { try? FileManager.default.createDirectory(at: Mod.folder, withIntermediateDirectories: true); NSWorkspace.shared.open(Mod.folder) }
                        Button("Add…", action: choose).disabled(model.running)
                    }
                }
            }
            if !hasHook {
                Panel {
                    Row(title: "Start with ViceHook", detail: "Most mods need this script hook, and it comes with a menu. Download the file named ViceHook-…-windows-x64.zip, then add it here without unpacking it.") {
                        Button("Open Download Page") { NSWorkspace.shared.open(viceHook) }
                    }
                }
            }
            Panel {
                Text("Your mods").font(.headline)
                if mods.isEmpty { Text("Nothing added yet.").foregroundStyle(Theme.soft) }
                ForEach(mods) { mod in
                    Row(title: mod.name, detail: detail(mod)) {
                        HStack(spacing: 14) {
                            if mod.kind == .plugin {
                                Toggle(mod.name, isOn: Binding(get: { mod.on }, set: { on in act { try mod.turn(on: on) } })).labelsHidden().toggleStyle(.switch)
                            }
                            Button { removing = mod } label: { Image(systemName: "trash") }.buttonStyle(.borderless).accessibilityLabel("Remove \(mod.name)")
                        }.disabled(model.running)
                    }
                }
                if FileManager.default.fileExists(atPath: hookLog.path) { Button("Open ViceHook’s Log") { NSWorkspace.shared.open(hookLog) } }
            }
            Panel {
                Text("What to expect on a Mac").font(.headline)
                Text("""
                Mod support in WinMac is new, and mods are made for Windows, so some won’t work.
                • Mods that change how the game plays have the best chance.
                • Mods that draw on the screen may run without showing anything, because WinMac draws the game with Apple’s Metal. ViceHook’s menu can be one of them.
                • Mods that replace the game’s own files (.rpf) can’t be added here.
                If the game stops opening, turn off “Use mods”. Backing up your saves first is a good idea.
                """).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
        }
        .overlay { if over { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.pink, lineWidth: 3).padding(8).allowsHitTesting(false) } }
        .dropDestination(for: URL.self) { urls, _ in
            guard !model.running else { model.message = "Close the game before adding mods."; return false }
            add(urls); return true
        } isTargeted: { over = $0 }
        .task { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: model.running) { refresh() }
        .confirmationDialog("Remove \(removing?.name ?? "this mod")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { mod in
            Button("Move to Trash", role: .destructive) { act { try FileManager.default.trashItem(at: mod.url, resultingItemURL: nil) } }
        } message: { _ in Text("Its settings stay in the mods folder.") }
    }

    private func detail(_ mod: Mod) -> String {
        if mod.kind == .script { return "Lua mod. ViceHook runs it, and its menu turns it on and off." }
        if !mod.on { return "Off" }
        switch mod.result(in: log) {
        case .loaded: return "Loaded at the last start"
        case .failed(let why): return "Didn’t load at the last start. \(why)"
        case nil: return model.options.useMods ? "Loads at the next start" : "Waiting for “Use mods”"
        }
    }

    private func refresh() {
        mods = Mod.list()
        // Mods load early, so the start of the log is enough.
        let head = (try? FileHandle(forReadingFrom: Paths.log)).flatMap { file in defer { try? file.close() }; return try? file.read(upToCount: 4_000_000) } ?? Data()
        log = String(decoding: head, as: UTF8.self).replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
    }

    private func act(_ work: () throws -> Void) {
        do { try work() } catch { model.message = error.localizedDescription }
        refresh()
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.allowsMultipleSelection = true
        panel.message = "Choose .asi, .dll or .zip files, or a mod’s folder"
        panel.allowedContentTypes = [.zip, .folder] + ["asi", "dll"].compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK { add(panel.urls) }
    }

    private func add(_ urls: [URL]) {
        var added: [String] = [], problems: [String] = []
        for url in urls { do { added += try Mod.add(url) } catch { problems.append(error.localizedDescription) } }
        refresh()
        if !added.isEmpty { problems.insert("Added \(added.formatted())." + (model.options.useMods ? "" : " Turn on “Use mods” to load them."), at: 0) }
        model.message = problems.joined(separator: "\n\n")
    }
}
