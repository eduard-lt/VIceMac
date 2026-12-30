import Charts
import SwiftUI

struct BenchmarkPage: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var installer: Installer
    @State private var scenes: [BenchScene] = []
    @State private var scene: BenchScene?
    @State private var offline = false
    @State private var picked: [String] = []
    @State private var deleting: BenchRun?
    @State private var saving: BenchRun?
    @State private var name = ""
    @State private var byDate = true
    @State private var knobs: [Knob] = []

    /// In the order they were picked.
    private var chosen: [BenchRun] { picked.compactMap { id in model.benchRuns.first { $0.id == id } } }
    private var history: [BenchRun] { byDate ? model.benchRuns : model.benchRuns.sorted { ($0.fps ?? 0) > ($1.fps ?? 0) } }
    private let colours = [Theme.pink, Theme.orange]

    var body: some View {
        Scroller(title: "Benchmark") {
            Panel { start }
            if !chosen.isEmpty { Panel { results } }
            Panel { list }
            Text("Frame generation isn’t counted: these are the frames the game really draws. The first run after a change is often slower, so run it twice.")
                .font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
        }
        .task { await look() }
        .onAppear { knobs = Knob.load(); model.benchRuns = BenchRun.all(); if picked.isEmpty { pickNewest() } }
        .onChange(of: model.benchRuns) { old, new in if new.count > old.count { pickNewest() } }
        .confirmationDialog("Move this run to the Trash?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { run in
            Button("Move to Trash", role: .destructive) { model.remove(run) }
        } message: { run in Text(run.title) }
        .alert("Save as profile", isPresented: Binding(get: { saving != nil }, set: { if !$0 { saving = nil } }), presenting: saving) { run in
            TextField("Name", text: $name)
            Button("Save") { model.saveProfile(name, options: run.options) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Keeps the picture and advanced settings of this run.") }
    }

    private func look() async {
        do { scenes = try await BenchScene.list(); offline = false } catch { offline = !Task.isCancelled }
        if !scenes.contains(where: { $0 == scene }) { scene = scenes.first }
    }
    private func pickNewest() { picked = model.benchRuns.first.map { [$0.id] } ?? [] }

    @ViewBuilder private var start: some View {
        if let now = model.bench {
            Row(title: "Running", detail: now.text + ".") {
                Button("Stop") { model.stopBenchmark() }.disabled(now.stopping)
            }
            if let part = now.part { ProgressView(value: part) } else { ProgressView().progressViewStyle(.linear) }
        } else {
            Row(title: "Test your settings", detail: "The game plays the same route by itself, measures the speed and closes. It uses a copy of your saves and leaves mods out. You need one save in free play.") {
                Button("Start") { if let scene { model.benchmark(scene) } }.controlSize(.large).buttonStyle(.borderedProminent)
                    .disabled(scene == nil || model.running || installer.busy || model.problem != nil)
            }
            Divider()
            if offline {
                Row(title: "Route", detail: "WinMac’s server can’t be reached, and the routes come from there.") { Button("Try Again") { Task { await look() } } }
            } else {
                Row(title: "Route", detail: scene.map { "\($0.detail ?? "") \($0.seconds) seconds, plus loading." } ?? "Looking for routes…") {
                    Picker("Route", selection: $scene) { ForEach(scenes) { Text($0.name).tag(BenchScene?.some($0)) } }.labelsHidden().fixedSize().disabled(scenes.isEmpty)
                }
            }
            Row(title: "Settings", detail: model.options.summary(fsrInstalled: model.fsrInstalled)) { ProfileMenu() }
        }
    }

    @ViewBuilder private var results: some View {
        ForEach(Array(chosen.enumerated()), id: \.element.id) { n, run in
            HStack(alignment: .firstTextBaseline, spacing: 22) {
                Label { Text(run.title).font(.headline).lineLimit(1) } icon: { Image(systemName: n == 0 ? "circle.fill" : "diamond.fill").foregroundStyle(colours[n]) }
                Spacer()
                number(run.fps, "average fps")
                number(run.low, "1% low").help("99 of 100 frames come at least this fast")
                number(run.result.windows?.fps_min, "slowest 5 s").help("Average fps in the slowest five seconds")
                number(run.result.windows?.gpu_ms_mean, "GPU ms").help("How long the graphics chip works on a frame. Lower is faster")
                number(run.result.windows?.hitches.map(Double.init), "stutters", digits: 0).help("Frames that took longer than a tenth of a second")
            }.accessibilityElement(children: .combine)
            if run.fps == nil { Text("No score. \(run.result.reasons?.first ?? "The run was disturbed or stopped early").").font(.callout).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true) }
        }
        Chart {
            ForEach(Array(chosen.enumerated()), id: \.element.id) { n, run in
                ForEach(run.points, id: \.time) { p in
                    LineMark(x: .value("Seconds", p.time), y: .value("Frames per second", p.fps), series: .value("Run", run.id))
                        .foregroundStyle(colours[n]).lineStyle(StrokeStyle(lineWidth: 2.5, dash: n == 0 ? [] : [6, 4]))
                }
            }
        }
        .chartYScale(domain: .automatic(includesZero: true)).chartXAxisLabel("Seconds").chartYAxisLabel("Frames per second")
        .frame(height: 200).accessibilityLabel("Frames per second along the route")
        if chosen.count == 2 { Text(BenchRun.compare(chosen[0], chosen[1])).font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true); changes }
        else if model.benchRuns.count > 1 { Text("Pick a second run below to compare.").font(.callout).foregroundStyle(Theme.soft) }
    }

    /// What was different between the two runs.
    @ViewBuilder private var changes: some View {
        if let all = BenchChange.between(chosen[0], chosen[1], knobs: knobs) {
            if all.isEmpty { Text("Both runs used the same settings.").font(.callout).foregroundStyle(Theme.soft) }
            else {
                Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 6) {
                    GridRow {
                        Text("What’s different").font(.headline)
                        ForEach(0..<2, id: \.self) { n in Image(systemName: n == 0 ? "circle.fill" : "diamond.fill").foregroundStyle(colours[n]).accessibilityLabel(chosen[n].title) }
                    }
                    ForEach(all) { c in GridRow { Text(c.name).foregroundStyle(Theme.soft); Text(c.a); Text(c.b) } }
                }
            }
        } else { Text("One of these runs didn’t keep its settings.").font(.callout).foregroundStyle(Theme.soft) }
    }

    private func number(_ value: Double?, _ name: String, digits: Int = 1) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(value.map { String(format: "%.\(digits)f", $0) } ?? "–").font(.system(size: 24, weight: .bold)).monospacedDigit()
            Text(name).font(.caption).foregroundStyle(Theme.soft)
        }.frame(minWidth: 76, alignment: .trailing)
    }

    @ViewBuilder private var list: some View {
        HStack {
            Text("History").font(.headline)
            Spacer()
            if model.benchRuns.count > 1 {
                Picker("Order", selection: $byDate) { Text("Newest").tag(true); Text("Fastest").tag(false) }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
        }
        if model.benchRuns.isEmpty { Text("Nothing measured yet.").foregroundStyle(Theme.soft) }
        ForEach(history) { run in
            HStack(spacing: 14) {
                Toggle(run.title, isOn: Binding(get: { picked.contains(run.id) }, set: { on in
                    picked.removeAll { $0 == run.id }
                    // Two fit side by side. A third takes the place of the one picked last.
                    if on { picked = Array(picked.prefix(1)) + [run.id] }
                })).labelsHidden().toggleStyle(.checkbox)
                Row(title: run.title, detail: details(run)) {
                    HStack(spacing: 12) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(run.fps.map { String(format: "%.1f fps", $0) } ?? "No score").monospacedDigit().foregroundStyle(run.fps == nil ? Theme.soft : .white)
                            if run.fps != nil, let low = run.low { Text(String(format: "1%% low %.1f", low)).font(.caption).monospacedDigit().foregroundStyle(Theme.soft) }
                        }
                        Menu {
                            if let options = run.options {
                                Button("Use These Settings") { model.use(Profile(name: "", options: options).applied(to: model.options)) }.disabled(model.running)
                                Button("Save as Profile…") { name = run.title; saving = run }
                                Divider()
                            }
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([run.url]) }
                            Button("Move to Trash…", role: .destructive) { deleting = run }
                        } label: { Image(systemName: "ellipsis.circle") }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Options for \(run.title)")
                    }
                }
            }
        }
    }

    private func details(_ run: BenchRun) -> String {
        [run.date?.formatted(date: .abbreviated, time: .shortened), run.result.scene?.name, run.result.app_version.map { "WinMac \($0)" }, run.result.comment]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
