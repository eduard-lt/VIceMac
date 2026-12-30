import SwiftUI

extension Options {
    /// The finished picture and what the game draws of it, as sent to the game, so with the Advanced switches.
    var sizes: (finished: CGSize, drawn: CGSize) {
        let sent = switches(fsrInstalled: false), own = picture.size(fill: fillScreen)
        let sides = (sent["WINMAC_OUTPUT"] ?? "").split(separator: "x").compactMap { Double($0) }
        let full = sides.count == 2 && sides.allSatisfy { $0 > 0 } ? CGSize(width: sides[0], height: sides[1]) : CGSize(width: own.width, height: own.height)
        let mode = sent["WINMAC_UPSCALER_MODE"] ?? ""
        let share = Sharpness(rawValue: mode)?.share ?? (mode.hasSuffix("%") ? Double(mode.dropLast()).map { $0 / 100 } : nil) ?? sharpness.share
        return (full, CGSize(width: (full.width * share).rounded(.down), height: (full.height * share).rounded(.down)))
    }

    /// Whether the picture leaves part of the screen black. A few rows beside the camera don't count.
    static func bars(_ picture: CGSize, on screen: CGSize) -> String? {
        let a = picture.width / picture.height, b = screen.width / screen.height
        return abs(a - b) / b < 0.05 ? nil : a > b ? "black bars above and below" : "black bars left and right"
    }
}

/// WinMac measured that HDR takes tearing out of generated frames on M5. Offered once.
enum HDRTip {
    static func fits(_ o: Options, menu: [String: String], generation: Int?, brightScreen: Bool) -> Bool {
        let sent = o.switches(fsrInstalled: false)
        return brightScreen && (generation ?? 0) >= 5 && sent["WINMAC_HDR"] == "0" && sent["WINMAC_METALFX_FG"] == "1" && menu["hdr"] == nil
            && !(o.useExtra && o.extra["WINMAC_HDR"] != nil)
    }
    @MainActor static var brightScreen: Bool { NSScreen.screens.contains { $0.maximumPotentialExtendedDynamicRangeColorComponentValue > 1 } }
}
