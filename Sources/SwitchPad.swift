import AppKit
import CoreBluetooth
import Foundation
import GameController
import IOKit.hid
import simd

// The Switch 2 Pro Controller, read by VIceMac itself: macOS doesn't know it. VIceMac's plugin (Plugin/pad.c) hands what
// it reads to the game, so there is no driver and nothing to allow but Bluetooth.
//
// How the controller talks is known from Switch 2 Mac (https://github.com/vizzerx/switch-2-mac, MIT, © 2026 Aurélien
// Desert), ndeadly/switch2_controller_research and SDL (zlib). The notices are in LICENSE-THIRD-PARTY.

/// The player's choices for it.
struct PadSettings: Codable, Equatable {
    enum Gyro: String, Codable, CaseIterable, Identifiable {
        case off = "Off", aiming = "While aiming", always = "Always"
        var id: String { rawValue }
    }
    /// What a back button can stand for.
    enum Back: String, Codable, CaseIterable, Identifiable {
        case none = "Nothing", l3 = "Left stick press", r3 = "Right stick press", b = "B", a = "A", y = "Y", x = "X", l = "L", r = "R", up = "D-pad up", right = "D-pad right"
        var id: String { rawValue }
        var bits: UInt16 {
            switch self { case .none: 0; case .l3: 0x40; case .r3: 0x80; case .b: 0x1000; case .a: 0x2000; case .y: 0x4000; case .x: 0x8000; case .l: 0x100; case .r: 0x200; case .up: 0x1; case .right: 0x8 }
        }
    }
    var on = false
    var gyro = Gyro.off
    /// Degrees the view turns for each degree of the controller.
    var speed = 1.5
    var flipVertical = false
    var left = Back.l3, right = Back.b
}

/// One moment of the controller.
struct PadReading: Equatable {
    /// XInput's bits. By place, as the game expects: the lower button is XInput's A, which is B on this controller.
    var buttons: UInt16 = 0
    var backLeft = false, backRight = false
    var zl = false, zr = false
    /// Raw, 0 to 4095: left x and y, right x and y.
    var sticks: [UInt16] = [2048, 2048, 2048, 2048]
    /// Degrees per second about right, up and towards the player, and the pull of gravity on the same axes.
    var turn: SIMD3<Double>?, up: SIMD3<Double>?

    private static func pair(_ b: ArraySlice<UInt8>) -> [UInt16] {
        let b = Array(b)
        return [UInt16(b[0]) | UInt16(b[1] & 0x0F) << 8, UInt16(b[1] >> 4) | UInt16(b[2]) << 4]
    }

    /// Input report 5, the one with motion in it. Nil when it is too short.
    init?(_ b: [UInt8]) {
        guard b.count >= 16 else { return nil }
        // From the lowest bit up. Nil is a button of a Joy-Con, or one the game has no use for.
        let meaning: [[UInt16?]] = [
            [0x4000, 0x8000, 0x1000, 0x2000, nil, nil, 0x200, nil],  // Y X B A, R ZR
            [0x20, 0x10, 0x80, 0x40],                                // − + and the sticks
            [0x2, 0x1, 0x8, 0x4, nil, nil, 0x100, nil],              // down up right left, L ZL
        ]
        for (at, bits) in meaning.enumerated() { for (n, bit) in bits.enumerated() where b[4 + at] & 1 << UInt8(n) != 0 { buttons |= bit ?? 0 } }
        zr = b[4] & 0x80 != 0; zl = b[6] & 0x80 != 0
        backRight = b[7] & 1 != 0; backLeft = b[7] & 2 != 0
        sticks = Self.pair(b[10..<13]) + Self.pair(b[13..<16])
        guard b.count >= 0x3C, b[0x30..<0x3C].contains(where: { $0 != 0 }) else { return }
        func axis(_ at: Int) -> Double { Double(Int16(bitPattern: UInt16(b[at]) | UInt16(b[at + 1]) << 8)) / 32767 }
        up = SIMD3(axis(0x30), axis(0x34), -axis(0x32)) * 8
        turn = SIMD3(axis(0x36), axis(0x3A), -axis(0x38)) * 2000
    }
}

/// The factory's measurements of one stick: middle, way up, way down, for x and y.
struct StickRange: Equatable {
    var middle = SIMD2(2048.0, 2048), above = SIMD2(1600.0, 1600), below = SIMD2(1600.0, 1600)
    init() {}
    /// Nil when the block is blank or makes no sense.
    init?(_ b: [UInt8]) {
        guard b.count >= 9 else { return nil }
        func pair(_ i: Int) -> SIMD2<Double> { SIMD2(Double(UInt16(b[i]) | UInt16(b[i + 1] & 0x0F) << 8), Double(UInt16(b[i + 1] >> 4) | UInt16(b[i + 2]) << 4)) }
        middle = pair(0); above = pair(3); below = pair(6)
        guard [middle.x, middle.y].allSatisfy({ (1200..<2900).contains($0) }), [above.x, above.y, below.x, below.y].allSatisfy({ (600...2048).contains($0) }) else { return nil }
    }
    func value(_ x: UInt16, _ y: UInt16) -> SIMD2<Double> {
        let d = SIMD2(Double(x), Double(y)) - middle
        return SIMD2(d.x / (d.x < 0 ? below.x : above.x), d.y / (d.y < 0 ? below.y : above.y)).clamped(lowerBound: SIMD2(-1, -1), upperBound: SIMD2(1, 1))
    }
}

/// Turns the controller's motion into how far the view has turned so far, in degrees: left and up are positive, as in the game.
struct GyroAim {
    private(set) var yaw = 0.0, pitch = 0.0
    private var up = SIMD3(0.0, 1, 0)
    private var drift = SIMD3<Double>()
    // The last two seconds or less, to notice a controller lying still.
    private var since = 0.0, count = 0.0, sum = SIMD3<Double>(), low = SIMD3<Double>(), high = SIMD3<Double>()
    private(set) var last: Double?
    /// Degrees a second. From here to twice as much, smoothing gives way.
    private static let trembling = 8.0
    private var rate = SIMD2<Double>(), slow = SIMD2<Double>()

    mutating func add(turn: SIMD3<Double>, up now: SIMD3<Double>, at time: Double, speed: Double, flip: Bool) {
        // What the gyroscope reads while the controller lies still for two seconds is drift. Hands always move more.
        if count == 0 { since = time; sum = .zero; low = turn; high = turn }
        low = simd_min(low, turn); high = simd_max(high, turn); sum += turn; count += 1
        if simd_reduce_max(high - low) > 2 { count = 0 }
        else if time - since >= 2 {
            let mean = sum / count
            if count >= 20, simd_reduce_max(simd_abs(mean)) < 5 { drift = mean }
            count = 0
        }
        defer { last = time }
        // A gap means the radio dropped out: nothing is known about the turn in it.
        guard let last, time > last, time - last < 0.1 else { rate = .zero; slow = .zero; return }
        // Gravity, smoothed, so that shaking doesn't tilt the idea of up. Turning about it is turning the view, however the controller is held.
        let pull = simd_length(now)
        if pull > 0.5, pull < 1.5 { up = simd_normalize(up + (now / pull - up) * 0.02) }
        let real = turn - drift
        func steady(_ v: Double) -> Double { v * min(1, abs(v) / 1.5) }  // below 1.5 degrees a second a hand only trembles
        let hand = SIMD2(steady(simd_dot(real, up)), steady(real.x))
        // A view that trembles with the hand makes every outline in the game's picture sparkle. So the slow part of the turn is
        // spread over a tenth of a second or so, which loses none of it, and a real turn goes straight through.
        let direct = min(1, max(0, (simd_length(hand) - Self.trembling) / Self.trembling))
        slow += (hand * (1 - direct) - slow) * (1 - exp(-(time - last) / 0.12))
        rate = (hand * direct + slow) * SIMD2(1, flip ? -1 : 1) * speed
        yaw += rate.x * (time - last)
        pitch += rate.y * (time - last)
    }

    /// Where it has got to by now. Readings come every 15 ms, so one frame of the game would find two new ones and the next only one, and the view would jerk.
    func now(_ time: Double) -> (yaw: Double, pitch: Double) {
        guard let last else { return (yaw, pitch) }
        let gone = min(max(0, time - last), 0.02)
        return (yaw + rate.x * gone, pitch + rate.y * gone)
    }
}

/// The file the plugin and VIceMac both have in memory. The same layout as `struct shared` in Plugin/pad.c.
final class PadFile {
    static let name = "vicemac-pad.bin", plugin = "vicemac-pad.asi"
    private let memory: UnsafeMutableRawPointer
    private var beat: UInt32 = 0

    init?(in folder: URL) {
        let path = folder.appendingPathComponent(Self.name).path
        let fd = open(path, O_RDWR | O_CREAT, 0o644)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        // Never replaced while it exists: a running game holds this very file.
        guard ftruncate(fd, 4096) == 0, let m = mmap(nil, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0), m != MAP_FAILED else { return nil }
        memory = m
        write(connected: false, .init(count: 12))
    }
    deinit { memory.storeBytes(of: 0, toByteOffset: 8, as: UInt32.self); munmap(memory, 4096) }

    func write(connected: Bool, _ pad: Data) {
        pad.prefix(12).withUnsafeBytes { memory.advanced(by: 12).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        beat &+= 1
        memory.storeBytes(of: connected ? 1 : 0, toByteOffset: 8, as: UInt32.self)
        memory.storeBytes(of: beat, toByteOffset: 4, as: UInt32.self)
        memory.storeBytes(of: 0x3144_5056, toByteOffset: 0, as: UInt32.self)
    }
    /// What the game asks of the heavy and the light motor, 0 to 1.
    var rumble: (low: Double, high: Double) {
        let v = memory.load(fromByteOffset: 24, as: UInt32.self)
        return (Double(v & 0xFFFF) / 65535, Double(v >> 16) / 65535)
    }
    func clearRumble() { memory.storeBytes(of: 0, toByteOffset: 24, as: UInt32.self) }

    /// XINPUT_GAMEPAD.
    static func gamepad(_ r: PadReading, left: StickRange, right: StickRange, _ s: PadSettings) -> Data {
        let l = left.value(r.sticks[0], r.sticks[1]), rr = right.value(r.sticks[2], r.sticks[3])
        let bits = r.buttons | (r.backLeft ? s.left.bits : 0) | (r.backRight ? s.right.bits : 0)
        var d = Data([UInt8(bits & 0xFF), UInt8(bits >> 8), r.zl ? 255 : 0, r.zr ? 255 : 0])
        for v in [l.x, l.y, rr.x, rr.y] { withUnsafeBytes(of: Int16((v * 32767).rounded()).littleEndian) { d.append(contentsOf: $0) } }
        return d
    }

    /// Puts the plugin and an empty file into the mods folder.
    static func place(in folder: URL = Mod.folder) throws {
        let fm = FileManager.default, target = folder.appendingPathComponent(plugin), data = Data(base64Encoded: PadPlugin.base64)!
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try? fm.removeItem(at: target.appendingPathExtension("off"))
        if (try? Data(contentsOf: target)) != data { try data.write(to: target, options: .atomic) }
        let file = folder.appendingPathComponent(name)
        if !fm.fileExists(atPath: file.path) { try Data(count: 4096).write(to: file) }
    }
    static func remove(from folder: URL = Mod.folder) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(plugin)) }
}

/// The two motors' strengths as the controller wants them. The encoding, frequencies and the limit are SDL's.
enum PadRumble {
    /// SDL: more might damage the controller.
    static let limit = 29000.0
    static func report(low: Double, high: Double, count: UInt8) -> Data {
        let l = UInt16(min(1, max(0, low)) * limit), h = UInt16(min(1, max(0, high)) * limit), lf: UInt16 = 0x112, hf: UInt16 = 0x187
        let side = [0x50 | count & 0x0F, UInt8(hf & 0xFF), UInt8((h >> 4) & 0xFC | hf >> 8 & 3), UInt8((h >> 12 | lf << 4) & 0xFF), UInt8(l & 0xC0 | lf >> 4 & 0x3F), UInt8(l >> 8)]
        var r = Data(count: 42)
        r.replaceSubrange(1..<7, with: side); r.replaceSubrange(17..<23, with: side)
        return r
    }
}

/// Finds the controller over Bluetooth, sets it up and passes everything on. All of it runs on `queue`.
final class SwitchLink: NSObject, @unchecked Sendable, CBCentralManagerDelegate, CBPeripheralDelegate {
    enum State: Equatable, Sendable { case off, waiting, wantsSync, connecting, connected, blocked(String) }

    private static let motion = CBUUID(string: "ab7de9be-89fe-49ad-828f-118f09df7fd2")
    private static let command = CBUUID(string: "649d4ac9-8eb7-4e6c-af44-1ea54fe5f005")
    private static let answer = CBUUID(string: "c765a961-d9d8-4d36-a20a-5315b111836a")
    private static let rumble = CBUUID(string: "cc483f51-9258-427d-a939-630c31f72b05")
    private static let leftStick: UInt32 = 0x130A8, rightStick: UInt32 = 0x130E8

    private let queue = DispatchQueue(label: "switch-pad", qos: .userInteractive)
    private let folder: URL
    private let changed: @Sendable (State) -> Void
    private var central: CBCentralManager?
    private var pad: CBPeripheral?
    private var found: [CBUUID: CBCharacteristic] = [:]
    private var left = 0
    private var state = State.off { didSet { if state != oldValue { changed(state) } } }
    private var settings = PadSettings()
    private var file: PadFile?
    private var leftRange = StickRange(), rightRange = StickRange()
    private var aim = GyroAim()
    private var steps: [[UInt8]] = []
    private var timer: DispatchWorkItem?
    private var motors: DispatchSourceTimer?
    private var stops = 0, count: UInt8 = 0
    private var testUntil = Date.distantPast
    private var writer: DispatchSourceTimer?, zl = false
    /// Without it macOS slows VIceMac down once the game is in front.
    private var awake: NSObjectProtocol?
    private var hid: IOHIDManager?, newest: [UInt8] = [], heard = 0.0, asked = 0.0
    /// When the right stick was last pushed. The mod sets the view, which would undo the stick's own turning, so the stick goes first.
    private var steered = 0.0

    init(folder: URL = Mod.folder, changed: @escaping @Sendable (State) -> Void) { self.folder = folder; self.changed = changed }

    func use(_ new: PadSettings) {
        queue.async { [self] in
            let before = settings
            settings = new
            if new.on != before.on { if new.on { start() } else { stop(); PadFile.remove(from: folder) } }
            if new.gyro == .off { writer?.cancel(); writer = nil; if let hid { IOHIDManagerCancel(hid) }; hid = nil }
            if new.gyro != before.gyro { writeAim() }
            if new.gyro != .off { openPro() }
        }
    }
    func test() { queue.async { [self] in testUntil = Date().addingTimeInterval(0.6) } }
    /// Lets go of the controller and the file before VIceMac quits.
    func close() { queue.sync { settings.gyro = .off; writer?.cancel(); writer = nil; stop(); if let hid { IOHIDManagerCancel(hid) }; hid = nil } }

    /// Motion from a controller macOS knows by itself: an older Switch Pro, a PlayStation one or a copy of them. The game
    /// gets its buttons without VIceMac, so only the aim is passed on.
    func listen(to c: GCController, _ on: Bool) {
        guard let m = c.motion else { return }
        if m.sensorsRequireManualActivation { m.sensorsActive = on }
        c.handlerQueue = queue
        m.valueChangedHandler = !on ? nil : { [weak self, weak c] m in
            guard let self, state != .connected, settings.gyro != .off, ProcessInfo.processInfo.systemUptime - heard > 1 else { return }
            zl = c?.extendedGamepad?.leftTrigger.isPressed ?? false
            if let s = c?.extendedGamepad?.rightThumbstick { steer(SIMD2(Double(s.xAxis.value), Double(s.yAxis.value))) }
            let (turn, up) = Self.axes(m.rotationRate, m.acceleration)
            follow(turn, up)
        }
    }
    /// Apple's axes are right, away from the player and up, in radians, with gravity pointing down.
    static func axes(_ r: GCRotationRate, _ a: GCAcceleration) -> (turn: SIMD3<Double>, up: SIMD3<Double>) {
        (SIMD3(r.x, r.z, -r.y) * (180 / .pi), SIMD3(-a.x, -a.z, a.y))
    }

    // MARK: The first Switch Pro Controller

    /// macOS knows this one, but after it reconnects while Steam or the game has it open too, macOS can hand out nothing but
    /// zeros for its motion. The controller's own reports are still right, so they are read here. Everyone can read along.
    private func openPro() {
        guard hid == nil, Paths.env["VICEMAC_PAGE"] == nil else { return }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(m, [kIOHIDVendorIDKey: 0x057E, kIOHIDProductIDKey: 0x2009] as CFDictionary)
        IOHIDManagerRegisterInputReportCallback(m, { me, _, sender, _, _, bytes, count in
            guard let me else { return }
            Unmanaged<SwitchLink>.fromOpaque(me).takeUnretainedValue().heardPro(Array(UnsafeBufferPointer(start: bytes, count: count)), sender)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerSetDispatchQueue(m, queue)
        IOHIDManagerSetCancelHandler(m) { _ = m }  // it may only go once it has stopped
        IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerActivate(m)
        hid = m
    }

    private func heardPro(_ b: [UInt8], _ sender: UnsafeMutableRawPointer?) {
        guard state != .connected, settings.gyro != .off, b.count >= 49, b[0] == 0x30 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard let (turn, up) = Self.pro(b, after: newest) else {
            // Another program has switched the sensor off.
            if now - asked > 2, let sender {
                asked = now
                let on: [UInt8] = [1, 0, 0, 1, 0x40, 0x40, 0, 1, 0x40, 0x40, 0x40, 1] + [UInt8](repeating: 0, count: 37)
                IOHIDDeviceSetReport(Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue(), kIOHIDReportTypeOutput, 1, on, on.count)
            }
            return
        }
        newest = Array(b[13..<25]); heard = now
        zl = b[5] & 0x80 != 0
        steer(Self.rightStick(b))
        follow(turn, up)
    }

    /// Report 0x30 has the last three moments of motion, the newest first. Nintendo's own controller brings three new ones
    /// each time, copies may bring one and repeat two. Nil while the sensor is off: then not even gravity is there.
    static func pro(_ b: [UInt8], after newest: [UInt8]) -> (turn: SIMD3<Double>, up: SIMD3<Double>)? {
        guard b.count >= 49, b[13..<19].contains(where: { $0 != 0 }) else { return nil }
        let new = (0..<3).prefix { $0 == 0 || Array(b[(13 + $0 * 12)..<(25 + $0 * 12)]) != newest }
        // The sensor's axes are away from the player, left and up. ponytail: nominal scale, without the calibration in its memory; read that if turns come out uneven.
        func mean(_ at: Int) -> Double { new.map { Double(Int16(bitPattern: UInt16(b[at + $0 * 12]) | UInt16(b[at + 1 + $0 * 12]) << 8)) }.reduce(0, +) / Double(new.count) }
        return (SIMD3(-mean(21), mean(23), -mean(19)) * 0.07, SIMD3(-mean(15), mean(17), -mean(13)) / 4096)
    }

    /// The right stick in report 0x30, from -1 to 1.
    static func rightStick(_ b: [UInt8]) -> SIMD2<Double> { StickRange().value(UInt16(b[9]) | UInt16(b[10] & 0x0F) << 8, UInt16(b[10] >> 4) | UInt16(b[11]) << 4) }
    static func pushed(_ stick: SIMD2<Double>) -> Bool { simd_length(stick) > 0.2 }
    private func steer(_ stick: SIMD2<Double>) { if Self.pushed(stick) { steered = ProcessInfo.processInfo.systemUptime } }

    private func follow(_ turn: SIMD3<Double>, _ up: SIMD3<Double>) {
        aim.add(turn: turn, up: up, at: ProcessInfo.processInfo.systemUptime, speed: settings.speed, flip: settings.flipVertical)
        guard writer == nil else { return }
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now(), repeating: 0.004, leeway: .microseconds(500))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            writeAim()
            // The controller is off or gone. Its next reading starts this again.
            if ProcessInfo.processInfo.systemUptime - (aim.last ?? 0) > 1 { writer?.cancel(); writer = nil }
        }
        t.resume(); writer = t
    }

    private func start() {
        do { try PadFile.place(in: folder) } catch { state = .blocked("VIceMac’s plugin couldn’t be put in place: \(error.localizedDescription)"); return }
        file = PadFile(in: folder)
        writeAim()
        state = .waiting
        // Creating it is what makes macOS ask for Bluetooth. Not when only the layout is checked.
        guard Paths.env["VICEMAC_PAGE"] == nil else { return }
        if central == nil { central = CBCentralManager(delegate: self, queue: queue) } else { search() }
    }

    private func stop() {
        central?.stopScan()
        drop()
        file = nil
        try? FileManager.default.removeItem(at: Self.aimFile(folder))
        state = .off
    }

    private func drop() {
        timer?.cancel(); motors?.cancel(); motors = nil
        if let pad { pad.delegate = nil; central?.cancelPeripheralConnection(pad) }
        pad = nil; found = [:]; steps = []
        leftRange = StickRange(); rightRange = StickRange()
        file?.write(connected: false, Data(count: 12)); file?.clearRumble()
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
    }

    private func search() {
        guard settings.on, pad == nil, let central else { return }
        switch central.state {
        case .poweredOn: if state != .wantsSync { state = .waiting }
        case .poweredOff: state = .blocked("Bluetooth is off."); return
        case .unauthorized: state = .blocked("macOS keeps VIceMac from using Bluetooth. Allow it in System Settings, Privacy & Security, Bluetooth."); return
        case .unsupported: state = .blocked("This Mac has no Bluetooth."); return
        default: return
        }
        // Duplicates, because the same controller starts to say something else when SYNC is held.
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    private func again() { drop(); if settings.on { state = .waiting; search() } }
    private func after(_ seconds: Double, _ work: @escaping () -> Void) {
        timer?.cancel()
        let item = DispatchWorkItem(block: work); timer = item
        queue.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    /// Whether this is the controller, and whether it is calling its console: then it ignores a Mac until SYNC is held.
    static func recognise(_ data: Data?) -> (ours: Bool, callingConsole: Bool) {
        let b = [UInt8](data ?? Data())
        guard b.count > 4, [[0x53, 0x05], [0x7E, 0x05]].contains([b[0], b[1]]), zip(b.dropFirst(2), b.dropFirst(3)).contains(where: { $0 == 0x69 && $1 == 0x20 }) else { return (false, false) }
        return (true, b.count >= 18 && b[12..<18].contains { $0 != 0 })
    }

    // MARK: Bluetooth

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn { drop() }
        search()
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        guard settings.on, pad == nil else { return }
        let who = Self.recognise(advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data)
        guard who.ours else { return }
        if who.callingConsole { state = .wantsSync; return }
        central.stopScan()
        pad = p; p.delegate = self
        state = .connecting
        central.connect(p)
        after(15) { [weak self] in self?.again() }
    }
    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) { if p === pad { p.discoverServices(nil) } }
    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) { if p === pad { again() } }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) { if p === pad { again() } }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === pad else { return }
        left = p.services?.count ?? 0
        for s in p.services ?? [] { p.discoverCharacteristics(nil, for: s) }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard p === pad else { return }
        for c in service.characteristics ?? [] { found[c.uuid] = c }
        left -= 1
        guard left == 0 else { return }
        guard found[Self.motion] != nil, found[Self.command] != nil, let answer = found[Self.answer] else {
            timer?.cancel(); drop()
            state = .blocked("This controller doesn’t offer what VIceMac needs. Turn the switch off and on to try again.")
            return
        }
        steps = [
            Self.read(Self.leftStick), Self.read(Self.rightStick),
            [0x09, 0x91, 0, 0x07, 0, 8, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0],                                     // first player's light
            [0x0A, 0x91, 1, 0x08, 0, 0x14, 0, 0, 1] + [UInt8](repeating: 0xFF, count: 8) + [0x35, 0, 0x46] + [UInt8](repeating: 0, count: 8),  // motors
            [0x0C, 0x91, 1, 0x02, 0, 4, 0, 0, 0x2F, 0, 0, 0], [0x0C, 0x91, 1, 0x04, 0, 4, 0, 0, 0x2F, 0, 0, 0],  // buttons, sticks, motion, rumble
        ]
        p.setNotifyValue(true, for: answer)
        after(2) { [weak self] in self?.next() }
    }
    private static func read(_ at: UInt32) -> [UInt8] {
        [0x02, 0x91, 0, 0x04, 0, 8, 0, 0, 9, 0x7E, 0, 0] + withUnsafeBytes(of: at.littleEndian, Array.init)
    }

    /// The next command of the setup. Each goes on with its answer, or without one after a moment.
    private func next() {
        guard let pad, let command = found[Self.command], let motion = found[Self.motion] else { return }
        guard !steps.isEmpty else {
            pad.setNotifyValue(true, for: motion)
            return after(5) { [weak self] in self?.again() }
        }
        pad.writeValue(Data(steps.removeFirst()), for: command, type: .withoutResponse)
        after(0.5) { [weak self] in self?.next() }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if p === pad, c.uuid == Self.answer, state == .connecting { next() }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard p === pad, let data = c.value else { return }
        let b = [UInt8](data)
        if c.uuid == Self.answer {
            guard b.count >= 25, b[0] == 2, b[3] == 4 else { return }
            let at = UInt32(b[12]) | UInt32(b[13]) << 8 | UInt32(b[14]) << 16 | UInt32(b[15]) << 24
            if at == Self.leftStick, let r = StickRange(Array(b[16..<25])) { leftRange = r }
            if at == Self.rightStick, let r = StickRange(Array(b[16..<25])) { rightRange = r }
        } else if c.uuid == Self.motion, let r = PadReading(b) {
            if state != .connected { begin() }
            // Silence means it is gone, long before Bluetooth says so.
            after(3) { [weak self] in self?.again() }
            file?.write(connected: true, PadFile.gamepad(r, left: leftRange, right: rightRange, settings))
            zl = r.zl
            steer(rightRange.value(r.sticks[2], r.sticks[3]))
            if settings.gyro != .off, let turn = r.turn, let up = r.up { follow(turn, up) }
        }
    }

    private func begin() {
        state = .connected
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Passing the controller on to the game")
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 0.012)
        t.setEventHandler { [weak self] in self?.shake() }
        t.resume(); motors = t
    }

    /// The motors need to be told again every 12 ms, and a few times that it is over.
    private func shake() {
        guard let pad, let c = found[Self.rumble], pad.canSendWriteWithoutResponse else { return }
        var (low, high) = file?.rumble ?? (0, 0)
        if Date() < testUntil { (low, high) = (0.7, 0.4) }
        if low > 0 || high > 0 { stops = 3 } else if stops > 0 { stops -= 1 } else { return }
        count &+= 1
        pad.writeValue(PadRumble.report(low: low, high: high, count: count), for: c, type: .withoutResponse)
    }

    // MARK: Aiming

    /// VIceMac's mod in the game reads this every frame.
    static func aimFile(_ folder: URL) -> URL { WorldMod.script(folder).appendingPathComponent("gyro.txt") }
    /// Always the same length and written in place, so the game never finds half of it.
    static func aimLine(_ aim: GyroAim, _ gyro: PadSettings.Gyro, zl: Bool, at time: Double = ProcessInfo.processInfo.systemUptime) -> Data {
        let mode = switch gyro { case .off: "no"; case .aiming: zl ? "aim" : "no"; case .always: "always" }
        let (yaw, pitch) = aim.now(time)
        return Data(String(format: "%.3f %.3f %@", yaw, pitch, mode).padding(toLength: 48, withPad: " ", startingAt: 0).utf8)
    }
    private func writeAim() {
        let fd = open(Self.aimFile(folder).path, O_WRONLY | O_CREAT, 0o644)
        guard fd >= 0 else { return }  // the mod isn't set up
        let stick = ProcessInfo.processInfo.systemUptime - steered < 0.15
        Self.aimLine(aim, stick ? .off : settings.gyro, zl: zl).withUnsafeBytes { _ = pwrite(fd, $0.baseAddress, $0.count, 0) }
        Darwin.close(fd)
    }
}

/// What the Controller page shows.
@MainActor
final class SwitchPad: ObservableObject {
    @Published var settings: PadSettings {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: "controller")
            link?.use(settings)
            if settings.gyro != oldValue.gyro { listen() }
        }
    }
    @Published private(set) var state = SwitchLink.State.off
    private var link: SwitchLink?
    /// A controller with motion that macOS runs by itself.
    @Published private(set) var moving: String?
    private var awake: NSObjectProtocol?

    init() {
        settings = UserDefaults.standard.data(forKey: "controller").flatMap { try? JSONDecoder().decode(PadSettings.self, from: $0) } ?? PadSettings()
        link = SwitchLink { [weak self] new in Task { @MainActor in self?.state = new } }
        link?.use(settings)
        // It has to go on while the game is in front.
        GCController.shouldMonitorBackgroundEvents = true
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.listen() } }
        }
        listen()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [link] _ in link?.close() }
    }
    func test() { link?.test() }

    /// Follows the first controller that has motion, while gyro aiming is on.
    private func listen() {
        let all = GCController.controllers().filter { $0.motion != nil }, on = settings.gyro != .off
        for c in all { link?.listen(to: c, on && c === all.first) }
        moving = all.first.map { $0.vendorName ?? $0.productCategory }
        // Without it macOS slows VIceMac down once the game is in front.
        if on, moving != nil { awake = awake ?? ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Passing the controller's motion on to the game") }
        else if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
    }

    var status: String {
        switch state {
        case .off: "For Nintendo’s newer controller, which macOS can’t use by itself. Others work without this."
        case .waiting: "Looking for it. Hold the small SYNC button on top until the lights run."
        case .wantsSync: "Found it, but it’s calling your Switch 2. Hold the small SYNC button on top until the lights run."
        case .connecting: "Connecting…"
        case .connected: "Connected. Keep VIceMac open while you play."
        case .blocked(let why): why
        }
    }
}
