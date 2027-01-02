import SwiftUI

/// What has to be played before this mission opens.
struct PrerequisiteSection: View {
    let play: Playthrough
    let mission: Mission
    @Environment(Router.self) private var router

    var body: some View {
        let toGo = play.pathToStart(mission).filter {
            $0.id != mission.id && $0.chapter >= play.chapter && !play.isDone($0.id)
        }.count + (mission.afterPart != nil && !play.isReady(mission) ? 1 : 0)
        PageSection(ui("Not open yet"), detail: toGo == 1 ? ui("1 mission to go") : ui("%lld missions to go", toGo)) {
            VStack(spacing: 0) {
                let needs = play.stage(for: mission.id)?.part?.requires?.compactMap(play.data.mission) ?? play.prerequisites(of: mission)
                ForEach(needs.filter { $0.chapter >= play.chapter }) { needed in
                    if play.meets(needed, for: mission) { row(needed, isDone: true).accessibilityElement(children: .combine).accessibilityValue("Done") } else {
                        Button { router.open(.mission(needed.id)) } label: { row(needed, isDone: false) }
                            .buttonStyle(.row)
                            .accessibilityValue("Not done")
                    }
                }
            }
            .padding(.horizontal, Space.margin)
        }
    }

    private func row(_ needed: Mission, isDone: Bool) -> some View {
        HStack(spacing: 12) {
            MissionShield(number: needed.number, size: 21).opacity(isDone ? 0.55 : 1)
            Text(requiredName(needed))
                .font(.body.weight(.semibold))
                .foregroundStyle(isDone ? .inkTertiary : .ink)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: isDone ? "checkmark" : "chevron.right")
                .font(.footnote.weight(.bold))
                .foregroundStyle(isDone ? Color.go : .track)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 54)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func requiredName(_ mission: Mission) -> String {
        guard let gate = self.mission.afterPart, gate.mission == mission.id,
              let index = mission.parts?.firstIndex(where: { $0.id == gate.part }) else { return mission.name }
        return mission.name + " · " + ui("Part %lld", index + 1)
    }
}

struct NoReturnBand: View {
    let mission: Mission
    let chapter: Chapter?
    let isDone: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var text: String {
        let name = chapter?.shortLabel ?? ui("the chapter")
        return isDone ? ui("You passed the point of no return in %@.", name) : ui("Finish your open tasks in %@ and save in a new slot before starting.", name)
    }

    var body: some View {
        let columns = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        HazardBand {
            VStack(alignment: .leading, spacing: 4) {
                Text("Point of no return").headingFont(26).foregroundStyle(.caution).accessibilityAddTraits(.isHeader)
                Text(text).font(.callout).foregroundStyle(.ink)
                if mission.loses?.isEmpty == false || mission.keeps?.isEmpty == false {
                    DisclosureGroup {
                        columns {
                            list(ui("You lose"), mission.loses, symbol: "xmark", color: .caution)
                            list(ui("You keep"), mission.keeps, symbol: "checkmark", color: .go)
                        }
                        .padding(.top, 8)
                    } label: {
                        Text("What you lose and keep").font(.subheadline.bold()).foregroundStyle(.ink).frame(minHeight: 44)
                    }
                    .tint(.caution)
                }
            }
        }
    }

    @ViewBuilder private func list(_ title: String, _ lines: [String]?, symbol: String, color: Color) -> some View {
        if let lines, !lines.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).headingFont(20).foregroundStyle(color)
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: symbol).font(.footnote.weight(.bold)).foregroundStyle(color).frame(minWidth: 18).accessibilityHidden(true)
                        Text(line).font(.subheadline.weight(.medium)).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Before and during the mission

/// A deadline can apply before the start or to a pickup inside the mission itself.
struct PreparationSection: View {
    let data: GameData
    let mission: Mission
    var shownInGuide: Set<String> = []
    @Environment(ProgressStore.self) private var progress

    private enum Stop: Identifiable {
        case deadline(Playthrough.Deadline)
        case hint(id: String, text: String)

        var id: String {
            switch self {
            case .deadline(let deadline): return deadline.id
            case .hint(let id, _): return id
            }
        }
    }

    /// The text is part of the id: after an update that adds or moves a hint, a tick must not end up on another one.
    private var hints: [Stop] {
        distinct(mission.missables ?? []).filter { !shownInGuide.contains(mission.hintID($0)) }
            .map { .hint(id: mission.hintID($0), text: data.text($0)) }
    }

    var body: some View {
        let play = progress.play(data), endsChapter = play.endsChapter(mission)
        let deadlines = play.endings(with: mission).filter { !shownInGuide.contains($0.id) }
        let before = deadlines.filter { !$0.isDuringMission }.map(Stop.deadline) + (endsChapter ? hints : [])
        let during = deadlines.filter(\.isDuringMission).map(Stop.deadline) + (endsChapter ? [] : hints)
        if !before.isEmpty {
            let outcomes = before.map { outcome($0, play) }, isBehind = outcomes.map { $0 != .open }
            let confirmed = deadlines.contains { !$0.isDuringMission && $0.priority == 0 } || (endsChapter && !hints.isEmpty)
            PageSection(confirmed ? ui("Do this first") : ui("Check before starting"), detail: count(outcomes)) {
                VStack(spacing: 0) {
                    ForEach(Array(before.enumerated()), id: \.element.id) { i, stop in
                        let above: RoadPiece = i == 0 ? .none : isBehind[i - 1] ? .lit : .open, below: RoadPiece = isBehind[i] ? .lit : .open
                        switch stop {
                        case .deadline(let deadline): DeadlineStop(data: data, deadline: deadline, above: above, below: below)
                        case .hint(let id, let text): HintStop(id: id, text: text, outcome: outcomes[i], above: above, below: below)
                        }
                    }
                    RoadStop(above: isBehind.last == true ? .lit : .open, below: .none) { HazardGate() } content: {
                        Text("\(mission.name) starts here")
                            .headingFont(20)
                            .foregroundStyle(.caution)
                            .padding(.vertical, 10)
                            .frame(minHeight: 52)
                    }
                }
            }
        }
        if !during.isEmpty {
            // Free-form notes can also refer to the next mission. Only label confirmed pickups as such.
            let title = deadlines.contains(where: \.isDuringMission) ? ui("During the mission") : ui("Do not miss")
            PageSection(title, detail: count(during.map { outcome($0, play) })) {
                VStack(spacing: 0) {
                    ForEach(during) { stop in
                        switch stop {
                        case .deadline(let deadline): DeadlineStop(data: data, deadline: deadline, above: .none, below: .none)
                        case .hint(let id, let text): HintStop(id: id, text: text, outcome: outcome(stop, play), above: .none, below: .none)
                        }
                    }
                }
            }
        }
    }

    private func outcome(_ stop: Stop, _ play: Playthrough) -> Playthrough.Outcome {
        switch stop {
        case .deadline(let deadline): return play.outcome(deadline)
        case .hint(let id, _): return play.outcome(ofHint: id)
        }
    }

    private func count(_ outcomes: [Playthrough.Outcome]) -> String {
        let missed = outcomes.filter { $0 == .missed }.count
        return ui("%lld of %lld", outcomes.filter { $0 == .done }.count, outcomes.count) + (missed == 0 ? "" : ui(", %lld missed", missed))
    }
}

/// Only the circle changes progress. Tapping the text while reading is harmless.
private struct HintStop: View {
    let id: String
    let text: String
    let outcome: Playthrough.Outcome
    let above: RoadPiece
    let below: RoadPiece
    @Environment(ProgressStore.self) private var progress

    private func press() { progress.press(hint: id) }
    private func miss() { progress.miss(hint: id) }

    var body: some View {
        RoadStop(above: above, below: below) {
            OutcomeButton(outcome: outcome, press: press, miss: miss) {
                TickFace(isOn: outcome == .done, isMissed: outcome == .missed, ring: .caution, size: 30, onRoad: above != .none || below != .none)
            }
        } content: {
            VStack(alignment: .leading, spacing: 3) {
                Text(text).font(.body.weight(.medium)).foregroundStyle(outcome == .open ? .ink : .inkTertiary)
                if outcome == .missed { Text("Missed").font(.subheadline).foregroundStyle(.inkTertiary) }
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityValue(outcome.spoken)
        .accessibilityAddTraits(.isToggle)
        .accessibilityAction { press() }
        .accessibilityActions { if outcome == .open { Button("Mark as missed", action: miss) } }
    }
}

// MARK: - Story

/// What happens and what your choices lead to. Hidden for missions further down the road.
struct MissionStorySection: View {
    let mission: Mission
    let decisions: [Decision]
    /// Finished or startable now.
    let isOpen: Bool
    @Binding var isRevealed: Bool

    var body: some View {
        if mission.description != nil || !decisions.isEmpty {
            if isOpen || isRevealed {
                if let description = mission.description {
                    PageSection(ui("What you do")) {
                        Text(description).font(.body).lineSpacing(3).foregroundStyle(.ink).padding(.horizontal, Space.margin)
                    }
                }
                if !decisions.isEmpty {
                    PageSection(decisions.count == 1 ? ui("Your choice") : ui("Your choices")) {
                        VStack(alignment: .leading, spacing: 24) {
                            ForEach(decisions) { DecisionCards(decision: $0) }
                        }
                        .padding(.horizontal, Space.margin)
                    }
                }
            } else {
                PageSection(ui("What you do")) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(decisions.isEmpty ? ui("Hidden because it tells you what happens.") : ui("Hidden because it tells you what happens and what your choice leads to."))
                            .font(.body).foregroundStyle(.inkSecondary)
                        Button { withAnimation(.easeOut(duration: 0.25)) { isRevealed = true } } label: { Label("Show spoilers", systemImage: "eye.fill") }
                            .buttonStyle(.secondary)
                    }
                    .padding(.horizontal, Space.margin)
                }
            }
        }
    }
}

private struct DecisionCards: View {
    let decision: Decision

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title = decision.title { Text(title).font(.headline).foregroundStyle(.ink).accessibilityAddTraits(.isHeader) }
            ForEach(decision.options) { option in
                VStack(alignment: .leading, spacing: 6) {
                    Text(option.choice).font(.headline).foregroundStyle(.ink)
                    if !option.immediate.isEmpty { Text(option.immediate) }
                    if !option.longTerm.isEmpty { Text("Later: ").fontWeight(.semibold).foregroundStyle(Color.ink) + Text(option.longTerm) }
                    VStack(alignment: .leading, spacing: 6) {
                        ChoiceTags(option: option)
                    }
                    .padding(.top, 2)
                }
                .font(.subheadline)
                .foregroundStyle(.inkSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Afterwards

struct AfterwardsSection: View {
    let data: GameData
    let mission: Mission

    /// Entries that open, by category. Later parts of a side-quest chain wait for the part before them.
    private var opened: [(category: ChecklistCategory, items: [Item])] {
        let items = Dictionary(grouping: data.itemsUnlocked(by: mission).filter { $0.prerequisites.isEmpty && $0.requiresDiscovery != true }) { data.category(ofItem: $0.id)?.id ?? "" }
        return data.checklist.categories.compactMap { category in items[category.id].map { (category, $0) } }
    }

    var body: some View {
        let opened = opened, trophies = data.trophies(earnedBy: mission)
        let rewards = mission.rewards ?? [], unlocks = mission.unlocks ?? []
        if !(opened.isEmpty && trophies.isEmpty && rewards.isEmpty && unlocks.isEmpty) {
            PageSection(ui("Afterwards")) {
                VStack(alignment: .leading, spacing: 0) {
                    if !rewards.isEmpty { facts(ui("You get"), rewards, symbol: "gift.fill") }
                    if !unlocks.isEmpty { facts(ui("Opens up"), unlocks, symbol: "lock.open.fill") }
                    ForEach(opened, id: \.category.id) { group in
                        // A long list has its own screen.
                        if group.category.id == "optional" || group.items.count <= 3 {
                            ForEach(group.items) { EntryRow(data: data, item: $0) }
                        } else {
                            OpenedCategoryRow(data: data, category: group.category, count: group.items.count)
                        }
                    }
                    ForEach(trophies) { TrophyEarnedRow(data: data, trophy: $0) }
                }
            }
        }
    }

    private func facts(_ title: String, _ lines: [String], symbol: String) -> some View {
        FactRow(symbol: symbol) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.footnote.weight(.medium)).foregroundStyle(.inkTertiary)
                ForEach(lines, id: \.self) { Text($0).font(.callout.weight(.medium)).foregroundStyle(.ink) }
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.vertical, 5)
        .overlay(alignment: .bottom) { Hairline() }
        .padding(.horizontal, Space.margin)
    }
}

private struct OpenedCategoryRow: View {
    let data: GameData
    let category: ChecklistCategory
    let count: Int
    @Environment(Router.self) private var router

    var body: some View {
        LinkRow(title: category.name, detail: ui("%lld open up", count)) { router.open(.category(category.id)) } icon: {
            SymbolDisc(category, data: data, size: 36)
        }
    }
}

private struct TrophyEarnedRow: View {
    let data: GameData
    let trophy: Trophy
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        let state = progress.play(data).state(of: trophy), isEarned = state.isEarned
        LinkRow(title: state.isSpoiler ? ui("Hidden trophy") : trophy.name, detail: isEarned ? ui("%@ trophy, earned", ui(trophy.grade)) : ui("%@ trophy", ui(trophy.grade))) { router.open(.trophy(trophy.id)) } icon: {
            Medal(grade: Grade(trophy.grade), isEarned: isEarned, size: 36) { Image(systemName: "trophy.fill").font(.system(size: 15)) }
        }
    }
}

private struct LinkRow<Icon: View>: View {
    let title: String
    let detail: String
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(.ink)
                    Text(detail).font(.subheadline).foregroundStyle(.inkSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track).accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 60)
        }
        .buttonStyle(.row)
        .overlay(alignment: .bottom) { Hairline() }
        .padding(.horizontal, Space.margin)
    }
}

// MARK: - Neighbours

/// The missions before and after this one in story order.
struct NeighbourButtons: View {
    let previous: Mission?
    let next: Mission?
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            if let previous { button(previous, isNext: false) }
            if let next { button(next, isNext: true) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Space.margin)
        .padding(.top, Space.section)
    }

    private func button(_ mission: Mission, isNext: Bool) -> some View {
        Button { open(mission) } label: {
            HStack(spacing: 8) {
                if !isNext { chevron("chevron.left") }
                VStack(alignment: isNext ? .trailing : .leading, spacing: 1) {
                    Text("\(mission.number)").font(.footnote.weight(.medium)).foregroundStyle(.inkTertiary)
                    Text(mission.name).font(.subheadline.weight(.semibold)).foregroundStyle(.ink)
                }
                .multilineTextAlignment(isNext ? .trailing : .leading)
                .frame(maxWidth: .infinity, alignment: isNext ? .trailing : .leading)
                if isNext { chevron("chevron.right") }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity)
            .background(.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.row)
        .accessibilityLabel(ui("%@ mission, %lld, %@", isNext ? ui("Next") : ui("Previous"), mission.number, mission.name))
    }

    /// Going back and forth must not pile up screens: the one you came from is a step back.
    private func open(_ mission: Mission) {
        let path = router.paths[router.tab] ?? []
        if path.dropLast().last == .mission(mission.id) { router.paths[router.tab] = Array(path.dropLast()) } else { router.open(.mission(mission.id)) }
    }

    private func chevron(_ name: String) -> some View {
        Image(systemName: name).font(.footnote.weight(.bold)).foregroundStyle(.inkSecondary)
    }
}
