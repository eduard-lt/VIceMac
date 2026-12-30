import SwiftUI

/// The weather, the hour and the colours while the game runs, and the extras WinMac brings itself.
struct EnhancedPage: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var installer: Installer
    @State private var hooked = false
    @State private var ready = false
    @State private var connected = false

    var body: some View {
        Scroller(title: "Enhanced") {
            Panel {
                Text("Change the world while you play").font(.headline)
                if ready, model.options.useMods { live } else { setUp }
            }
            Panel {
                Text("View").font(.headline)
                Switch(title: "First person", detail: "Starts the game in first person. In the game, fn + F7 switches at any time.", on: $model.options.firstPerson)
                Row(title: "First person field of view", detail: "How much you see at once.") {
                    Picker("First person field of view", selection: $model.options.firstPersonFOV) {
                        Text("The game’s own").tag(Int?.none)
                        ForEach([80, 90, 100, 110], id: \.self) { Text("\($0)°").tag(Int?.some($0)) }
                    }.labelsHidden().fixedSize()
                }
                Switch(title: "Dark top and bottom", detail: "The gradient at the edges of the screen, strongest at night.", on: $model.options.darkEdges)
                Switch(title: "Darker while aiming and at speed", detail: "Dims the corners when you aim or drive fast.", on: $model.options.aimVignette)
            }
            Panel {
                Text("Streets").font(.headline)
                density("Traffic", "Cars on the road and parked. Fewer is easier on the Mac.", $model.options.traffic)
                density("People", "Everyone on foot. Fewer is easier on the Mac.", $model.options.crowds)
            }
            Panel {
                Text("Fixes").font(.headline)
                Switch(title: "Let it rain", detail: "Makes rain fall while you explore, and keeps the drops visible after upscaling.", on: $model.options.rainFix)
                Switch(title: "Skip the intro films", detail: (installer.installed.winmac.map { Release.newer("0.1.22", than: $0) } ?? false ? "Needs WinMac 0.1.22. Update it on the Setup page. " : "Jumps to the end of the opening film. ") + "Turn it off if the game stays black at the start.", on: $model.options.skipIntro)
            }
            Text("View, Streets and Fixes apply the next time you start the game. Motion blur, depth of field, dark corners and heat shimmer are on the Picture page.")
                .font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
        }
        .task { while !Task.isCancelled { look(); try? await Task.sleep(for: .seconds(1)) } }
        .onChange(of: model.gettingHook) { look() }
    }

    /// WinMac runs at half the game's own number unless told otherwise.
    private func density(_ title: String, _ detail: String, _ share: Binding<Double?>) -> some View {
        Row(title: title, detail: detail) {
            Picker(title, selection: share) {
                Text("Few").tag(Double?.some(0.25)); Text("Normal").tag(Double?.none); Text("More").tag(Double?.some(0.75)); Text("All").tag(Double?.some(1))
            }.pickerStyle(.segmented).labelsHidden().fixedSize()
        }
    }

    private func look() { hooked = WorldMod.hooked(); ready = WorldMod.ready(); connected = model.running && WorldMod.connected() }

    @ViewBuilder private var setUp: some View {
        Row(title: ready ? "Mods are off" : "Weather, time of day and colours",
            detail: ready ? "Turn on “Use mods” to use this. Your other mods load too."
                : (hooked ? "Adds VIceMac’s own small mod beside ViceHook." : "Uses ViceHook \(WorldMod.hookVersion), a free script hook other people made. VIceMac downloads it from GitHub, 24 MB, and checks it.") + " This turns on “Use mods”. The game’s own files are never changed.\(model.running ? " Close the game first." : "")") {
            if model.gettingHook { ProgressView().controlSize(.small) }
            else if ready { Button("Turn On Mods") { model.options.useMods = true }.disabled(model.running) }
            else { Button("Set Up") { model.setUpWorld() }.disabled(model.running) }
        }
    }

    @ViewBuilder private var live: some View {
        Label(connected ? "Connected. Changes show in the game within a second." : model.running ? "Waiting for your save to open." : "Your picks apply when the game starts, and you can change them while you play.",
              systemImage: connected ? "checkmark.circle.fill" : "clock")
            .font(.callout).foregroundStyle(connected ? Theme.pink : Theme.soft)
        Row(title: "Weather", detail: "After “From the story”, the game eases back to its own over a minute or two.") {
            Picker("Weather", selection: $model.world.weather) {
                Text("From the story").tag(String?.none)
                Divider()
                ForEach(World.weathers, id: \.name) { Text($0.title).tag(String?.some($0.name)) }
            }.labelsHidden().fixedSize()
        }
        Row(title: "Time of day", detail: "Stops the clock at this hour. Set it back to “Runs normally” for missions. Saving keeps the hour you picked.") {
            Picker("Time of day", selection: $model.world.hour) {
                Text("Runs normally").tag(Int?.none)
                Divider()
                ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag(Int?.some($0)) }
            }.labelsHidden().fixedSize()
        }
        Row(title: "Colours", detail: "A look over the whole picture.") {
            Picker("Colours", selection: $model.world.look) {
                Text("The game’s own").tag(World.Look?.none)
                Divider()
                ForEach(World.Look.allCases) { Text($0.rawValue).tag(World.Look?.some($0)) }
            }.labelsHidden().fixedSize()
        }
        if model.world.look != nil {
            Row(title: "Strength", detail: "\(Int((model.world.strength * 100).rounded()))%") { Slider(value: $model.world.strength, in: 0.1...1).frame(width: 220).accessibilityLabel("Strength") }
        }
        Switch(title: "Steady camera", detail: "Takes out the camera’s shaking.", on: $model.world.steady)
        if model.world != World(strength: model.world.strength) {
            Button("Back to Normal") { model.world = World(strength: model.world.strength) }
        }
    }
}
