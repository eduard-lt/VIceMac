import SwiftUI

/// Every switch WinMac offers, for trying things out. What is set here wins over the other pages.
struct AdvancedPage: View {
    @EnvironmentObject var model: Model
    @State private var knobs: [Knob] = []
    @State private var loaded = false
    @State private var search = Paths.env["VICEMAC_SEARCH"] ?? ""
    @State private var group = "Good to try"
    @State private var confirmReset = false
    @State private var customKey = ""
    @State private var customValue = ""

    private var own: [String: String] {
        var plain = model.options
        plain.useExtra = false
        return plain.switches(fsrInstalled: model.fsrInstalled)
    }

    private var shown: [Knob] {
        if !search.trimmingCharacters(in: .whitespaces).isEmpty { return knobs.filter { $0.matches(search) } }
        switch group {
        case "Good to try": return Knob.goodToTry.compactMap { key in knobs.first { $0.key == key } }
        case "Changed": return knobs.filter { model.options.extra[$0.key] != nil }
        default: return knobs.filter { $0.group == group }
        }
    }
    /// Set by hand, or no longer in the catalogue of this WinMac.
    private var custom: [String] { let known = Set(knobs.map(\.key)); return model.options.extra.keys.filter { !known.contains($0) }.sorted() }

    var body: some View {
        Scroller(title: "Advanced") {
            Text("WinMac’s own switches, for experimenting. Change one or two at a time, then start the game. What you set here wins over the other pages, and some changes need a few minutes of graphics preparation. In the game, choices made with fn + F10 win over these.")
                .foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            Panel {
                Switch(title: "Use my changes", detail: model.options.extra.isEmpty ? "Nothing is changed yet."
                       : "\(model.options.extra.count) changed. Turn this off to compare with the normal game, without losing them.", on: $model.options.useExtra)
                if !model.options.extra.isEmpty {
                    HStack {
                        Button("Show Changed") { search = ""; group = "Changed" }
                        Button("Reset All…") { confirmReset = true }
                            .confirmationDialog("Reset all advanced settings?", isPresented: $confirmReset) {
                                Button("Reset All", role: .destructive) { model.options.extra = [:] }
                            } message: { Text("Your picture, controller and save settings stay.") }
                    }
                }
            }
            if search.isEmpty { GyroPanel() }
            if knobs.isEmpty {
                if loaded { Panel { Text("The list comes from WinMac. Install it on the Setup page first.").foregroundStyle(Theme.soft) } }
            } else {
                HStack(spacing: 12) {
                    TextField("Search all \(knobs.count) switches", text: $search).textFieldStyle(.roundedBorder).controlSize(.large)
                    Picker("Show", selection: $group) {
                        Text("Good to try").tag("Good to try"); Text("Changed").tag("Changed")
                        Divider()
                        ForEach(Knob.groups.filter { g in knobs.contains { $0.group == g } }, id: \.self) { Text($0).tag($0) }
                    }.fixedSize().disabled(!search.isEmpty)
                }
                if shown.isEmpty && !(group == "Changed" && search.isEmpty && !custom.isEmpty) {
                    Text(group == "Changed" && search.isEmpty ? "Nothing is changed yet." : "No switch matches.").foregroundStyle(Theme.soft)
                }
                LazyVStack(spacing: 10) { ForEach(shown) { KnobRow(knob: $0, own: own[$0.key], value: binding($0.key)).id($0.key) } }
            }
            Panel {
                Text("Your own switch").font(.headline)
                ForEach(custom, id: \.self) { key in
                    Row(title: key, detail: model.options.extra[key] ?? "") { Button("Remove") { model.options.extra[key] = nil } }
                }
                HStack {
                    TextField("WINMAC_NAME", text: $customKey).textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
                    TextField("Value", text: $customValue).textFieldStyle(.roundedBorder).frame(width: 180)
                    Button("Add") {
                        model.options.extra[customKey.trimmingCharacters(in: .whitespaces)] = customValue
                        customKey = ""; customValue = ""
                    }.disabled(!Knob.validCustom(customKey.trimmingCharacters(in: .whitespaces)) || !Knob.safe(customValue))
                }
                Text("For a switch from WinMac’s guides that isn’t in the list.").font(.callout).foregroundStyle(Theme.soft)
            }
        }
        .task { knobs = Knob.load(); loaded = true }
    }

    private func binding(_ key: String) -> Binding<String?> {
        Binding(get: { model.options.extra[key] }, set: { model.options.extra[key] = $0 })
    }
}

/// Aiming by moving the controller: for every one that has motion. Off unless the player tries it.
private struct GyroPanel: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var switchPad: SwitchPad
    @State private var ready = false

    var body: some View {
        Panel {
            Text("Experiment").font(.caption).foregroundStyle(Theme.orange)
            Row(title: "Gyro aiming", detail: "Tilt and turn a controller that has motion sensors to aim. It’s rough: the picture can look grainy while it turns the view. The right stick always goes first. Keep VIceMac open while you play.") {
                Picker("Gyro aiming", selection: $switchPad.settings.gyro) { ForEach(PadSettings.Gyro.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if switchPad.settings.gyro != .off {
                if !switchPad.settings.on, switchPad.moving == nil { Text("No controller with motion sensors is connected.").foregroundStyle(Theme.soft) }
                if ready, !model.options.useMods {
                    Row(title: "Mods are off", detail: "The part that turns the camera is a mod, so it needs “Use mods”.") { Button("Turn On Mods") { model.options.useMods = true }.disabled(model.running) }
                }
                if !ready {
                    Row(title: "One more part for the gyro", detail: "ViceHook \(WorldMod.hookVersion), a free script hook other people made, turns the camera. VIceMac downloads it from GitHub, 24 MB, and checks it.\(model.running ? " Close the game first." : "")") {
                        if model.gettingHook { ProgressView().controlSize(.small) } else { Button("Set Up") { model.setUpWorld() }.disabled(model.running) }
                    }
                }
                Row(title: "Gyro speed", detail: "\(switchPad.settings.speed.formatted(.number.precision(.fractionLength(1))))° of view for each degree you turn") {
                    Slider(value: $switchPad.settings.speed, in: 0.5...5).frame(width: 220).accessibilityLabel("Gyro speed")
                }
                Switch(title: "Flip up and down", detail: "Tilting the front up looks down.", on: $switchPad.settings.flipVertical)
            }
        }
        .task { while !Task.isCancelled { ready = WorldMod.ready(); try? await Task.sleep(for: .seconds(1)) } }
    }
}

private struct KnobRow: View {
    let knob: Knob
    /// What the other pages set it to, if they do.
    let own: String?
    @Binding var value: String?
    @State private var draft = ""
    @State private var problem: String?
    @FocusState private var typing: Bool

    private var badge: String? { ["experiment": "Experiment", "diagnostic": "For bug reports"][knob.status] }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(knob.name).font(.system(size: 14, weight: .medium))
                    if let badge { Text(badge).font(.caption).foregroundStyle(Theme.orange) }
                }
                Text(knob.summary).font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                if let needs = knob.needs { Text("Needs: \(needs)").font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true) }
                Text(knob.key).font(.system(.caption, design: .monospaced)).foregroundStyle(Theme.soft).textSelection(.enabled)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 6) {
                if let choices = knob.choices {
                    Picker(knob.name, selection: $value) {
                        Text("Leave as is").tag(String?.none)
                        Divider()
                        ForEach(choices, id: \.self) { Text(knob.label($0)).tag(String?.some($0)) }
                        // A value from an older WinMac stays visible.
                        if let value, !choices.contains(value) { Text(value).tag(String?.some(value)) }
                    }.labelsHidden().fixedSize().frame(width: 170, alignment: .trailing)
                } else {
                    TextField(knob.name, text: $draft, prompt: Text("Leave as is")).textFieldStyle(.roundedBorder).frame(width: 170)
                        .focused($typing).onSubmit(commit).onChange(of: typing) { if !typing { commit() } }
                    Text(problem ?? knob.values).font(.caption).foregroundStyle(problem == nil ? Theme.soft : Theme.orange)
                        .multilineTextAlignment(.trailing).frame(width: 170, alignment: .trailing).fixedSize(horizontal: false, vertical: true)
                }
                Text(own.map { "VIceMac uses: \(knob.label($0))" } ?? "WinMac’s default: \(knob.label(knob.default))").font(.caption).foregroundStyle(Theme.soft)
                    .multilineTextAlignment(.trailing).frame(maxWidth: 170, alignment: .trailing)
            }
        }
        .padding(16).background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.pink, lineWidth: value == nil ? 0 : 1.5))
        .onAppear { draft = value ?? "" }
        .onChange(of: value) { draft = value ?? ""; problem = nil }
        .onDisappear { if typing { commit() } }
    }

    private func commit() {
        let text = draft.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { problem = nil; value = nil; return }
        problem = knob.problem(text)
        if problem == nil { value = text }
    }
}
