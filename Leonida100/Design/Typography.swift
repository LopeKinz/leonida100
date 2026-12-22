import SwiftUI

// Three voices, as in a road atlas: compressed heavy sans for route names and numbers,
// italic serif for places and people, the system face for everything you read.

/// A display size that follows Dynamic Type but stops growing before it breaks the layout.
private struct DisplayFont: ViewModifier {
    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1
    let size: CGFloat
    let weight: Font.Weight
    let width: Font.Width

    func body(content: Content) -> some View {
        content.font(.system(size: size * min(scale, 1.5), weight: weight).width(width))
    }
}

extension View {
    /// Mission names, entry names, big numbers. `size` applies at the standard text size.
    func signFont(_ size: CGFloat, weight: Font.Weight = .heavy) -> some View {
        modifier(DisplayFont(size: size, weight: weight, width: .compressed))
    }

    /// Section headings.
    func headingFont(_ size: CGFloat = 27) -> some View {
        modifier(DisplayFont(size: size, weight: .heavy, width: .condensed))
    }

    /// Places and people.
    func placeFont(_ style: Font.TextStyle = .callout) -> some View {
        font(.system(style, design: .serif).italic().weight(.medium))
    }
}
