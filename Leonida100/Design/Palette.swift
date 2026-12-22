import SwiftUI
import UIKit

// The colours are the inks of the game's own night map, so interface and map are one surface.
// Meaning is fixed: teal = done or go, sand = needs attention, sky = Jason, coral = Lucia.
extension Color {
    /// Page background: the map's deep water.
    static let page = Color(hex: 0x222455)
    /// Raised surfaces.
    static let surface = Color(hex: 0x2B3272)
    /// Wells, road casing, the band behind warnings.
    static let well = Color(hex: 0x131638)
    /// Unlit road, empty part of a bar.
    static let track = Color(hex: 0x5A61AE, increased: 0x8488D2)
    /// Behind the cross of something missed. Like `track`, but it stays dark with Increase Contrast, for the light cross on it.
    static let missed = Color(hex: 0x5A61AE)
    /// The road ahead, on the map and in plans.
    static let road = Color(hex: 0x8488D2)

    static let ink = Color(hex: 0xF2F3FF)
    static let inkSecondary = Color(hex: 0xB9BFE6)
    static let inkTertiary = Color(hex: 0xA2A8D6, increased: 0xB9BFE6)
    /// Text and symbols on teal, sand, sky or coral.
    static let inkOnColor = Color(hex: 0x131638)
    static let hairline = Color(hex: 0xB9BFE6).opacity(0.14)

    static let go = Color(hex: 0x5ED9BE)
    static let caution = Color(hex: 0xEBC46A)
    static let jason = Color(hex: 0x8CC8FF)
    static let lucia = Color(hex: 0xFF9E8A)

    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// The quiet inks step up when Increase Contrast is on.
    private init(hex: UInt32, increased: UInt32) {
        let normal = UIColor(Color(hex: hex)), strong = UIColor(Color(hex: increased))
        self.init(uiColor: UIColor { $0.accessibilityContrast == .high ? strong : normal })
    }

    /// "#rrggbb" from the data files.
    init?(hexString: String?) {
        guard let hexString, hexString.count == 7, hexString.hasPrefix("#"), let value = UInt32(hexString.dropFirst(), radix: 16) else { return nil }
        self.init(hex: value)
    }
}

extension ShapeStyle where Self == Color {
    static var page: Color { .page }
    static var surface: Color { .surface }
    static var well: Color { .well }
    static var track: Color { .track }
    static var road: Color { .road }
    static var ink: Color { .ink }
    static var inkSecondary: Color { .inkSecondary }
    static var inkTertiary: Color { .inkTertiary }
    static var inkOnColor: Color { .inkOnColor }
    static var hairline: Color { .hairline }
    static var go: Color { .go }
    static var caution: Color { .caution }
}

/// Distances used everywhere; the page margin is the one vertical line everything hangs on.
enum Space {
    static let margin: CGFloat = 20
    static let section: CGFloat = 36
    static let gutter: CGFloat = 14
    /// How far a page can be pulled down past its top; maps go on that far above it.
    static let pull: CGFloat = 320
}
