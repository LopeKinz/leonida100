import SwiftUI
import UIKit

// The coastal night map uses the same teal, sand, sky and coral as the controls.
// Meaning is fixed: teal = done or go, sand = needs attention, sky = Jason, coral = Lucia.
extension Color {
    /// Page background: the map's deep water.
    static let page = Color(hex: 0x0C1828)
    /// Raised surfaces.
    static let surface = Color(hex: 0x172B40)
    /// Wells, road casing, the band behind warnings.
    static let well = Color(hex: 0x081423)
    /// Unlit road, empty part of a bar.
    static let track = Color(hex: 0x536E89, increased: 0x95ABC3)
    /// Behind the cross of something missed. Like `track`, but it stays dark with Increase Contrast, for the light cross on it.
    static let missed = Color(hex: 0x536E89)
    /// The road ahead, on the map and in plans.
    static let road = Color(hex: 0x95ABC3)

    static let ink = Color(hex: 0xF6FAFF)
    static let inkSecondary = Color(hex: 0xC4D3E5)
    static let inkTertiary = Color(hex: 0xA8BED5, increased: 0xC4D3E5)
    /// Text and symbols on teal, sand, sky or coral.
    static let inkOnColor = Color(hex: 0x081423)
    static let hairline = Color(hex: 0xC4D3E5).opacity(0.2)

    static let go = Color(hex: 0x60E1C1)
    static let caution = Color(hex: 0xFFD07B)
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
    static let section: CGFloat = 28
    static let gutter: CGFloat = 14
    /// How far a page can be pulled down past its top; maps go on that far above it.
    static let pull: CGFloat = 320
}
