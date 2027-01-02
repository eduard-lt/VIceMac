import Charts
import SwiftUI

/// How the last times of playing went.
struct HistoryPage: View {
    @EnvironmentObject var model: Model
    @AppStorage("recordSessions") private var record = true
    @State private var picked: Date?
    @State private var deleting: Session?
    @State private var saving: Session?
    @State private var name = ""

    private var shown: Session? { model.sessions.first { $0.id == picked } ?? model.sessions.first }

    var body: some View {
        Scroller(title: "History") {
            if let shown { Panel { details(shown) } }
            Panel { list }
            Panel {
                Switch(title: "Keep a history", detail: "Reads the game’s own log after you quit, and the temperature every 10 seconds while you play. The last \(Session.kept) are kept. VIceMac has to stay open while you play.", on: $record)
            }
            Text("These are the frames the game really draws, without the made-up ones. Menus, cutscenes and loading count too, so use the Benchmark page to compare settings.")
                .font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { model.sessions = Session.all() }
        .confirmationDialog("Move this session to the Trash?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { s in
            Button("Move to Trash", role: .destructive) { model.remove(s) }
        } message: { s in Text(title(s)) }
        .alert("Save as profile", isPresented: Binding(get: { saving != nil }, set: { if !$0 { saving = nil } }), presenting: saving) { s in
            TextField("Name", text: $name)
            Button("Save") { model.saveProfile(name, options: s.options) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Keeps the picture and advanced settings of this session.") }
    }

    private func title(_ s: Session) -> String { s.start.formatted(date: .abbreviated, time: .shortened) }
    private func length(_ s: Session) -> String { Duration.seconds(s.seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) }

    @ViewBuilder private func details(_ s: Session) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 22) {
            VStack(alignment: .leading, spacing: 2) { Text(title(s)).font(.headline); Text(length(s)).font(.callout).foregroundStyle(Theme.soft) }
            Spacer()
            number(String(format: "%.1f", s.fps), "average fps")
            number(s.low.map { String(format: "%.1f", $0) }, "1% low").help("In a typical moment, 99 of 100 frames come at least this fast")
            number("\(s.stutters)", "stutters").help("Frames that took longer than a tenth of a second, loading included")
            number(s.hottest.map { String(format: "%.0f°", $0) }, "hottest").help("The hottest spot on the chip, in Celsius")
        }.accessibilityElement(children: .combine)
        Chart(s.speeds, id: \.at) { LineMark(x: .value("Minutes", $0.at / 60), y: .value("Frames per second", $0.fps)).foregroundStyle(Theme.pink) }
            .chartYScale(domain: .automatic(includesZero: true)).chartXScale(domain: 0...max(1, s.seconds / 60))
            .chartXAxisLabel("Minutes").chartYAxisLabel("Frames per second").frame(height: 180).accessibilityLabel("Frames per second while playing")
        let heats = s.heats.filter { $0.celsius != nil }
        if heats.count > 1 {
            Chart(heats, id: \.at) { LineMark(x: .value("Minutes", $0.at / 60), y: .value("Celsius", $0.celsius ?? 0)).foregroundStyle(Theme.orange) }
                .chartYScale(domain: .automatic(includesZero: false)).chartXScale(domain: 0...max(1, s.seconds / 60))
                .chartXAxisLabel("Minutes").chartYAxisLabel("Chip, °C").frame(height: 120).accessibilityLabel("Chip temperature while playing")
        }
        if s.hotShare > 0 {
            Label("Your Mac slowed down to cool off for about \(max(1, Int((s.hotShare * 100).rounded())))% of this session. A lower resolution or sharpness helps, and so does good airflow.", systemImage: "thermometer.high")
                .foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
        }
        Text(s.summary).font(.callout).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
    }

    private func number(_ value: String?, _ name: String) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(value ?? "–").font(.system(size: 24, weight: .bold)).monospacedDigit()
            Text(name).font(.caption).foregroundStyle(Theme.soft)
        }.frame(minWidth: 76, alignment: .trailing)
    }

    @ViewBuilder private var list: some View {
        Text("Play sessions").font(.headline)
        if model.sessions.isEmpty { Text(record ? "Nothing yet. Play for a bit, and it shows up here after you quit." : "The history is off.").foregroundStyle(Theme.soft) }
        ForEach(model.sessions) { s in
            HStack(spacing: 12) {
                Button { picked = s.id } label: {
                    Row(title: title(s), detail: [length(s), s.winmac.map { "WinMac \($0)" }, s.summary].compactMap { $0 }.joined(separator: " · ")) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(String(format: "%.1f fps", s.fps)).monospacedDigit()
                            if let hot = s.hottest { Text(String(format: "%.0f °C", hot)).font(.caption).monospacedDigit().foregroundStyle(Theme.soft) }
                        }
                    }.padding(8).background(s.id == shown?.id ? Theme.well : .clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(s.id == shown?.id ? .isSelected : [])
                Menu {
                    Button("Use These Settings") { model.use(Profile(name: "", options: s.options).applied(to: model.options)) }.disabled(model.running)
                    Button("Save as Profile…") { name = title(s); saving = s }
                    Divider()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([s.url]) }
                    Button("Move to Trash…", role: .destructive) { deleting = s }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Options for \(title(s))")
            }
        }
    }
}
