import SwiftUI

// Pieces shared by the entry and the missable screen.

/// The name in sign lettering; long names step down instead of filling the screen.
struct EntryTitle: View {
    let name: String

    /// A long word would break in the middle at large text sizes, so it counts too.
    private var size: CGFloat {
        let word = name.split(whereSeparator: { $0 == " " || $0 == "-" }).map(\.count).max() ?? 0
        return name.count <= 16 && word <= 10 ? 54 : name.count <= 32 && word <= 13 ? 44 : 34
    }

    var body: some View {
        Text(name)
            .signFont(size)
            .foregroundStyle(.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

struct DoneLabel: View {
    let word: String

    var body: some View {
        Label(word, systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.go)
    }
}

/// The same for what is lost, and what that means for 100%.
struct MissedLabel: View {
    var note: String?

    var body: some View {
        Label { Text(note.map { ui("Missed. %@", $0) } ?? ui("Missed")) } icon: { Image(systemName: "xmark.circle.fill") }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One fact with a quiet label above it.
struct Fact: View {
    let label: String
    let symbol: String
    let text: String

    var body: some View {
        FactRow(symbol: symbol) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.footnote).foregroundStyle(.inkTertiary)
                Text(text).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A fact that is a screen of its own: a mission, a trophy, another part of a chain.
struct FactLink: View {
    let label: String
    let symbol: String
    let text: String
    var isDone = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Fact(label: label, symbol: symbol, text: text)
                if isDone { Image(systemName: "checkmark").font(.footnote.weight(.heavy)).foregroundStyle(.go).accessibilityLabel("Done") }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.row)
    }
}

struct PersonFact: View {
    let character: String

    var body: some View {
        FactRow { CharacterDots(character: character, size: 18) } content: {
            Text("Play as \(character)").foregroundStyle(.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Play as \(character)")
    }
}

/// How sure the data is; nothing when it is confirmed.
struct StatusNote: View {
    let status: String?

    private var text: String? {
        switch status {
        case "disputed": return ui("Guides disagree about this one.")
        case "unverified": return ui("Not confirmed yet.")
        default: return nil
        }
    }

    var body: some View {
        if let text { Label(text, systemImage: "questionmark.circle").font(.subheadline).foregroundStyle(.inkSecondary) }
    }
}

/// Until when something exists and what goes with it. The one filled card of the screen.
struct DeadlineCard: View {
    let data: GameData
    let deadline: String
    let consequence: String?
    let mission: Mission?
    let trophyName: String?
    /// The story has moved past it.
    let isPast: Bool
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    private var wayBack: String { mission.map { ui("A save from before “%@” can bring it back", $0.name) } ?? ui("An older save can bring it back") }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(isPast ? wayBack : deadline, systemImage: isPast ? "clock.arrow.circlepath" : "hourglass")
                .font(.headline)
                .foregroundStyle(.caution)
            if let consequence { Text(consequence).foregroundStyle(.ink) }
            if let mission {
                FactLink(label: isPast ? ui("Ended with mission %lld", mission.number) : ui("Ends with mission %lld", mission.number), symbol: "flag.fill",
                         text: mission.name, isDone: progress.active.checked.contains(mission.id)) { router.open(.mission(mission.id)) }
            }
            if let trophyName {
                if let trophy = data.trophies.trophies.first(where: { $0.name == trophyName }) {
                    FactLink(label: ui("Trophy at risk"), symbol: "trophy.fill", text: trophyName) { router.open(.trophy(trophy.id)) }
                } else {
                    Fact(label: ui("Trophy at risk"), symbol: "trophy.fill", text: trophyName)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, Space.margin)
    }
}

/// Map around the place at the top of a screen. Tapping it opens the big map.
struct MapHero: View {
    let data: GameData
    let spot: CGPoint
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            MapPreview(data: data, spots: [spot], above: Space.pull).frame(height: 300).overlay { HeroScrim() }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show \(name) on the map")
    }
}

/// Pinned at the bottom: what became of it, or taking that back, and the way to the big map.
struct EntryActions: View {
    /// "Found" or "Done".
    let word: String
    let outcome: Playthrough.Outcome
    /// The game offers it no more.
    let isClosed: Bool
    let press: () -> Void
    /// nil for what can be done at any time.
    var miss: (() -> Void)?
    var showMap: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var symbol: String {
        switch outcome {
        case .open: return "checkmark"
        case .done: return isClosed ? "xmark" : "arrow.uturn.backward"
        case .missed: return isClosed ? "checkmark" : "arrow.uturn.backward"
        }
    }

    var body: some View {
        let next = outcome.next(isClosed: isClosed, word: word.lowercased())
        // Side by side the largest text sizes would break the words.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button(action: press) { Label(outcome == .open ? word : next, systemImage: symbol) }
                .buttonStyle(TickStyle(isOpen: outcome == .open))
                .accessibilityLabel(next)
            if outcome == .open, let miss {
                Button(action: miss) { Label("Missed", systemImage: "xmark") }.buttonStyle(.secondary).accessibilityLabel("Mark as missed")
            }
        }
        if let showMap { GlassButton(title: ui("Show on map"), symbol: "map.fill", size: 54, action: showMap) }
    }
}

/// Teal while there is something to do, quiet afterwards. One style, so VoiceOver keeps its place.
private struct TickStyle: ButtonStyle {
    let isOpen: Bool

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if isOpen { PrimaryButtonStyle().makeBody(configuration: configuration) } else { SecondaryButtonStyle().makeBody(configuration: configuration) }
    }
}
