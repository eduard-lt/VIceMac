import SwiftUI
import UniformTypeIdentifiers

/// WinMac's keyboard and mouse settings. Every change is saved at once, and an open game picks it up.
struct KeyboardPage: View {
    @EnvironmentObject var model: Model
    @StateObject private var catcher = KeyCatcher()
    @State private var map: KeyFile?
    @State private var loaded = false
    /// The file before each change made here, and what the last change left, so Undo never drops someone else's edit.
    @State private var past: [String] = []
    @State private var written = ""
    @State private var confirmReset = false
    @State private var coming: KeyImport?

    var body: some View {
        Scroller(title: "Keyboard") {
            if let map {
                if model.options.useExtra, let layout = model.options.extra["WINMAC_KEYMAP"], layout != "pc" {
                    Label("The Advanced page sets an older key layout (\(layout)). Your keys here are used once that is back to “pc”.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.orange)
                }
                HStack {
                    Button("Bring In bindings.ini…", action: choose)
                    Button("Reset All…") { confirmReset = true }.disabled(!map.changed)
                        .confirmationDialog("Go back to WinMac’s keys and mouse settings?", isPresented: $confirmReset) {
                            Button("Reset All", role: .destructive) { change { $0.reset() } }
                        } message: { Text("You can undo this until you leave the page.") }
                    Button("Undo", action: undo).disabled(past.isEmpty)
                    Spacer()
                }.controlSize(.large)
                mouse(map)
                ForEach(KeyFile.Group.allCases.filter { !map.names(in: $0).isEmpty }, id: \.self) { group in
                    Panel {
                        Text(group.rawValue).font(.headline)
                        if group == .car { Text("W, A, S and D drive, from the walking keys above.").font(.callout).foregroundStyle(Theme.soft) }
                        ForEach(map.names(in: group), id: \.self) { row($0, map) }
                    }
                }
                Text("Changes are saved right away and work in an open game too. 1 to 8 pick weapons, F5, F6 and F10 belong to WinMac, and settings changed in the game with fn + F10 win over the ones here.")
                    .font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            } else if loaded {
                Panel { Text("The keys come from WinMac. Install it on the Setup page first.").foregroundStyle(Theme.soft) }
            }
        }
        .task {
            map = KeyFile.load(); loaded = true
            // VICEMAC_IMPORT opens a file straight away, for checking the sheet.
            if let path = Paths.env["VICEMAC_IMPORT"] { bringIn(URL(fileURLWithPath: path)) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in map = KeyFile.load() }
        .onDisappear { catcher.stop() }
        .sheet(isPresented: Binding(get: { coming != nil }, set: { if !$0 { coming = nil } })) { if let coming, let map { ImportSheet(coming: coming, map: map) { change { coming.apply(to: &$0) } } } }
    }

    private func mouse(_ map: KeyFile) -> some View {
        Panel {
            Text("Mouse and driving").font(.headline)
            Row(title: "Buttons shown in the game", detail: "Keyboard shows your keys. Automatic follows what you used last.") {
                Picker("Buttons shown in the game", selection: $model.options.prompts) { ForEach(Prompts.allCases) { Text($0.title).tag($0) } }.labelsHidden().fixedSize()
            }
            ForEach(KeyFile.options) { option in
                if let range = option.range {
                    Row(title: option.title, detail: option.detail) {
                        NumberSlider(title: option.title, range: range, value: map.number(option)) { new in change { $0.set(option, new) } }
                    }
                } else {
                    Switch(title: option.title, detail: option.detail, on: Binding(get: { map.number(option) != 0 }, set: { on in change { $0.set(option, on ? 1 : 0) } }))
                }
            }
        }
    }

    private func row(_ action: String, _ map: KeyFile) -> some View {
        let keys = map.keys(action), title = KeyFile.title(action), clashes = map.clashes(action)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14))
                if !clashes.isEmpty {
                    Text(clashes.map { "\(KeyFile.title(key: $0.key)) is also \(KeyFile.title($0.with))" }.joined(separator: ". "))
                        .font(.callout).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            if catcher.action == action {
                Text(catcher.note ?? "Press a key or mouse button. Esc cancels.").font(.callout).foregroundStyle(Theme.pink)
            } else {
                if keys.isEmpty { Text("No key").font(.callout).foregroundStyle(Theme.soft) }
                ForEach(keys, id: \.self) { key in
                    HStack(spacing: 6) {
                        Text(KeyFile.title(key: key)).font(.system(size: 13, weight: .medium))
                        Button { change { $0.set(action, keys.filter { $0 != key }) } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.soft).frame(width: 16, height: 20).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel("Remove \(KeyFile.title(key: key)) from \(title)")
                    }.padding(.leading, 10).padding(.trailing, 5).frame(height: 28).background(Theme.well, in: RoundedRectangle(cornerRadius: 7))
                }
                Menu {
                    ForEach(KeyFile.keyList, id: \.0) { name, list in
                        Menu(name) { ForEach(list.filter { !KeyFile.reserved.contains($0) }, id: \.self) { key in Button(KeyFile.title(key: key)) { add(key, to: action) } } }
                    }
                } label: { Image(systemName: "plus") } primaryAction: { catcher.start(action) { add($0, to: action) } }
                    .menuStyle(.button).fixedSize().accessibilityLabel("Add a key to \(title)").help("Click to press a key, or open the menu to choose one.")
                Button { change { $0.set(action, nil) } } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.borderless).opacity(map.own(action) == nil ? 0 : 1).disabled(map.own(action) == nil).accessibilityLabel("Reset \(title)").help("Back to WinMac’s key")
            }
        }.frame(minHeight: 30)
    }

    private func add(_ key: String, to action: String) {
        change { if !$0.keys(action).contains(key) { $0.set(action, $0.keys(action) + [key]) } }
    }

    private func change(_ edit: (inout KeyFile) -> Void) {
        guard var new = map else { return }
        do {
            try new.reload()
            let before = new.text
            edit(&new)
            if new.text != before {
                try new.save()
                if before != written { past = [] }
                past.append(before); written = new.text
            }
            map = new
        } catch { model.message = "Your keys couldn’t be saved: \(error.localizedDescription)" }
    }

    private func undo() {
        guard var new = map, let before = past.last else { return }
        do {
            try new.reload()
            // The game or another app changed the file since: leave that alone.
            guard new.text == written else { past = []; map = new; model.message = "The keys were changed somewhere else since, so there is nothing to undo here."; return }
            new.restore(before)
            try new.save()
            past.removeLast(); written = before; map = new
        } catch { model.message = "Your keys couldn’t be saved: \(error.localizedDescription)" }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.message = "Choose a bindings.ini from VODKA"
        panel.allowedContentTypes = [UTType(filenameExtension: "ini"), .plainText].compactMap { $0 }
        if panel.runModal() == .OK, let url = panel.url { bringIn(url) }
    }

    private func bringIn(_ url: URL) {
        guard let map else { return }
        guard let text = try? String(contentsOf: url, encoding: .utf8), let found = KeyImport(text, into: map) else { model.message = "That file isn’t a VODKA bindings.ini."; return }
        coming = found
    }
}

/// Saves when the drag ends, not at every step.
private struct NumberSlider: View {
    let title: String, range: ClosedRange<Double>, value: Double
    let done: (Double) -> Void
    @State private var now: Double?
    var body: some View {
        HStack {
            Slider(value: Binding(get: { now ?? min(range.upperBound, max(range.lowerBound, value)) }, set: { now = ($0 * 20).rounded() / 20 }), in: range) { dragging in
                if !dragging, let new = now { done(new); now = nil }
            }.frame(width: 170).accessibilityLabel(title)
            Text((now ?? value).formatted(.number.precision(.fractionLength(0...2))) + "×").monospacedDigit().frame(width: 46, alignment: .trailing)
        }
    }
}

private struct ImportSheet: View {
    let coming: KeyImport, map: KeyFile
    let use: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let after: KeyFile = { var m = map; coming.apply(to: &m); return m }()
        let changes = map.actions.map(\.name).filter { after.keys($0) != map.keys($0) }
        let options = KeyFile.options.filter { after.number($0) != map.number($0) }
        let double = changes.flatMap { a in after.clashes(a).map { "\(KeyFile.title(key: $0.key)): \(KeyFile.title(a)), and \(KeyFile.title($0.with))" } }
        VStack(alignment: .leading, spacing: 16) {
            Text("Bring in these keys?").font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if changes.isEmpty && options.isEmpty { Text("Everything in the file is already set this way.") }
                    if !changes.isEmpty || !options.isEmpty {
                        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                            ForEach(changes, id: \.self) { a in line(KeyFile.title(a), names(map.keys(a)), names(after.keys(a))) }
                            ForEach(options) { o in line(o.title, said(o, map), said(o, after)) }
                        }
                    }
                    list("Keys with two jobs", double, "Fix these on the page after, if they get in your way.")
                    list("No place for these in WinMac", coming.left, nil)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("Keys the file leaves empty keep WinMac’s own. You can undo this until you leave the page.").font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            HStack { Spacer(); Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction); Button("Use These") { use(); dismiss() }.keyboardShortcut(.defaultAction).disabled(changes.isEmpty && options.isEmpty) }
        }.padding(24).frame(width: 580, height: 620)
    }

    private func names(_ keys: [String]) -> String { keys.isEmpty ? "No key" : keys.map(KeyFile.title(key:)).joined(separator: ", ") }
    private func said(_ o: KeyFile.Option, _ m: KeyFile) -> String { o.range == nil ? (m.number(o) != 0 ? "On" : "Off") : m.number(o).formatted() + "×" }
    private func line(_ title: String, _ old: String, _ new: String) -> some View {
        GridRow { Text(title); Text(old).foregroundStyle(Theme.soft); Image(systemName: "arrow.right").foregroundStyle(Theme.soft).accessibilityLabel("becomes"); Text(new).fontWeight(.medium) }
    }
    @ViewBuilder private func list(_ title: String, _ items: [String], _ hint: String?) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                ForEach(items, id: \.self) { Text($0).foregroundStyle(Theme.soft) }
                if let hint { Text(hint).font(.callout).foregroundStyle(Theme.soft) }
            }
        }
    }
}

/// Waits for the next key or mouse button in the window.
@MainActor final class KeyCatcher: ObservableObject {
    @Published private(set) var action: String?
    @Published private(set) var note: String?
    private var monitor: Any?

    func start(_ action: String, found: @escaping (String) -> Void) {
        stop()
        self.action = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self else { return event }
            // Command shortcuts keep working, and the game has no Command key.
            if event.modifierFlags.contains(.command) { self.stop(); return event }
            if event.type == .keyDown, event.keyCode == 53 { self.stop(); return nil }
            if event.type == .flagsChanged, event.modifierFlags.intersection([.shift, .control, .option, .capsLock]).isEmpty, event.keyCode != 57 { return nil }
            guard let key = Self.name(event) else { self.note = "WinMac can’t use that key. Try another."; return nil }
            if KeyFile.reserved.contains(key) { self.note = "WinMac uses \(key) itself. Try another."; return nil }
            self.stop(); found(key)
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; action = nil; note = nil
    }

    private static let codes: [UInt16: String] = [
        36: "ENTER", 76: "ENTER", 48: "TAB", 49: "SPACE", 51: "BACKSPACE", 57: "CAPSLOCK", 56: "SHIFT", 60: "SHIFT", 59: "CTRL", 62: "CTRL", 58: "ALT", 61: "ALT",
        115: "HOME", 116: "PAGEUP", 117: "DELETE", 119: "END", 121: "PAGEDOWN", 114: "INSERT", 123: "LEFT", 124: "RIGHT", 125: "DOWN", 126: "UP",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        65: "NUMDECIMAL", 67: "NUMMULTIPLY", 69: "NUMADD", 75: "NUMDIVIDE", 78: "NUMSUBTRACT",
        82: "NUM0", 83: "NUM1", 84: "NUM2", 85: "NUM3", 86: "NUM4", 87: "NUM5", 88: "NUM6", 89: "NUM7", 91: "NUM8", 92: "NUM9",
    ]
    private static func name(_ event: NSEvent) -> String? {
        switch event.type {
        case .leftMouseDown: return "MOUSE1"
        case .rightMouseDown: return "MOUSE2"
        case .otherMouseDown: return (2...4).contains(event.buttonNumber) ? "MOUSE\(event.buttonNumber + 1)" : nil
        default:
            if let name = codes[event.keyCode] { return name }
            guard event.type == .keyDown, let typed = event.characters(byApplyingModifiers: [])?.uppercased(), typed.count == 1, KeyFile.names.contains(typed) else { return nil }
            return typed
        }
    }
}
