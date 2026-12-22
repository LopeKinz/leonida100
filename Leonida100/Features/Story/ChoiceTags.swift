import SwiftUI

/// What an option changes, one tag per effect. The parent decides whether they stand side by side.
struct ChoiceTags: View {
    let option: DecisionOption

    var body: some View {
        ForEach((option.effects ?? []).compactMap(ChoiceEffect.init), id: \.self) { tag($0.name, $0.symbol, $0.color) }
        if option.best == true { tag("Best ending", "checkmark.seal.fill", .go) }
    }

    private func tag(_ text: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).frame(minWidth: 20).accessibilityHidden(true)
            Text(text)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(color)
    }
}

private enum ChoiceEffect: String {
    case relationshipUp, relationshipDown, profileRestrained, profileRuthless, money, item, cosmetic, story

    var name: String {
        switch self {
        case .relationshipUp: return "Relationship up"
        case .relationshipDown: return "Relationship down"
        case .profileRestrained: return "Restrained profile"
        case .profileRuthless: return "Ruthless profile"
        case .money: return "Money"
        case .item: return "Item"
        case .cosmetic: return "Looks only"
        case .story: return "Changes the story"
        }
    }

    var symbol: String {
        switch self {
        case .relationshipUp: return "heart.fill"
        case .relationshipDown: return "heart.slash.fill"
        case .profileRestrained: return "hand.raised.fill"
        case .profileRuthless: return "flame.fill"
        case .money: return "dollarsign.circle.fill"
        case .item: return "bag.fill"
        case .cosmetic: return "paintbrush.fill"
        case .story: return "book.fill"
        }
    }

    var color: Color {
        switch self {
        case .relationshipUp, .profileRestrained: return .go
        case .relationshipDown, .profileRuthless: return .caution
        case .money, .item, .cosmetic, .story: return .inkSecondary
        }
    }
}

/// Keeps the decisions of a later chapter closed, on the Choices page and in its flowchart alike.
struct SpoilerGate: View {
    let chapter: Chapter
    @AppStorage(SpoilerGate.key) private var revealed = 0

    /// One bit per chapter that was opened ahead of time.
    static let key = "revealedChoices"

    static func isOpen(_ chapter: Int, current: Int, revealed: Int) -> Bool { chapter <= current || revealed & (1 << chapter) != 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("You are not there yet. These decisions give away parts of the story.").font(.callout).foregroundStyle(.inkSecondary)
            Button("Show the decisions", systemImage: "eye.fill") {
                withAnimation(.snappy(duration: 0.3)) { revealed |= 1 << chapter.number }
            }
            .buttonStyle(.secondary)
            .accessibilityLabel("Show the decisions of \(chapter.name)")
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 6)
    }
}
