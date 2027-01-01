import SwiftUI

/// A mission or side quest that can be started now: tick, name, contact or place. Tapping the name opens it.
private struct OpenRow: View {
    let id: String
    let title: String
    var detail: String?
    var warning: String?
    var contact: String?
    let route: Route
    let tick: () -> Void
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
        HStack(spacing: 6) {
            TickButton(isOn: progress.active.checked.contains(id), label: title, action: tick)
            Button { router.open(route) } label: {
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.body.weight(.semibold)).foregroundStyle(.ink)
                        if let detail { Text(detail).font(.subheadline).foregroundStyle(.inkSecondary) }
                        if let warning { Text(warning).font(.subheadline).foregroundStyle(.caution) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let contact { Text(contact).placeFont(.body).foregroundStyle(.inkSecondary) }
                }
                .padding(.vertical, 8)
                .frame(minHeight: 54)
            }
            .buttonStyle(.row)
        }
        .padding(.leading, Space.margin - 8)
        .padding(.trailing, Space.margin)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin + 42) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, detail, contact, warning].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue("Not done")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.open(route) }
        .accessibilityAction(named: "Mark as done") { tick() }
        .transition(.opacity)
    }
}

private struct ShowAllButton: View {
    let count: Int
    @Binding var isOn: Bool

    var body: some View {
        if count > 4 {
            Button(isOn ? ui("Show fewer") : ui("Show all %lld", count)) { withAnimation(.snappy(duration: 0.35)) { isOn.toggle() } }
                .buttonStyle(SecondaryButtonStyle(fill: .surface))
                .padding(.horizontal, Space.margin)
        }
    }
}

/// Parallel missions: the story often has two to four open at once.
struct AlsoPossible: View {
    let data: GameData
    let missions: [Mission]
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        if !missions.isEmpty {
            let play = progress.play(data)
            PageSection(ui("Also possible now")) {
                VStack(spacing: 0) {
                    ForEach(missions) { mission in
                        OpenRow(id: mission.id, title: mission.name, detail: "\(mission.character), \(mission.region)",
                                warning: warning(mission, play), route: .mission(mission.id)) { progress.tick(mission, data: data) }
                    }
                }
            }
        }
    }

    private func warning(_ mission: Mission, _ play: Playthrough) -> String? {
        if play.endsChapter(mission) { return ui("Point of no return") }
        let lost = play.lost(byStarting: mission)
        return lost.isEmpty ? nil : lost.count == 1 ? ui("Closes “%@”", lost[0].title) : ui("Closes %lld side tasks", lost.count)
    }
}

/// Everything the chapter takes away, as stops on one road, with a sign where a mission ends the chance.
struct BeforeYouGo: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    private enum Row: Identifiable {
        case stop(Playthrough.Deadline)
        case gate(Mission, isFinal: Bool)

        var id: String {
            switch self {
            case .stop(let deadline): return deadline.id
            case .gate(let mission, _): return "gate-" + mission.id
            }
        }
    }

    var body: some View {
        let play = progress.play(data), deadlines = play.deadlines
        if !deadlines.isEmpty {
            let rows = rows(deadlines, play), start: RoadPiece = hasStarted(play) ? .lit : .none
            PageSection(ui("Before you go"), detail: ui("%lld left", deadlines.count)) {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        stop(row, above: row.id == rows.first?.id ? start : .open, below: row.id == rows.last?.id ? .none : .open)
                            .transition(.opacity)
                    }
                }
            }
        }
    }

    @ViewBuilder private func stop(_ row: Row, above: RoadPiece, below: RoadPiece) -> some View {
        switch row {
        case .stop(let deadline):
            DeadlineStop(data: data, deadline: deadline, above: above, below: below)
        case .gate(let mission, let isFinal):
            RoadStop(above: above, below: below) {
                if isFinal { HazardGate() } else { flag }
            } content: {
                Button { router.open(.mission(mission.id)) } label: { gateText(mission, isFinal: isFinal) }
                    .buttonStyle(.row)
                    .accessibilityHint(isFinal ? ui("Point of no return. Everything above is gone after this.") : ui("Everything above is gone after this."))
            }
        }
    }

    private var flag: some View {
        Image(systemName: "flag.fill")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.inkSecondary)
            .frame(width: 32, height: 32)
            .background(.well, in: Circle())
            .accessibilityHidden(true)
    }

    private func gateText(_ mission: Mission, isFinal: Bool) -> some View {
        Group {
            if isFinal {
                Text("\(mission.name) starts here").headingFont(20).foregroundStyle(.caution)
            } else {
                Text("\(mission.name) starts here").font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
    }

    /// Deadlines in story order, each group followed by the mission that ends it.
    private func rows(_ deadlines: [Playthrough.Deadline], _ play: Playthrough) -> [Row] {
        let final = data.missions(in: play.chapter).first { play.endsChapter($0) && !play.isDone($0.id) }
        var groups: [Int: (end: Mission?, stops: [Playthrough.Deadline])] = [:]
        if let final { groups[final.number] = (final, []) }
        for deadline in deadlines {
            let end = play.lastChance(deadline) ?? final
            groups[end?.number ?? .max, default: (end, [])].stops.append(deadline)
        }
        var rows: [Row] = []
        for (_, group) in groups.sorted(by: { $0.key < $1.key }) {
            rows += group.stops.map { Row.stop($0) }
            if let end = group.end { rows.append(.gate(end, isFinal: end.id == final?.id)) }
        }
        return rows
    }

    /// Something with a deadline is already done, so the road arrives lit.
    private func hasStarted(_ play: Playthrough) -> Bool {
        data.missables.contains { $0.chapter == play.chapter && play.isDone($0) }
            || data.items(in: "optional").contains { $0.chapter == play.chapter && $0.availableUntil != nil && play.isDone($0.id) }
    }
}

struct OpenSideQuests: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @State private var showsAll = false

    var body: some View {
        let quests = progress.play(data).openSideQuests
        if !quests.isEmpty {
            PageSection(ui("Side quests open now"), detail: "\(quests.count)") {
                VStack(spacing: 0) {
                    ForEach(showsAll ? quests : Array(quests.prefix(4))) { quest in
                        OpenRow(id: quest.id, title: quest.title, contact: quest.contact ?? quest.region, route: .item(quest.id)) { progress.tick(quest, data: data) }
                    }
                }
                ShowAllButton(count: quests.count, isOn: $showsAll)
            }
        }
    }
}

private extension Item {
    /// Who the side quest is for, if its group is a person. The data has no flag for that, but it
    /// writes other groups like "Hidden encounters" in lower case, apart from these two.
    var contact: String? {
        guard let group, !["Alien Dreams", "Dodos Rising"].contains(group) else { return nil }
        return group.split(separator: " ").allSatisfy { $0.first?.isUppercase == true } ? group : nil
    }
}

/// Unlocked counters: what is nearly done or has nothing to spare comes first.
struct OpenActivities: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsAll = false

    var body: some View {
        let play = progress.play(data), open = sorted(play)
        if !open.isEmpty {
            PageSection(ui("Also open"), detail: open.count == 1 ? ui("1 activity") : ui("%lld activities", open.count)) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize >= .xxLarge ? 1 : 2), spacing: 12) {
                    ForEach(showsAll ? open : Array(open.prefix(4))) { CounterCard(data: data, category: $0, value: play.count($0)) }
                }
                .padding(.horizontal, Space.margin)
                ShowAllButton(count: open.count, isOn: $showsAll)
            }
        }
    }

    private func sorted(_ play: Playthrough) -> [ChecklistCategory] {
        func rank(_ category: ChecklistCategory) -> Double { play.fraction(category) + (category.spare == 0 ? 0.25 : 0) }
        return play.openActivities.enumerated()
            .sorted { a, b in
                let first = rank(a.element), second = rank(b.element)
                return first == second ? a.offset < b.offset : first > second
            }
            .map(\.element)
    }
}

private struct CounterCard: View {
    let data: GameData
    let category: ChecklistCategory
    let value: Int
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.open(.category(category.id)) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SymbolDisc(category, data: data, size: 34)
                    Text(category.name).font(.subheadline.weight(.medium)).foregroundStyle(.inkSecondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                CountLabel(value: category.amountText(value), needed: category.amountText(category.required), size: 34).minimumScaleFactor(0.5)
                CountBar(value: value, needed: category.required, total: category.total)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 116, maxHeight: .infinity, alignment: .leading)
            .background(.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(category.name)
        .accessibilityValue("\(category.amountText(value)) of \(category.amountText(category.required)), \(category.status(value))")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.open(.category(category.id)) }
    }
}

/// After the story every category that is not complete, nearly finished ones first.
struct LeftForHundred: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        let play = progress.play(data)
        let open = data.checklist.categories.filter { !play.isComplete($0) }.sorted { play.fraction($0) > play.fraction($1) }
        if !open.isEmpty {
            SectionHeader(ui("Left for 100%"), detail: ui("%lld of %lld complete", play.completeCategories, data.checklist.categories.count))
                .padding(.top, Space.section)
            ForEach(open) { CategoryRow(data: data, category: $0) }
        }
    }
}

struct ChoicesAhead: View {
    let data: GameData
    let missions: [Mission]

    var body: some View {
        let ahead = missions.filter { !data.decisions(in: $0).isEmpty }
        if !ahead.isEmpty {
            PageSection(ui("Choices ahead")) {
                ForEach(ahead) { mission in
                    ForEach(data.decisions(in: mission)) { ChoiceAhead(decision: $0, mission: mission) }
                }
            }
        }
    }
}

/// The options stand there at once. What comes of them can give the story away, so it takes a tap.
private struct ChoiceAhead: View {
    let decision: Decision
    let mission: Mission
    @Environment(Router.self) private var router
    @State private var showsOutcomes = false

    private var name: String { decision.title ?? mission.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { router.open(.mission(mission.id)) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.body.weight(.semibold)).foregroundStyle(.ink)
                    if decision.title != nil { Text("In “\(mission.name)”").font(.subheadline).foregroundStyle(.inkSecondary) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.row)
            .accessibilityHint("Opens the mission")
            ForEach(decision.options) { OptionRow(option: $0, showsOutcome: showsOutcomes) }
            if !showsOutcomes {
                // In line with the options and no big button: several choices can be ahead at once.
                Button { withAnimation(.snappy(duration: 0.3)) { showsOutcomes = true } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "eye.fill").frame(minWidth: 22)
                        Text("Show the outcomes")
                    }
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.go)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.row)
                .accessibilityLabel("Show the outcomes of \(name)")
            }
        }
        .padding(.bottom, showsOutcomes ? 18 : 6)
        .overlay(alignment: .bottom) { Hairline() }
        .padding(.horizontal, Space.margin)
    }
}

/// Trophies of this chapter; after the story all that are missing.
struct TrophiesInReach: View {
    let data: GameData
    let isStoryDone: Bool
    @Environment(ProgressStore.self) private var progress
    @State private var showsAll = false

    var body: some View {
        let play = progress.play(data)
        let open = data.trophies.trophies.map(play.state).filter { !$0.isEarned && (isStoryDone || $0.chapter == play.chapter) }
        if !open.isEmpty {
            PageSection(isStoryDone ? ui("Trophies left") : ui("Trophies in this chapter"), detail: "\(open.count)") {
                VStack(spacing: 0) {
                    ForEach(showsAll ? open : Array(open.prefix(4))) { TrophyRow(data: data, state: $0).transition(.opacity) }
                }
                ShowAllButton(count: open.count, isOn: $showsAll)
            }
        }
    }
}
