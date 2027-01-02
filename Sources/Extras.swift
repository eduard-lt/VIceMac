import Foundation

/// WinMac's Wine without Rosetta. Ready-built from 0.1.23 on, for macOS 27. It shares the saves with the other one.
enum ARM64 {
    static let script = "tools/macos/install-arm64.sh"
    static let supported = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27

    /// The version its package was made for. Nil without one, also when it was built from source.
    static func version(in folder: URL = Paths.winmac) -> String? {
        (try? Data(contentsOf: folder.appendingPathComponent("target/wine-arm64/winmac-arm64.json")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["version"] as? String
    }
    static func here(in folder: URL = Paths.winmac) -> Bool { FileManager.default.isExecutableFile(atPath: folder.appendingPathComponent("target/wine-arm64/bin/wine").path) }
    /// A package fits one version of WinMac only. One built from source is taken as it is.
    static func ready(in folder: URL = Paths.winmac) -> Bool {
        here(in: folder) && (version(in: folder).map { $0 == Installed.winmacVersion(in: folder) } ?? true)
    }

    /// Every Wine of WinMac's with the folders it may run in.
    static let wines = [("wine-cx", "wineprefix-play"), ("wine-arm64", "wineprefix-arm64-play-crossarch"), ("wine-arm64", "wineprefix-arm64-play")]
}

/// AMD's maker of generated frames. WinMac's script loads it from AMD and converts it on this Mac.
enum Redstone {
    static let script = "tools/macos/redstone/install.sh"
    static let supported = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
    static var folder: URL { Paths.support.appendingPathComponent("redstone") }
    /// The picture sizes it has (WinMac's tools/macos/redstone/README.md), of those VIceMac offers.
    static let sizes: Set = ["1280x720", "1920x1080", "2560x1440", "3840x2160", "1728x1080", "2304x1440", "3456x2160"]

    /// How its last test on this Mac went. Nil when it isn't there or wasn't tested.
    private static func tested(_ file: URL) -> [String: Any]? {
        (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["tested"] as? [String: Any]
    }
    /// Such as "26D5036g". Changes with every macOS update.
    static let macOSBuild: String = {
        var text = [CChar](repeating: 0, count: 64), size = 64
        return sysctlbyname("kern.osversion", &text, &size, nil, 0) == 0 ? String(cString: text) : ""
    }()
    static func ready(in folder: URL = folder) -> Bool { tested(folder.appendingPathComponent("redstone.json"))?["ok"] as? Bool == true }
    /// Whether the Neural Engine can do its work at this size. Nil before that was prepared for this macOS, false when its test failed.
    static func neural(_ size: String, in folder: URL = folder, build: String = macOSBuild) -> Bool? {
        guard let test = tested(folder.appendingPathComponent("neural/\(size)/redstone.json")), test["build"] as? String == build else { return nil }
        return test["ok"] as? Bool
    }

    /// The reason its script gave for stopping.
    static func reason(_ output: String) -> String {
        output.split(separator: "\n").last { $0.hasPrefix("redstone: ") }.map { String($0.dropFirst(10)) } ?? "It stopped without saying why."
    }
}
