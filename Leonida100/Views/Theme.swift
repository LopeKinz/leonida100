import SwiftUI

extension Color {
    /// "#rrggbb" from the data files.
    init?(hex: String?) {
        guard let hex, hex.count == 7, hex.hasPrefix("#"), let v = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double(v >> 16 & 0xff) / 255, green: Double(v >> 8 & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

enum Theme {
    static let bg = Color(red: 13 / 255, green: 13 / 255, blue: 18 / 255)
    static let magenta = Color(red: 1, green: 46 / 255, blue: 147 / 255)
    static let cyan = Color(red: 0, green: 229 / 255, blue: 1)
    static let surface = Color.white.opacity(0.055)
    static let gradient = LinearGradient(colors: [magenta, cyan], startPoint: .leading, endPoint: .trailing)
}

/// Content-layer surface. Liquid Glass belongs to floating controls only (bars, map
/// overlays), never to cards inside a scroll view, so cards get a quiet fill instead.
struct Card: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        content
            .padding()
            .background(Theme.surface, in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
    }
}

/// Floating control over full-bleed content (the map): Liquid Glass on iOS 26, material before.
struct FloatingGlass: ViewModifier {
    func body(content: Content) -> some View {
        // Liquid Glass needs the iOS 26 SDK (Swift 6.2 toolchain).
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.ultraThinMaterial, in: Capsule())
        }
        #else
        content.background(.ultraThinMaterial, in: Capsule())
        #endif
    }
}

extension View {
    func card() -> some View { modifier(Card()) }
    func floatingGlass() -> some View { modifier(FloatingGlass()) }

    /// iOS 26: the tab bar shrinks while scrolling so lists get the screen.
    @ViewBuilder func minimizingTabBar() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule()
                    .fill(Theme.gradient)
                    .frame(width: geo.size.width * value)
            }
        }
        .frame(height: 6)
        .animation(.spring(duration: 0.5), value: value)
    }
}

struct Pill: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(selected ? Theme.magenta : Color.white.opacity(0.08), in: Capsule())
                .foregroundStyle(selected ? Color.black : Color.white)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: selected)
    }
}

struct MandatoryBadge: View {
    var body: some View {
        Text("MANDATORY")
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Theme.magenta.opacity(0.25), in: Capsule())
            .foregroundStyle(Theme.magenta)
    }
}

/// Labelled paragraph; renders nothing for nil/empty text so optional data fields can be passed directly.
struct InfoLine: View {
    let label: String
    let text: String?
    var color: Color = Theme.cyan

    var body: some View {
        if let text, !text.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(label.uppercased())
                    .font(.caption2.bold())
                    .foregroundStyle(color)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct CheckButton: View {
    let checked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(checked ? Theme.cyan : .white.opacity(0.35))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: checked)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: checked)
        .accessibilityLabel(checked ? "Done" : "Not done")
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}

/// Video guide + source links of an entry.
struct SourceLinks: View {
    let sources: [String]
    var video: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let video, let url = URL(string: video) {
                Link(destination: url) {
                    Label("Video guides on YouTube", systemImage: "play.rectangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.magenta)
                }
            }
            if !sources.isEmpty {
                Text("SOURCES")
                    .font(.caption2.bold())
                    .foregroundStyle(.white.opacity(0.5))
                ForEach(sources, id: \.self) { source in
                    if let url = URL(string: source) {
                        Link(destination: url) {
                            Text(url.host ?? source)
                                .font(.caption)
                                .foregroundStyle(Theme.cyan)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
    }
}

extension View {
    func screenBackground() -> some View { modifier(ScreenBackground()) }
}
