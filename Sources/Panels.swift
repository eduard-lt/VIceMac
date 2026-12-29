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
            if !Storage.leftovers().isEmpty { Button("Remove Old Ones") { model.clearGraphics(everything: false) } }
            Button("Start Fresh", role: .destructive) { model.clearGraphics(everything: true) }
        } message: {
            Text("WinMac prepares the game’s graphics for each of its versions and leaves the old ones behind. Removing those changes nothing else. Start Fresh removes all of them, which can help if the game got slower or looks wrong after an update. The next start then takes several minutes. Your saves, settings and mods stay.")
        }
    }
}
