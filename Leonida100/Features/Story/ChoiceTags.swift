import SwiftUI

/// What an option changes, one tag per effect. The parent decides whether they stand side by side.
struct ChoiceTags: View {
    let option: DecisionOption

    var body: some View {
        ForEach((option.effects ?? []).compactMap(ChoiceEffect.init), id: \.self) { tag($0.name, $0.symbol, $0.color) }
        if option.best == true { tag(ui("Best ending"), "checkmark.seal.fill", .go) }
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
        case .relationshipUp: return ui("Relationship up")
        case .relationshipDown: return ui("Relationship down")
        case .profileRestrained: return ui("Restrained profile")
        case .profileRuthless: return ui("Ruthless profile")
        case .money: return ui("Money")
        case .item: return ui("Item")
        case .cosmetic: return ui("Looks only")
        case .story: return ui("Changes the story")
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

/// Stands for the decisions that are still ahead, on the Choices page and in the flowchart of a later chapter.
struct SpoilerGate: View {
    let chapter: Chapter
    /// How many are left when the chapter has others that are open; nil = all of them.
    var rest: Int?
    @AppStorage(SpoilerGate.key) private var revealed = 0

    /// One bit per chapter that was opened ahead of time.
    static let key = "revealedChoices"

    static func isRevealed(_ chapter: Int, in revealed: Int) -> Bool { revealed & (1 << chapter) != 0 }

    private var text: String {
        switch rest {
        case nil: return ui("You are not there yet. These decisions give away parts of the story.")
        case 1: return ui("1 more decision is still ahead of you. It gives away a part of the story.")
        case .some(let count): return ui("%lld more decisions are still ahead of you. They give away parts of the story.", count)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text).font(.callout).foregroundStyle(.inkSecondary)
            Button(rest == 1 ? ui("Show the decision") : ui("Show the decisions"), systemImage: "eye.fill") {
                withAnimation(.snappy(duration: 0.3)) { revealed |= 1 << chapter.number }
            }
            .buttonStyle(.secondary)
            .accessibilityLabel("Show the decisions of \(chapter.name)")
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 6)
    }
}
