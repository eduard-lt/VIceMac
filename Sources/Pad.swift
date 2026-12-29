import CoreHaptics
import GameController
import SwiftUI

/// The controllers macOS sees right now.
@MainActor
final class Pads: ObservableObject {
    struct Pad: Identifiable { let id: ObjectIdentifier; let name: String; let sony: Bool; let battery: Int?; let haptics: Bool }
    @Published var list: [Pad] = []
    private var timer: Timer?

    init() {
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.read() } }
        }
        GCController.startWirelessControllerDiscovery {}
        // Battery levels change without a notification.
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in Task { @MainActor in self?.read() } }
        read()
    }

    private var engine: CHHapticEngine?

    /// A short rumble, to show that macOS can move this controller's motors.
    func buzz(_ id: ObjectIdentifier) {
        guard let pad = GCController.controllers().first(where: { ObjectIdentifier($0) == id }),
              let engine = pad.haptics?.createEngine(withLocality: .default) else { return }
        self.engine = engine
        do {
            try engine.start()
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                .init(parameterID: .hapticIntensity, value: 0.8), .init(parameterID: .hapticSharpness, value: 0.4)
            ], relativeTime: 0, duration: 0.6)
            try engine.makePlayer(with: CHHapticPattern(events: [event], parameters: [])).start(atTime: CHHapticTimeImmediate)
        } catch { NSSound.beep() }
        // Let go of the motors, so the game can have them.
        Task { try? await Task.sleep(for: .seconds(1.2)); try? await engine.stop(); if self.engine === engine { self.engine = nil } }
    }

    func read() {
        list = GCController.controllers().map { c in
            let sony = c.productCategory.localizedCaseInsensitiveContains("dual")
            let level = c.battery.flatMap { $0.batteryLevel > 0 ? Int(($0.batteryLevel * 100).rounded()) : nil }
            return Pad(id: ObjectIdentifier(c), name: sony ? c.productCategory : (c.vendorName ?? c.productCategory), sony: sony, battery: level, haptics: c.haptics != nil)
        }
    }
}

/// One button, drawn the way it looks on the chosen pad.
struct Glyph: View {
    enum Key: String { case a, b, x, y, l1, r1, l2, r2, l3, r3, view, menu, up, down, left, right, sticks }
    let key: Key
    let sony: Bool
    var nintendo = false

    var name: String {
        if nintendo, let own = [Key.a: "B", .b: "A", .x: "Y", .y: "X", .l1: "L", .r1: "R", .l2: "ZL", .r2: "ZR", .view: "−", .menu: "+"][key] { return own }
        return switch key {
        case .a: sony ? "Cross" : "A"
        case .b: sony ? "Circle" : "B"
        case .x: sony ? "Square" : "X"
        case .y: sony ? "Triangle" : "Y"
        case .l1: sony ? "L1" : "LB"
        case .r1: sony ? "R1" : "RB"
        case .l2: sony ? "L2" : "LT"
        case .r2: sony ? "R2" : "RT"
        case .l3: "L3"
        case .r3: "R3"
        case .view: sony ? "Share" : "View"
        case .menu: sony ? "Options" : "Menu"
        case .up: "D-pad up"
        case .down: "D-pad down"
        case .left: "D-pad left"
        case .right: "D-pad right"
        case .sticks: "L3 + R3"
        }
    }

    private var face: (symbol: String?, color: Color)? {
        if nintendo, [.a, .b, .x, .y].contains(key) { return (nil, .white) }
        return switch key {
        case .a: sony ? ("xmark", Color(red: 0.55, green: 0.70, blue: 0.98)) : (nil, Color(red: 0.45, green: 0.80, blue: 0.40))
        case .b: sony ? ("circle", Color(red: 1.0, green: 0.45, blue: 0.45)) : (nil, Color(red: 0.95, green: 0.38, blue: 0.35))
        case .x: sony ? ("square", Color(red: 0.95, green: 0.60, blue: 0.85)) : (nil, Color(red: 0.35, green: 0.62, blue: 0.98))
        case .y: sony ? ("triangle", Color(red: 0.35, green: 0.85, blue: 0.70)) : (nil, Color(red: 0.98, green: 0.80, blue: 0.30))
        default: nil
        }
    }

    var body: some View {
        Group {
            if let face {
                ZStack {
                    Circle().fill(Theme.well)
                    Circle().strokeBorder(.white.opacity(0.16))
                    if let s = face.symbol { Image(systemName: s).font(.system(size: 13, weight: .bold)).foregroundStyle(face.color) }
                    else { Text(name).font(.system(size: 14, weight: .bold)).foregroundStyle(face.color) }
                }.frame(width: 30, height: 30)
            } else if let arrow = [Key.up: "dpad.up.filled", .down: "dpad.down.filled", .left: "dpad.left.filled", .right: "dpad.right.filled"][key] {
                Image(systemName: arrow).font(.system(size: 23)).foregroundStyle(.white.opacity(0.9)).frame(width: 30, height: 30)
            } else {
                Text(name).font(.system(size: 12, weight: .bold)).padding(.horizontal, 9).frame(minWidth: 38, minHeight: 28)
                    .background(Theme.well, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.16)))
            }
        }
        .accessibilityElement().accessibilityLabel(name)
    }
}
