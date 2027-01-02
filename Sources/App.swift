import SwiftUI
import UniformTypeIdentifiers

enum Theme {
    static let night = Color(red: 0.075, green: 0.035, blue: 0.135)
    static let panel = Color(red: 0.135, green: 0.075, blue: 0.215)
    static let well = Color(red: 0.20, green: 0.125, blue: 0.30)
    static let pink = Color(red: 1.0, green: 0.42, blue: 0.66)
    static let orange = Color(red: 1.0, green: 0.66, blue: 0.36)
    static let sunset = LinearGradient(colors: [pink, orange], startPoint: .leading, endPoint: .trailing)
    static let soft = Color.white.opacity(0.68)
}

@main
struct VIceMacApp: App {
    @StateObject private var model = Model()
    @StateObject private var pads = Pads()
    @StateObject private var installer = Installer()
    @StateObject private var florida = Florida()
    @StateObject private var switchPad = SwitchPad()
    var body: some Scene {
        Window("VIceMac", id: "main") {
            Root().environmentObject(model).environmentObject(pads).environmentObject(installer).environmentObject(switchPad).environmentObject(florida)
                .frame(minWidth: 960, minHeight: 640)
                .preferredColorScheme(.dark).tint(Theme.pink)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for VIceMac Updates…") { installer.checkApp(manual: true) }.disabled(installer.checkingApp)
                Button("Check for WinMac Updates…") { installer.check(manual: true) }.disabled(installer.busy)
                Button("Open WinMac Settings") { NSWorkspace.shared.open(Paths.winmac.appendingPathComponent("WinMac.app")) }
            }
        }
    }
}

enum Page: String, CaseIterable, Identifiable {
    case play = "Play", picture = "Picture", enhanced = "Enhanced", benchmark = "Benchmark", history = "History", advanced = "Advanced", keyboard = "Keyboard", controller = "Controller", mods = "Mods", saves = "Saves", setup = "Setup"
    var id: String { rawValue }
    /// Florida Driving Sim has its own settings, so only these are left.
    static func pages(for port: Port) -> [Page] { port == .winmac ? allCases : [.play, .saves, .setup] }
    var symbol: String {
        switch self { case .play: "play.fill"; case .picture: "sparkles.tv"; case .enhanced: "cloud.sun.fill"; case .benchmark: "gauge.with.dots.needle.67percent"; case .history: "chart.xyaxis.line"; case .advanced: "slider.horizontal.3"; case .keyboard: "keyboard.fill"; case .controller: "gamecontroller.fill"; case .mods: "puzzlepiece.extension.fill"; case .saves: "externaldrive.fill"; case .setup: "wrench.and.screwdriver.fill" }
    }
}

struct Root: View {
    /// Something new on the Setup page of the port in use.
    private var news: Bool { installer.newApp != nil || (port == .florida ? florida.available != nil : installer.available != nil) }
    @EnvironmentObject var model: Model
    @EnvironmentObject var installer: Installer
    @EnvironmentObject var florida: Florida
    @AppStorage("port") private var port = Port.winmac
    // VICEMAC_PAGE opens a given page, for checking the layout.
    @State private var page = Page(rawValue: Paths.env["VICEMAC_PAGE"] ?? "") ?? .play
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                PortPicker(port: $port).padding(.bottom, 8)
                ForEach(Page.pages(for: port)) { p in
                    Button { page = p } label: {
                        Label { Text(p.rawValue) } icon: { Image(systemName: p.symbol).frame(width: 22) }
                            .font(.system(size: 14, weight: page == p ? .semibold : .regular))
                            .foregroundStyle(page == p ? .white : Theme.soft)
                            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                            .background(page == p ? Theme.well : .clear, in: RoundedRectangle(cornerRadius: 9))
                            .overlay(alignment: .trailing) {
                                if p == .setup, news { Circle().fill(Theme.pink).frame(width: 8).padding(.trailing, 12).accessibilityLabel("Update available") }
                            }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(page == p ? .isSelected : [])
                }
                Spacer()
                Button { NSWorkspace.shared.open(URL(string: "https://ko-fi.com/eduardolteanu")!) } label: {
                    Label { Text("Buy me a coffee") } icon: { Image(systemName: "cup.and.saucer.fill").foregroundStyle(Theme.orange).frame(width: 22) }
                        .font(.system(size: 13)).foregroundStyle(Theme.soft)
                        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 38, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Support VIceMac on Ko-fi")
            }
            .padding(.top, 52).padding(12).frame(width: 178).background(Theme.night)
            Group {
                if port == .florida {
                    switch page {
                    case .saves: FloridaSavesPage()
                    case .setup: FloridaSetupPage(page: $page)
                    default: FloridaPlayPage(page: $page)
                    }
                } else { switch page {
                case .play: PlayPage(page: $page)
                case .picture: PicturePage()
                case .enhanced: EnhancedPage()
                case .benchmark: BenchmarkPage()
                case .history: HistoryPage()
                case .advanced: AdvancedPage()
                case .keyboard: KeyboardPage()
                case .controller: ControllerPage()
                case .mods: ModsPage()
                case .saves: SavesPage()
                case .setup: SetupPage(page: $page)
                } }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.night).ignoresSafeArea()
        .task {
            model.restoreIcon()
            // A Mac that can't play yet starts where that gets fixed.
            if port == .winmac ? model.problem != nil : florida.app == nil, Paths.env["VICEMAC_PAGE"] == nil { page = .setup }
            await installer.look()
            if model.options.autoUpdateCheck { installer.check(); installer.checkApp(); florida.check() }
        }
        .onChange(of: port) { if !Page.pages(for: port).contains(page) { page = .play } }
        .onChange(of: model.options.game) { model.restoreIcon() }
        .onChange(of: installer.appResult) { if installer.appResult != nil { port = .winmac; page = .setup } }
        .onChange(of: installer.checkResult) { if installer.checkResult != nil { port = .winmac; page = .setup } }
        .sheet(isPresented: $model.showCrash) { if let crash = model.crash { CrashSheet(crash: crash).preferredColorScheme(.dark).tint(Theme.pink) } }
        .alert("VIceMac", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
            if FileManager.default.fileExists(atPath: Paths.log.path), model.message?.contains("log") == true {
                Button("Show Log") { NSWorkspace.shared.activateFileViewerSelecting([Paths.log]) }
            }
        } message: { Text(model.message ?? "") }
        .background {
            Color.clear.alert("Florida Driving Sim", isPresented: Binding(get: { florida.message != nil }, set: { if !$0 { florida.message = nil } })) { Button("OK") {} } message: { Text(florida.message ?? "") }
        }
    }
}

// MARK: Play

/// The splash picture from the player's own copy of the game, read from its folder.
struct GameArt: View {
    @EnvironmentObject var model: Model
    @State private var art: NSImage?
    var body: some View {
        GeometryReader { g in
            ZStack {
                LinearGradient(colors: [Theme.pink, Theme.orange, Theme.night], startPoint: .topTrailing, endPoint: .bottomLeading)
                if let art { Image(nsImage: art).resizable().aspectRatio(contentMode: .fill).frame(width: g.size.width, height: g.size.height) }
            }
            .frame(width: g.size.width, height: g.size.height).clipped()
            .overlay(LinearGradient(colors: [.clear, Theme.night], startPoint: .init(x: 0.5, y: 0.86), endPoint: .bottom))
        }
        .accessibilityHidden(true)
        .onAppear { art = NSImage(contentsOf: model.options.artwork) }
        .onChange(of: model.options.game) { art = NSImage(contentsOf: model.options.artwork) }
    }
}

struct PlayPage: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var pads: Pads
    @EnvironmentObject var installer: Installer
    @Binding var page: Page
    @State private var confirmQuit = false
    @AppStorage("hdrTipDone") private var hdrTipDone = false
    @State private var brightScreen = false

    var status: (String, String) {
        if let bench = model.bench { return ("Benchmark running", bench.text + ".") }
        switch model.activity {
        case .idle:
            if let p = model.problem { return ("Not ready yet", p) }
            if let c = model.caution { return ("Check this first", c) }
            if let d = model.lastSave { return ("Ready to play", "Last saved \(d.formatted(.relative(presentation: .named)))") }
            return ("Ready to play", "No saves yet")
        case .starting where model.preparing != nil: return ("Preparing graphics", "The game doesn’t open. This can take several minutes.")
        case .starting: return ("Starting", "The screen can stay black for about a minute.")
        case .preparing(let n): return ("Preparing graphics, \(n)%", model.preparing != nil ? "The game doesn’t open. Your Mac can be slow until this is done.\(model.preparing == .all ? " It counts to 100% twice." : "")" : "This only happens after you change picture settings.")
        case .playing(let fps):
            return ("Playing", fps.map { "\(Int($0.rounded())) frames per second\(model.options.frameGeneration ? ", before frame generation" : "")" } ?? "The game is open.")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            GameArt()
            VStack(spacing: 18) {
                if !hdrTipDone, !model.running, model.problem == nil, HDRTip.fits(model.options, menu: model.menu, generation: Lighting.generation(), brightScreen: brightScreen) {
                    HStack(spacing: 14) {
                        Image(systemName: "sun.max.fill").font(.system(size: 20)).foregroundStyle(Theme.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Try HDR?").font(.system(size: 14, weight: .semibold))
                            Text("Your screen can show it. Lights and skies get brighter, and frame generation tears much less. You can change it on the Picture page.")
                                .font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 12)
                        Button("Not Now") { hdrTipDone = true }
                        Button("Turn On HDR") { model.options.hdr = true; hdrTipDone = true }.buttonStyle(.borderedProminent)
                    }.padding(14).background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
                }
                HStack(alignment: .center, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(status.0).font(.system(size: 24, weight: .bold))
                        Text(status.1).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if model.bench != nil {
                        Button("Show Benchmark") { page = .benchmark }.controlSize(.large)
                    } else if model.running, model.preparing != nil {
                        Button("Stop") { model.stopPreparing() }.controlSize(.large).help("What is ready so far is kept")
                    } else if model.running {
                        Button("Force Quit…") { confirmQuit = true }.controlSize(.large)
                            .confirmationDialog("Force the game to quit?", isPresented: $confirmQuit) {
                                Button("Force Quit", role: .destructive) { model.forceQuit() }
                            } message: { Text("Anything since your last save is lost. Closing the game’s own window is safer.") }
                    } else if model.crash != nil {
                        Button("Why It Closed") { model.showCrash = true }.controlSize(.large)
                    } else if model.problem != nil {
                        Button(installer.busy ? "Show Setup" : "Finish Setup") { page = .setup }.controlSize(.large)
                    }
                    if !model.running { NeighboursChip() }
                    Button { model.play() } label: {
                        Label(model.running ? "Running" : "Play", systemImage: "play.fill").font(.system(size: 19, weight: .bold))
                            .foregroundStyle(Theme.night).frame(width: 178, height: 54)
                            .background(Theme.sunset, in: RoundedRectangle(cornerRadius: 14)).opacity(model.running || installer.busy || model.problem != nil ? 0.45 : 1)
                    }.buttonStyle(.plain).disabled(model.running || installer.busy || model.problem != nil).keyboardShortcut(.defaultAction)
                }
                if case .preparing(let n) = model.activity { ProgressView(value: Double(n), total: 100) }
                Flow(spacing: 10) {
                    ProfileMenu()
                    chip(model.options.console.symbol, model.options.console.title, .picture)
                    chip(model.options.lighting.symbol, model.options.lighting.title, .picture)
                    chip("display", model.options.picture.title, .picture)
                    chip("sparkles", model.installingFSR ? "Installing FSR 4…" : model.options.fsr4 && model.fsrInstalled ? "FSR 4" : "MetalFX", .picture)
                    chip("square.stack.3d.forward.dottedline.fill", frames, .picture).help("Frame generation")
                    if model.redstoneStep != nil { chip("hourglass", "Preparing Redstone…", .picture) }
                    else if model.redstoneReady, model.options.frameGeneration, model.options.redstone, model.redstoneNeedsNeural {
                        button("exclamationmark.triangle.fill", "Prepare Redstone") { model.setUpRedstone() }.disabled(model.running || installer.busy)
                            .help("Redstone’s Neural Engine part has to be prepared once for each resolution, and after a macOS update")
                    }
                    if ARM64.supported { chip("cpu", model.arm64 ? "ARM64 Wine" : "Rosetta 2", .setup).help("What runs the game on this Mac") }
                    chip("gamecontroller.fill", pads.list.first(where: \.sony)?.name ?? pads.list.first?.name ?? "No controller", .controller)
                    if model.options.useExtra, !model.options.extra.isEmpty { chip("slider.horizontal.3", "\(model.options.extra.count) advanced", .advanced) }
                    if model.options.useMods { chip(Page.mods.symbol, "Mods on", .mods) }
                    if let last = model.sessions.first { chip(Page.history.symbol, "Last time \(Int(last.fps.rounded())) fps", .history) }
                    if model.problem == nil {
                        Menu {
                            Button("Prepare Recent") { model.play(prepare: .recent) }
                            Button("Prepare All") { model.play(prepare: .all) }.disabled(installer.installed.winmac.map { Release.newer(Prepare.allSince, than: $0) } ?? true)
                        } label: {
                            Label("Prepare graphics", systemImage: "wand.and.stars").font(.callout).padding(.horizontal, 12).frame(height: 32)
                                .background(Theme.panel, in: Capsule()).contentShape(Capsule())
                        }.menuStyle(.button).buttonStyle(.plain).fixedSize().disabled(model.running || installer.busy)
                            .help("Recent makes what you met in earlier sessions. All makes everything and takes longer. Fewer stutters after it")
                    }
                    if let new = installer.newApp { chip("arrow.down.circle.fill", "VIceMac \(new.version) is out", .setup) }
                    if let new = installer.available { chip("arrow.down.circle.fill", "WinMac \(new.version) is out", .setup) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 28).padding(.top, 14).padding(.bottom, 26)
        }
        .onAppear { model.refresh(); model.sessions = Session.all(); brightScreen = HDRTip.brightScreen }
    }

    private var frames: String {
        let o = model.options
        if !o.frameGeneration { return "No frame generation" }
        return (o.redstone && model.redstoneReady ? "Redstone" : "MetalFX") + " frames" + (o.steadyRate > 0 && Options.hasSteadyRate() ? ", steady \(o.steadyRate)" : "")
    }

    func chip(_ symbol: String, _ text: String, _ target: Page) -> some View { button(symbol, text) { page = target } }

    private func button(_ symbol: String, _ text: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: symbol).font(.callout).padding(.horizontal, 12).frame(height: 32)
                .background(Theme.panel, in: Capsule()).contentShape(Capsule())
        }.buttonStyle(.plain)
    }
}

// MARK: Shared pieces

/// A row that goes on in the next line when it is full.
struct Flow: Layout {
    var spacing: CGFloat
    private func places(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for size in views.map({ $0.sizeThatFits(.unspecified) }) {
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y)); widest = max(widest, x + size.width)
            x += size.width + spacing; line = max(line, size.height)
        }
        return (points, CGSize(width: widest, height: y + line))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(proposal.width ?? .infinity, subviews).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, places(bounds.width, subviews).points) { view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
    }
}

struct Scroller<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(title).font(.system(size: 28, weight: .bold))
                content()
            }.frame(maxWidth: 820, alignment: .leading).padding(.horizontal, 32).padding(.top, 48).padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14, content: content).padding(18)
            .frame(maxWidth: .infinity, alignment: .leading).background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct Row<Control: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var control: () -> Control
    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(detail).font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            control()
        }
    }
}

struct Switch: View {
    let title: String, detail: String
    @Binding var on: Bool
    var body: some View { Row(title: title, detail: detail) { Toggle(title, isOn: $on).labelsHidden().toggleStyle(.switch) } }
}

// MARK: Picture

struct PicturePage: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var installer: Installer
    private func note(_ text: String) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.orange) }
    }
    var body: some View {
        Scroller(title: "Picture") {
            Panel { ScreenExample(options: model.options) }
            if !model.menuWins.isEmpty {
                Panel {
                    Row(title: "The game’s own menu wins here", detail: "You chose these in the game with fn + F10: " + model.menuWins.map { "\($0.name) \($0.saved)" }.joined(separator: ", ") + ".") {
                        Button("Use VIceMac’s Instead") { model.clearMenuWins() }.disabled(model.running)
                    }
                }
            }
            ProfilesPanel()
            Text("Console version").font(.headline)
            HStack(spacing: 14) {
                ForEach(Console.offered()) { c in
                    card(c.symbol, c.title, c.detail, on: model.options.console == c) { if model.options.console != c { model.options.console = c; model.options.resolution = nil } }
                }
            }
            if model.options.console == .ps5Pro, let old = installer.installed.winmac, Release.newer("0.1.20", than: old) {
                note("WinMac \(old) doesn’t have the PS5 Pro look, so the game gets plain Series X. Update WinMac in Setup.")
            }
            Text("Lighting").font(.headline)
            HStack(spacing: 14) {
                ForEach(Lighting.allCases) { l in
                    card(l.symbol, l.title, l.detail, on: model.options.lighting == l) { model.options.lighting = l }
                }
            }
            if model.options.lighting == .rays, Lighting.standard() == .fill {
                note("WinMac advises Simple on this Mac. Ray tracing costs many frames here.")
            }
            Panel {
                Row(title: "Resolution", detail: resolutionHint) {
                    Picker("Resolution", selection: Binding(get: { model.options.picture }, set: { model.options.resolution = $0 })) {
                        ForEach(model.options.console.resolutions(fill: model.options.fillScreen)) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                Row(title: "Sharpness", detail: "How much the game draws before upscaling: now about \(model.options.drawn). Higher is cleaner. Lower it first if the game slows down.") {
                    Picker("Sharpness", selection: $model.options.sharpness) { ForEach(Sharpness.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                fsr
                Switch(title: "Fill the MacBook screen", detail: "Uses a 16:10 picture, so there are no black bars.", on: $model.options.fillScreen)
                if Options.smallMemory() {
                    if model.options.wideCostsMemory {
                        note("On Series S this takes about 1.3 GB more memory, even in 720p. On a \(Options.macMemoryGB) GB Mac, turn it off if textures stay blurry or the game stutters.")
                    }
                    Switch(title: "Save memory", detail: "WinMac’s settings for 16 GB Macs. They free unused textures sooner and keep more recent ones ready.", on: $model.options.memorySaver)
                }
                Row(title: "Frame rate limit", detail: "The most frames the game may make. It doesn’t speed the game up: go above 30 only if your Mac already holds a steady 30.") {
                    Picker("Frame rate limit", selection: $model.options.frameLimit) { ForEach([30, 40, 60], id: \.self) { Text("\($0)").tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                if let old = installer.installed.winmac, Release.newer("0.1.12", than: old) {
                    note("WinMac \(old) doesn’t know this limit, so the game stays at 30. Update WinMac in Setup.")
                }
                Switch(title: "Frame generation", detail: "Shows a made-up frame between every two, so 30 looks closer to 60. Can leave ghosts behind cars and around wires. Needs macOS 26.", on: $model.options.frameGeneration)
                if model.options.frameGeneration { steady; redstone }
                Switch(title: "Anti-lag", detail: "Reads the controller and keys as late as possible, so the game reacts sooner.", on: $model.options.antiLag)
                if Options.hasSteadyRate(), !(model.options.fsr4 && model.fsrInstalled) {
                    Switch(title: "Calmer motion", detail: "Less grain and flicker while you drive or turn fast. Fast things get a little softer. Made for M5, and only works without FSR 4.", on: $model.options.calmMotion)
                }
                if let old = installer.installed.winmac, Release.newer("0.1.23", than: old) {
                    note("WinMac \(old) is too old for \(Options.hasSteadyRate() ? "the steady frame rate, calmer motion and anti-lag" : "anti-lag"). Update WinMac in Setup.")
                }
                Switch(title: "HDR", detail: "Brighter highlights on the XDR display. On M5 Macs it also takes most of the tearing out of frame generation. Turn it off if the picture freezes at the start.", on: $model.options.hdr)
                if model.options.hdr {
                    Row(title: "HDR brightness", detail: "Raise it if HDR looks too dark, lower it if white walls glow. Needs macOS 26.") {
                        Picker("HDR brightness", selection: $model.options.hdrWhite) {
                            Text("The game’s own").tag(Int?.none)
                            ForEach([150, 200, 250, 300, 350, 400, 450, 500], id: \.self) { Text("\($0) nits").tag(Int?.some($0)) }
                        }.labelsHidden().fixedSize()
                    }
                    Row(title: "Dark places in HDR", detail: "Makes nights and dark rooms easier to see. Needs macOS 26.") {
                        Picker("Dark places in HDR", selection: $model.options.hdrShadows) {
                            Text("As they are").tag(0.0); Text("Brighter").tag(1.0); Text("Much brighter").tag(2.0)
                        }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                }
                Row(title: "Object detail distance", detail: "How far away buildings and trees keep their detail. More costs speed.") {
                    Picker("Object detail distance", selection: $model.options.viewDistance) {
                        Text("Normal").tag(0.7); Text("Far").tag(0.85); Text("Farthest").tag(1.0)
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            Panel {
                Text("Screen effects").font(.headline)
                Switch(title: "Depth of field", detail: "Blurs the background in cutscenes and when you aim.", on: $model.options.depthOfField)
                Switch(title: "Motion blur", detail: "Smears fast movement on purpose. Turn it off for a crisper picture while driving.", on: $model.options.motionBlur)
                Switch(title: "Dark corners", detail: "The game’s vignette.", on: $model.options.vignette)
                Switch(title: "Heat shimmer", detail: "The wavy air over hot roads.", on: $model.options.heatHaze)
                Switch(title: "Frame rate counter", detail: "Shown in the top left corner of the game.", on: $model.options.counter)
            }
            Panel {
                Text("Fixes").font(.headline)
                Switch(title: "Coloured edges at night", detail: "Turn on if you see green or pink outlines in dark scenes.", on: $model.options.cleanEdges)
                Switch(title: "Lamps going dark", detail: "Turn on if lamps lose their light in square patches. Costs about 1 frame per second.", on: $model.options.lampFix)
            }
            Text("Changes apply the next time you start the game. Some need a few minutes of graphics preparation first. In the game, fn + F10 opens quick settings, and choices made there win over these.")
                .font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
        }
    }

    func card(_ symbol: String, _ title: String, _ detail: String, on: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: symbol).font(.system(size: 20))
                    Spacer()
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.pink : Theme.soft)
                }
                Text(title).font(.system(size: 17, weight: .semibold))
                Text(detail).font(.callout).foregroundStyle(Theme.soft).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.padding(16).frame(maxWidth: .infinity, minHeight: 138, alignment: .leading)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(on ? Theme.pink : .white.opacity(0.08), lineWidth: on ? 2 : 1))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var resolutionHint: String {
        let size = model.options.picture.size(fill: model.options.fillScreen), now = "\(size.width) × \(size.height)."
        if model.options.console != .seriesS { return "\(now) Higher is crisper and slower." }
        if !model.options.fillScreen { return "\(now) Series S can go up to 1440p when “Fill the MacBook screen” is on." }
        return model.options.picture == .p1440 ? "\(now) Crisper, and heavier. Set Sharpness to Fastest to keep most of the speed." : "\(now) 1440p is crisper and heavier."
    }

    @ViewBuilder private var steady: some View {
        if Options.hasSteadyRate() {
            Row(title: "Steady frame rate", detail: "Made for M5. Adds as many made-up frames as it takes to show this many a second. 60 is the best start. 80 and 120 need a 120 Hz screen.") {
                Picker("Steady frame rate", selection: $model.options.steadyRate) { ForEach(Options.steadyRates, id: \.self) { Text($0 == 0 ? "Off" : "\($0)").tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
        }
    }

    /// Who makes the frames.
    @ViewBuilder private var redstone: some View {
        let size = model.options.switches(fsrInstalled: model.fsrInstalled)["WINMAC_OUTPUT"] ?? ""
        if let step = model.redstoneStep {
            Row(title: "Setting up AMD Redstone", detail: step + ". You can use the other pages meanwhile.") { ProgressView().controlSize(.small) }
        } else if model.redstoneReady {
            Row(title: "Made by", detail: "AMD Redstone uses a neural network. " + (model.arm64 ? "The Neural Engine does most of its work." : "Under Rosetta the graphics chip does all of its work, which costs speed.")) {
                Picker("Made by", selection: $model.options.redstone) { Text("Apple MetalFX").tag(false); Text("AMD Redstone").tag(true) }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if model.options.redstone {
                if !Redstone.sizes.contains(size) { note("AMD Redstone doesn’t have this resolution, so MetalFX makes the frames.") }
                else if model.redstoneNeedsNeural {
                    Row(title: "Neural Engine", detail: "Has to be prepared once for each resolution, and again after a macOS update. Until then the graphics chip does the work.") {
                        Button("Prepare") { model.setUpRedstone() }.disabled(model.running || installer.busy)
                    }
                }
            }
        } else if Redstone.supported, FileManager.default.fileExists(atPath: Paths.winmac.appendingPathComponent(Redstone.script).path) {
            Row(title: "AMD Redstone", detail: "Another maker for these frames, with a neural network. Loads up to 40 MB from AMD and Khronos on GitHub. Works best with Native ARM64 Wine, which is on the Setup page.") {
                Button("Install") { model.setUpRedstone() }.disabled(model.running || installer.busy)
            }
        }
    }

    @ViewBuilder var fsr: some View {
        if let now = model.fsr {
            VStack(alignment: .leading, spacing: 8) {
                Row(title: "Installing FSR 4", detail: now.text + ". You can use the other pages meanwhile.") {
                    if let part = now.part { Text(part, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(Theme.soft) } else { ProgressView().controlSize(.small) }
                }
                if let part = now.part { ProgressView(value: part) }
            }
        } else if model.fsrInstalled {
            Switch(title: "FSR 4", detail: "Installed. Keeps thin things like wires and fences steady as you move. Off uses Apple’s MetalFX.", on: $model.options.fsr4)
        } else if model.metalToolchain || model.hasXcode {
            Row(title: "FSR 4", detail: "Keeps thin things like wires and fences steady as you move. A 31 MB download\(model.metalToolchain ? "" : ", plus Apple’s Metal toolchain").") {
                Button(model.fsrFailure == nil ? "Install" : "Try Again") { model.installFSR() }.disabled(model.running || installer.busy || Installed.winmacVersion() == nil)
            }
            if let why = model.fsrFailure { Text("The last try stopped: \(why)").font(.callout).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true) }
        } else {
            Row(title: "FSR 4", detail: "Needs Apple’s Xcode first. Until then the game uses Apple’s MetalFX.") {
                Button("Get Xcode") { NSWorkspace.shared.open(URL(string: "macappstore://apps.apple.com/app/id497799835")!) }
            }
        }
    }
}

// MARK: Controller

struct ControllerPage: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var pads: Pads
    @EnvironmentObject var switchPad: SwitchPad
    var sony: Bool { model.options.prompts == .playstation || (![.xbox, .nintendo].contains(model.options.prompts) && pads.list.contains(where: \.sony)) }

    private let foot: [(Glyph.Key, String)] = [
        (.a, "Jump"), (.x, "Melee, climb"), (.b, "Crouch, reload"), (.y, "Get in a vehicle"),
        (.l2, "Aim"), (.r2, "Shoot"), (.l1, "Weapon wheel"), (.r1, "Take cover"),
        (.l3, "Sprint"), (.r3, "Look behind"), (.sticks, "Focus"), (.right, "Interact"),
        (.up, "Phone"), (.view, "View"), (.menu, "Pause")
    ]
    private let car: [(Glyph.Key, String)] = [(.r2, "Accelerate"), (.l2, "Brake, reverse"), (.r1, "Shoot"), (.y, "Get out")]

    var body: some View {
        Scroller(title: "Controller") {
            Panel {
                if pads.list.isEmpty, !switchPad.settings.on {
                    Row(title: "No controller connected", detail: "Turn yours on, or pair it in Bluetooth settings.") {
                        Button("Bluetooth Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!) }
                    }
                }
                ForEach(pads.list) { pad in
                    Row(title: pad.name, detail: pad.battery.map { "Connected, \($0)% battery" } ?? "Connected") {
                        HStack(spacing: 16) {
                            if pad.haptics { Button("Test Vibration") { pads.buzz(pad.id) }.disabled(model.running) }
                            Image(systemName: pad.sony ? "playstation.logo" : "gamecontroller.fill").font(.system(size: 24)).foregroundStyle(Theme.pink)
                        }
                    }
                }
                if !pads.list.isEmpty || !switchPad.settings.on { Divider() }
                Row(title: "Buttons shown in the game", detail: "What you pick stays on screen whichever controller you hold.") {
                    Picker("Buttons shown in the game", selection: $model.options.prompts) { ForEach(Prompts.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                Switch(title: "Vibration", detail: "The game’s own vibration. WinMac hasn’t tested it on PlayStation controllers, so turn it off if yours acts up.", on: $model.options.vibration)
            }
            switchPanel
            map("On foot", foot)
            map("Driving", car)
            Text("Shows the game’s default button layout. If you change the layout inside the game, the game’s own menu is right.")
                .font(.callout).foregroundStyle(Theme.soft)
        }
        .onAppear { pads.read() }
    }

    /// The plugin comes in through WinMac's mods.
    private var padOn: Binding<Bool> {
        Binding(get: { switchPad.settings.on }, set: { on in
            switchPad.settings.on = on
            if on { model.options.useMods = true; model.options.prompts = .nintendo }
        })
    }

    @ViewBuilder private var switchPanel: some View {
        // Stays while it is on, so it can always be turned off.
        if model.options.prompts == .nintendo || switchPad.settings.on {
            Panel {
                Switch(title: "Switch 2 Pro Controller", detail: switchPad.status, on: padOn)
                if switchPad.settings.on {
                    if !model.options.useMods {
                        Row(title: "Mods are off", detail: "The controller reaches the game through a small plugin, so it needs “Use mods”.") { Button("Turn On Mods") { model.options.useMods = true }.disabled(model.running) }
                    }
                    if switchPad.state == .connected { Row(title: "Vibration", detail: "A short rumble.") { Button("Test Vibration") { switchPad.test() } } }
                    Divider()
                    back("Left back button (GL)", $switchPad.settings.left)
                    back("Right back button (GR)", $switchPad.settings.right)
                }
            }
        }
    }
    private func back(_ title: String, _ choice: Binding<PadSettings.Back>) -> some View {
        Row(title: title, detail: "Acts as") { Picker(title, selection: choice) { ForEach(PadSettings.Back.allCases) { Text($0.rawValue).tag($0) } }.labelsHidden().fixedSize() }
    }

    func map(_ title: String, _ rows: [(Glyph.Key, String)]) -> some View {
        Panel {
            Text(title).font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 12) {
                ForEach(rows, id: \.1) { key, action in
                    HStack(spacing: 12) {
                        Glyph(key: key, sony: sony, nintendo: model.options.prompts == .nintendo).frame(width: 74)
                        Text(action).fixedSize(horizontal: false, vertical: true)
                    }.accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: Saves

struct SavesPage: View {
    @EnvironmentObject var model: Model
    @State private var restoring: Backup?
    var body: some View {
        Scroller(title: "Saves") {
            Panel {
                Row(title: "Your saves", detail: model.lastSave.map { "Last saved \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Nothing saved yet") {
                    HStack {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Paths.saves]) }
                        Button("Import Save…", action: choose).disabled(model.running)
                        Button("Back Up Now") { model.backUp() }.disabled(model.running || model.lastSave == nil)
                    }
                }
                Text("Import Save takes one from VODKA: its 0009000000000001 folder, or a .7z or .zip of it.").font(.callout).foregroundStyle(Theme.soft)
                Switch(title: "Back up before every start", detail: "Keeps the 10 newest automatic copies. Backups you make yourself are never removed.", on: $model.options.autoBackup)
            }
            Panel {
                Text("Backups").font(.headline)
                if model.backups.isEmpty { Text("The first one is made when you next press Play.").foregroundStyle(Theme.soft) }
                ForEach(model.backups) { b in
                    Row(title: b.date.formatted(date: .abbreviated, time: .shortened), detail: b.url.lastPathComponent.hasSuffix("-auto") ? "Automatic" : "Made by you") {
                        Button("Restore…") { restoring = b }.disabled(model.running)
                    }
                }
            }
        }
        .onAppear { model.refresh() }
        .confirmationDialog("Go back to this backup?", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }), presenting: restoring) { b in
            Button("Restore") { model.restore(b) }
        } message: { b in Text("Your saves go back to \(b.date.formatted(date: .abbreviated, time: .shortened)). The current ones are backed up first.") }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.message = "Choose a save folder from VODKA, or a .7z or .zip of it"
        panel.allowedContentTypes = [.folder, .zip] + [UTType(filenameExtension: "7z")].compactMap { $0 }
        if panel.runModal() == .OK, let url = panel.url { model.importSave(from: url) }
    }
}
