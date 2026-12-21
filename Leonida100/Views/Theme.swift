import SwiftUI

enum Theme {
    static let bg = Color(red: 13 / 255, green: 13 / 255, blue: 18 / 255)
    static let magenta = Color(red: 1, green: 46 / 255, blue: 147 / 255)
    static let cyan = Color(red: 0, green: 229 / 255, blue: 1)
    static let gradient = LinearGradient(colors: [magenta, cyan], startPoint: .leading, endPoint: .trailing)
}

struct GlassCard: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        // Liquid Glass needs the iOS 26 SDK (Swift 6.2 toolchain); older toolchains get the material fallback.
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .padding()
                .glassEffect(.regular, in: shape)
        } else {
            content
                .padding()
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
        #else
        content
            .padding()
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.stroke(Color.white.opacity(0.08), lineWidth: 1))
        #endif
    }
}

extension View {
    func glassCard() -> some View { modifier(GlassCard()) }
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
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: checked)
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
