import SwiftUI

/// Profiles on the Picture page.
struct ProfilesPanel: View {
    @EnvironmentObject var model: Model
    @State private var naming = false
    @State private var name = ""
    @State private var renaming: Profile?
    @State private var deleting: Profile?

    var body: some View {
        Panel {
            Row(title: "Profiles", detail: "Switch all picture and advanced settings in one click. They apply at the next start.") {
                HStack {
                    if model.canUndoProfile { Button("Undo") { model.undoProfile() } }
                    Button("Save as Profile…") { renaming = nil; name = ""; naming = true }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 10)], spacing: 10) {
                ForEach(Preset.allCases) { p in
                    tile(p.symbol, p.rawValue, p.detail, on: model.options.same(as: p.applied(to: model.options))) { model.use(p.applied(to: model.options)) }
                }
                ForEach(model.profiles) { p in
                    tile("person.fill", p.name, "\(p.options.console.title), \(p.options.picture.title)", on: model.options.same(as: p.applied(to: model.options))) { model.use(p.applied(to: model.options)) }
                        .overlay(alignment: .topTrailing) {
                            Menu {
                                Button("Save Current Settings Here") { model.update(p) }
                                Button("Rename…") { renaming = p; name = p.name; naming = true }
                                Button("Delete…", role: .destructive) { deleting = p }
                            } label: { Image(systemName: "ellipsis.circle") }
                                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().padding(8).accessibilityLabel("Options for \(p.name)")
                        }
                }
            }
        }
        .alert(renaming == nil ? "Save as profile" : "Rename profile", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save") { if let p = renaming { model.rename(p, to: name) } else { model.saveProfile(name) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text(renaming == nil ? "Keeps your current picture and advanced settings." : "Choose a new name.") }
        .confirmationDialog("Delete this profile?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { p in
            Button("Delete “\(p.name)”", role: .destructive) { model.profiles.removeAll { $0.id == p.id } }
        } message: { _ in Text("Your current settings stay as they are.") }
    }

    private func tile(_ symbol: String, _ title: String, _ detail: String, on: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20).foregroundStyle(on ? Theme.pink : .white)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(detail).font(.caption).foregroundStyle(Theme.soft).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(12).frame(maxWidth: .infinity, minHeight: 56).background(Theme.well, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Theme.pink, lineWidth: on ? 2 : 0)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The same choice on the Play page.
struct ProfileMenu: View {
    @EnvironmentObject var model: Model
    var body: some View {
        Menu {
            ForEach(Preset.allCases) { p in Button(p.rawValue) { model.use(p.applied(to: model.options)) } }
            if !model.profiles.isEmpty {
                Divider()
                ForEach(model.profiles) { p in Button(p.name) { model.use(p.applied(to: model.options)) } }
            }
            if model.canUndoProfile { Divider(); Button("Undo") { model.undoProfile() } }
        } label: {
            Label(model.profileName, systemImage: "square.stack.3d.up.fill").font(.callout).padding(.horizontal, 12).frame(height: 32)
                .background(Theme.panel, in: Capsule()).contentShape(Capsule())
        }.menuStyle(.button).buttonStyle(.plain).fixedSize().accessibilityLabel("Profile: \(model.profileName)")
    }
}

/// Why the game closed, and what to try.
struct CrashSheet: View {
    @EnvironmentObject var model: Model
    @Environment(\.dismiss) private var dismiss
    let crash: CrashHelp
    @State private var used: Set<UUID> = []
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(crash.title).font(.system(size: 22, weight: .bold))
                Text(crash.why).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("What to try, one at a time").font(.headline)
                    ForEach(Array(crash.tips.enumerated()), id: \.element.id) { n, tip in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(n + 1).").foregroundStyle(Theme.pink).monospacedDigit()
                            Text(tip.text).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 12)
                            if let title = tip.button, let change = tip.change {
                                Button(used.contains(tip.id) ? "Done" : title) { change(&model.options); used.insert(tip.id) }.disabled(used.contains(tip.id))
                            }
                        }
                    }
                    DisclosureGroup("Technical details") {
                        Text(crash.details).font(.system(.caption, design: .monospaced)).foregroundStyle(Theme.soft).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                    }
                }.padding(.trailing, 4)
            }
            HStack {
                Button(copied ? "Copied" : "Copy Report") {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(model.report(), forType: .string); copied = true
                }
                Button("Show Log") { NSWorkspace.shared.activateFileViewerSelecting([Paths.log]) }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Start Again") { dismiss(); model.play() }.keyboardShortcut(.defaultAction).disabled(model.running || model.problem != nil)
            }
        }
        .padding(24).frame(width: 600, height: 460).background(Theme.night)
    }
}

/// What takes up space, on the Setup page.
struct StoragePanel: View {
    @EnvironmentObject var model: Model
    @State private var cleaning = false
    var body: some View {
        Panel {
            Row(title: "Storage", detail: model.free.map { "\(Storage.text($0)) free on this Mac" } ?? "What the game uses on this Mac") {
                if model.storage == nil { ProgressView().controlSize(.small) }
            }
            if let storage = model.storage {
                ForEach(storage.parts) { part in
                    Row(title: part.title, detail: part.detail) {
                        HStack(spacing: 12) {
                            Text(Storage.text(part.bytes)).monospacedDigit().foregroundStyle(Theme.soft)
                            if part.url == Storage.graphics {
                                if model.clearing { ProgressView().controlSize(.small) }
                                else { Button("Clean Up…") { cleaning = true }.disabled(model.running || part.bytes == 0) }
                            }
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([part.url]) }
                        }
                    }
                }
            }
        }
        .task(id: model.options.game) { await model.measure() }
        .confirmationDialog("Clean up the prepared graphics?", isPresented: $cleaning) {
            if Storage.caches.contains(where: { !Storage.leftovers(in: $0).isEmpty }) { Button("Remove Old Ones") { model.clearGraphics(everything: false) } }
            Button("Start Fresh", role: .destructive) { model.clearGraphics(everything: true) }
        } message: {
            Text("WinMac prepares the game’s graphics for each of its versions and leaves the old ones behind. Removing those changes nothing else. Start Fresh removes all of them, which can help if the game got slower or looks wrong after an update. The next start then takes several minutes. Your saves, settings and mods stay.")
        }
    }
}

/// The three sizes behind a picture, drawn to scale: the screen, the finished picture and what the game really draws.
struct ScreenExample: View {
    let options: Options
    @State private var screen = CGSize(width: 3456, height: 2234)

    var body: some View {
        let (finished, drawn) = options.sizes
        HStack(spacing: 26) {
            drawing(finished, drawn)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 24) {
                    size("The game draws", drawn, Theme.pink); size("Upscaled to", finished, Theme.orange); size("Your screen", screen, Theme.soft)
                }
                Text(summary(finished, drawn)).font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .onAppear { screen = Self.native() ?? screen }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in screen = Self.native() ?? screen }
    }

    /// The game fills the window as far as its shape allows, so the picture is shown stretched to the screen, with its bars.
    private func drawing(_ finished: CGSize, _ drawn: CGSize) -> some View {
        let all = CGSize(width: max(screen.width, finished.width), height: max(screen.height, finished.height))
        let scale = min(230 / all.width, 150 / all.height)
        func box(_ s: CGSize, _ colour: Color, _ fill: Double) -> some View {
            RoundedRectangle(cornerRadius: 5).fill(colour.opacity(fill)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(colour, lineWidth: 1.5))
                .frame(width: s.width * scale, height: s.height * scale)
        }
        return ZStack(alignment: .bottomLeading) {
            box(screen, Theme.soft, 0.08); box(finished, Theme.orange, 0.22); box(drawn, Theme.pink, 0.75)
        }.frame(width: all.width * scale, height: all.height * scale, alignment: .bottomLeading)
            .animation(.easeOut(duration: 0.2), value: drawn).animation(.easeOut(duration: 0.2), value: finished).accessibilityHidden(true)
    }

    private func size(_ name: String, _ s: CGSize, _ colour: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) { Circle().fill(colour).frame(width: 8, height: 8); Text(name).font(.callout).foregroundStyle(Theme.soft) }
            Text("\(Int(s.width)) × \(Int(s.height))".replacingOccurrences(of: ",", with: "")).font(.system(size: 16, weight: .semibold)).monospacedDigit()
        }.fixedSize()
    }

    private func summary(_ finished: CGSize, _ drawn: CGSize) -> String {
        let millions = String(format: "%.1f", drawn.width * drawn.height / 1_000_000)
        return "About \(millions) million pixels a frame. Fewer is faster, more is sharper." + (Options.bars(finished, on: screen).map { " In full screen you get \($0)." } ?? "")
    }

    /// The panel's own pixels, whatever size is set in System Settings.
    static func native() -> CGSize? {
        guard let id = NSScreen.main?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
        let modes = CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode] ?? []
        guard let mode = modes.first(where: { $0.ioFlags & UInt32(kDisplayModeNativeFlag) != 0 }) ?? CGDisplayCopyDisplayMode(id) else { return nil }
        return CGSize(width: mode.pixelWidth, height: mode.pixelHeight)
    }
}

/// On the Play page, with a way to quit each.
struct NeighboursChip: View {
    @State private var all: [Neighbour] = []
    @State private var open = false
    private func text(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory) }

    var body: some View {
        // A Group with nothing in it would never start the task below.
        ZStack {
            if Neighbour.crowded(all) || open {
                Button { open = true } label: {
                    Label("Other apps use \(text(all.reduce(0) { $0 + $1.bytes }))", systemImage: "memorychip").font(.callout).fixedSize().padding(.horizontal, 12).frame(height: 32)
                        .background(Theme.panel, in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain).popover(isPresented: $open, arrowEdge: .top) { list }
            }
        }.task { while !Task.isCancelled { all = await Neighbour.look(); try? await Task.sleep(for: .seconds(5)) } }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Make room for the game").font(.headline)
            Text("The game runs better with fewer big apps open. They can still ask you to save.").font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            if all.isEmpty { Text("No big apps are open now.") }
            ForEach(all) { app in
                HStack {
                    Text(app.name); Spacer()
                    Text(text(app.bytes)).monospacedDigit().foregroundStyle(Theme.soft)
                    // The same as the app's own Quit.
                    Button("Quit") { NSRunningApplication(processIdentifier: app.id)?.terminate() }.accessibilityLabel("Quit \(app.name)")
                }
            }
        }.padding(18).frame(width: 340)
    }
}
