import SwiftUI

/// The one button that ticks things off: an empty ring that fills. 44 pt target, spoken state.
/// The haptic comes from RootView, because a ticked row may leave the screen at once.
struct TickButton: View {
    let isOn: Bool
    /// Too late for it: a cross instead of the check.
    var isMissed = false
    /// What is being ticked, for VoiceOver.
    let label: String
    var ring: Color = .road
    var size: CGFloat = 28
    /// Sits on a road: opaque, with the road's dark casing around it.
    var onRoad = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { TickFace(isOn: isOn, isMissed: isMissed, ring: ring, size: size, onRoad: onRoad) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(isOn ? ui("Done") : isMissed ? ui("Missed") : ui("Not done"))
            .accessibilityAddTraits(.isToggle)
    }
}

struct TickFace: View {
    let isOn: Bool
    var isMissed = false
    var ring: Color = .road
    var size: CGFloat = 28
    var onRoad = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isFull = isOn || isMissed
        ZStack {
            if onRoad {
                Circle().fill(.well).padding(-4)
                Circle().fill(.page)
            }
            Circle().strokeBorder(ring, lineWidth: 2.5).opacity(isFull ? 0 : 1)
            Circle().fill(isMissed ? Color.missed : .go).scaleEffect(isFull || reduceMotion ? 1 : 0.4).opacity(isFull ? 1 : 0)
            Image(systemName: isMissed ? "xmark" : "checkmark")
                .font(.system(size: size * (isMissed ? 0.42 : 0.5), weight: .heavy))
                .foregroundStyle(isMissed ? Color.ink : .inkOnColor)
                .symbolEffect(.bounce, value: isOn && !reduceMotion)
                .opacity(isFull ? 1 : 0)
        }
        .frame(width: size, height: size)
        .animation(.snappy(duration: 0.25), value: isFull)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// For something that can be missed. While it is open a tap asks which of the two it was, afterwards it takes that back.
struct OutcomeButton<Face: View>: View {
    let outcome: Playthrough.Outcome
    let press: () -> Void
    let miss: () -> Void
    @ViewBuilder let face: Face

    var body: some View {
        if outcome == .open {
            Menu {
                Button(action: press) { Label("Done", systemImage: "checkmark") }
                Button(action: miss) { Label("Missed", systemImage: "xmark") }
            } label: {
                face
            }
            .menuStyle(.button)
            .buttonStyle(.row)
        } else {
            Button(action: press) { face }.buttonStyle(.row)
        }
    }
}

extension Playthrough.Outcome {
    /// For VoiceOver.
    var spoken: String { self == .done ? ui("Done") : self == .missed ? ui("Missed") : ui("Not done") }

    /// What a press leads to. What the game has closed can only be done or missed; the player's own "missed" can be taken back.
    func next(isClosed: Bool, word: String = ui("done")) -> String {
        switch self {
        case .open: return ui("Mark as %@", word)
        case .done: return isClosed ? ui("Mark as missed") : ui("Mark as open")
        case .missed: return isClosed ? ui("Mark as %@", word) : ui("Mark as open")
        }
    }
}

/// Allow long translations and large text to wrap before shrinking them.
private struct ButtonText: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content
            .font(.headline)
            .multilineTextAlignment(.center)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            .minimumScaleFactor(0.9)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
    }
}

/// Main action of a screen: teal, 54 pt high, one per screen.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .modifier(ButtonText())
                .foregroundStyle(isEnabled ? Color.inkOnColor : .inkSecondary)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(isEnabled ? Color.go : .surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .opacity(configuration.isPressed ? 0.75 : 1)
                .contentShape(Rectangle())
        }
    }
}

/// Everything next to the main action.
struct SecondaryButtonStyle: ButtonStyle {
    var fill: Color = .well

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(ButtonText())
            .foregroundStyle(.ink)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(fill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Color.inkSecondary.opacity(0.38)))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

/// Rows and cards that lead somewhere: dim while pressed instead of the list grey.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

extension ButtonStyle where Self == RowButtonStyle {
    static var row: RowButtonStyle { RowButtonStyle() }
}

/// Switch between two or three views of one screen.
struct SegmentedSwitch<Value: Hashable>: View {
    let title: String
    let options: [(value: Value, name: String)]
    @Binding var selection: Value
    @Namespace private var thumb
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize >= .xxLarge, let current = options.first(where: { $0.value == selection }) {
            Menu {
                ForEach(options, id: \.value) { option in
                    Button { selection = option.value } label: {
                        if selection == option.value { Label(option.name, systemImage: "checkmark") }
                        else { Text(option.name) }
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Text(current.name)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(.go)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 48)
                .background(.surface, in: RoundedRectangle(cornerRadius: 14))
            }
            .accessibilityLabel(title)
            .accessibilityValue(current.name)
        } else {
            segments
        }
    }

    private var segments: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { selection = option.value }
                } label: {
                    Text(option.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, 6)
                        .foregroundStyle(selected ? Color.inkOnColor : .inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background {
                            if selected { RoundedRectangle(cornerRadius: 11).fill(.ink).matchedGeometryEffect(id: "thumb", in: thumb) }
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .background(.well, in: RoundedRectangle(cornerRadius: 14))
        .sensoryFeedback(.selection, trigger: selection)
        // The buttons themselves, not a stand-in: Voice Control and UI tests tap what they find here.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// Filter chips above a list, with counts.
struct FilterBar<Value: Hashable>: View {
    let options: [(value: Value, name: String, count: Int?)]
    @Binding var selection: Value

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(options, id: \.value) { option in
                        let selected = option.value == selection
                        Button {
                            withAnimation(.snappy(duration: 0.25)) { selection = option.value }
                        } label: {
                            HStack(spacing: 5) {
                                Text(option.name)
                                if let count = option.count {
                                    Text("\(count)").monospacedDigit().foregroundStyle(selected ? Color.inkOnColor.opacity(0.65) : .inkTertiary)
                                }
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(selected ? Color.inkOnColor : .ink)
                            .padding(.horizontal, 15)
                            .frame(minHeight: 38)
                            .background(selected ? Color.ink : .surface, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Space.margin)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selection, initial: true) { proxy.scrollTo(selection, anchor: .center) }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

// MARK: - Floating controls (the only place for glass)

private struct FloatingGlass<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var isOpaque

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(isOpaque ? AnyShapeStyle(Color.surface) : AnyShapeStyle(.ultraThinMaterial), in: shape)
            .overlay(shape.stroke(Color.white.opacity(0.12), lineWidth: 1))
    }
}

extension View {
    /// Liquid Glass on iOS 26, material before. For controls floating over the map or a photo.
    func floatingGlass<S: Shape>(in shape: S) -> some View { modifier(FloatingGlass(shape: shape)) }
}

/// Round floating button.
struct GlassButton: View {
    let title: String
    let symbol: String
    var isOn = false
    var size: CGFloat = 48
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(isOn ? Color.go : .ink)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .floatingGlass(in: Circle())
        // The symbol does not grow with the text size.
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Pinned actions of a detail screen, in thumb reach.
struct ActionBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 12) { content }
            .padding(.horizontal, Space.margin)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .background(Color.page.ignoresSafeArea())
            .overlay(alignment: .top) { Hairline() }
    }
}
