import SwiftUI

/// The trophy half of the Progress tab. Its views go straight into the page's lazy stack.
struct TrophiesPage: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @State private var filter = Filter.open

    private enum Filter { case open, missable, earned, all }

    private struct Block: Identifiable {
        let title: String
        let rows: [TrophyState]
        var id: String { title }
    }

    var body: some View {
        let play = progress.play(data), states = data.trophies.trophies.map(play.state), blocks = blocks(states, chapter: play.chapter)
        Group {
            TrophyCoins(states: states)
            RoadmapRow(steps: data.trophies.steps?.count ?? 0)
            FilterBar(options: [(.open, ui("Open"), states.filter { !$0.isEarned }.count),
                                (.missable, ui("Can be missed"), states.filter { $0.risk != nil }.count),
                                (.earned, ui("Earned"), states.filter(\.isEarned).count),
                                (.all, ui("All"), states.count)], selection: $filter)
                .padding(.top, 14)
            ForEach(blocks) { block in
                SectionHeader(block.title)
                    .padding(.top, block.id == blocks.first?.id ? 24 : Space.section)
                    .padding(.bottom, 4)
                ForEach(block.rows) { state in
                    TrophyRow(data: data, state: state, isLater: (state.chapter ?? 0) > play.chapter, isLast: state.id == block.rows.last?.id)
                }
            }
            if blocks.isEmpty { hint.padding(.top, 40) }
        }
    }

    private func blocks(_ states: [TrophyState], chapter: Int) -> [Block] {
        switch filter {
        case .open:
            let groups = Dictionary(grouping: states.filter { !$0.isEarned }) { state -> String in
                if state.grade == .platinum || state.grade == .gold { return ui("Gold and platinum") }
                if let goal = state.goal, goal.value > 0 { return ui("Within reach") }
                guard let opens = state.chapter, opens >= chapter else { return ui("Any time") }
                return opens == chapter ? ui("In this chapter") : ui("Later")
            }
            return [Block(title: ui("Within reach"), rows: (groups[ui("Within reach")] ?? []).sorted { ($0.goal?.fraction ?? 0) > ($1.goal?.fraction ?? 0) }),
                    Block(title: ui("In this chapter"), rows: groups[ui("In this chapter")] ?? []),
                    Block(title: ui("Any time"), rows: groups[ui("Any time")] ?? []),
                    Block(title: ui("Later"), rows: (groups[ui("Later")] ?? []).sorted { ($0.chapter ?? 0) < ($1.chapter ?? 0) }),
                    Block(title: ui("Gold and platinum"), rows: groups[ui("Gold and platinum")] ?? [])].filter { !$0.rows.isEmpty }
        case .missable:
            return [Block(title: ui("Can be missed"), rows: states.filter { $0.risk != nil })].filter { !$0.rows.isEmpty }
        case .earned, .all:
            return Grade.allCases
                .map { grade in Block(title: ui(grade.rawValue), rows: states.filter { $0.grade == grade && (filter == .all || $0.isEarned) }) }
                .filter { !$0.rows.isEmpty }
        }
    }

    private var hint: EmptyHint {
        switch filter {
        case .open: return EmptyHint(title: ui("Every trophy earned"), text: ui("Nothing is left to do here."), symbol: "trophy.fill")
        case .missable: return EmptyHint(title: ui("Nothing left to miss"), text: ui("No open trophy depends on a deadline."), symbol: "checkmark.circle.fill")
        case .earned, .all: return EmptyHint(title: ui("No trophies yet"), text: ui("Tick missions and checklist entries. Trophies that follow from them appear here."), symbol: "trophy")
        }
    }
}

/// How many of each grade are earned, struck into the coins.
private struct TrophyCoins: View {
    let states: [TrophyState]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4)
        LazyVGrid(columns: columns, spacing: 18) {
            ForEach(Grade.allCases, id: \.self) { grade in
                let all = states.filter { $0.grade == grade }, earned = all.filter(\.isEarned).count
                VStack(spacing: 0) {
                    Medal(grade: grade, size: 74) {
                        Text("\(earned)").signFont(38, weight: .black).contentTransition(.numericText())
                    }
                    .shadow(color: .black.opacity(0.35), radius: 7, y: 6)
                    Text("of \(all.count)").font(.subheadline.weight(.semibold)).foregroundStyle(.ink).padding(.top, 9)
                    Text(ui(grade.rawValue)).font(.subheadline).foregroundStyle(.inkSecondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(ui(grade.rawValue)) trophies")
                .accessibilityValue("\(earned) of \(all.count) earned")
            }
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 22)
    }
}

private struct RoadmapRow: View {
    let steps: Int
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.open(.roadmap) } label: {
            HStack(spacing: 12) {
                FactSymbol(name: "point.topleft.down.to.point.bottomright.curvepath.fill")
                Text("The way to platinum").font(.body.weight(.semibold)).foregroundStyle(.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if steps > 0 { Text(steps == 1 ? ui("1 step") : ui("%lld steps", steps)).font(.subheadline).foregroundStyle(.inkTertiary) }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track).accessibilityHidden(true)
            }
            .frame(minHeight: 52)
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .padding(.top, 14)
    }
}

/// Also on Now.
struct TrophyRow: View {
    let data: GameData
    let state: TrophyState
    var isLater = false
    var isLast = false
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    private var name: String { state.isSpoiler ? ui("Hidden trophy") : state.trophy.name }
    /// A counter that has not started says what to do instead of "0 of 42".
    private var goal: TrophyGoal? {
        guard !state.isEarned, !state.isSpoiler, let goal = state.goal, goal.value > 0 || goal.category == nil else { return nil }
        return goal
    }
    private var line: String { state.isSpoiler ? ui("Could spoil the story. Open it to reveal.") : goal?.line ?? state.trophy.description }
    private var chapter: String? { isLater && !state.isEarned ? data.chapter(state.chapter)?.shortLabel : nil }
    private var warning: String? { state.risk.map { $0 == .open ? ui("Can be missed") : ui("Something was missed") } }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: open) {
                HStack(spacing: 14) {
                    TrophyMedal(state: state, isConcealed: state.isSpoiler)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.body.weight(.semibold)).foregroundStyle(.ink)
                        Text(line).font(.subheadline).foregroundStyle(.inkSecondary)
                        if let goal { CountBar(value: goal.value, needed: goal.target).padding(.top, 6) }
                        if let earned = state.earnedText {
                            Label(earned, systemImage: "checkmark").font(.footnote.weight(.semibold)).foregroundStyle(.go)
                        }
                        if let chapter { Text(chapter).font(.footnote).foregroundStyle(.inkTertiary) }
                        if let warning { CautionTag(text: warning, symbol: "hourglass").padding(.top, 4) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 13)
            }
            .buttonStyle(.row)
            if state.needsTick { TickButton(isOn: state.isEarned, label: name, action: tick) }
        }
        .padding(.leading, Space.margin)
        // The ring, not its touch area, ends on the margin.
        .padding(.trailing, state.needsTick ? Space.margin - 8 : Space.margin)
        .overlay(alignment: .bottom) { if !isLast { Hairline() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(ui(state.grade.rawValue))")
        .accessibilityValue([state.isEarned ? ui("Earned") : ui("Not earned"), line, state.earnedText, chapter, warning].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .accessibilityActions {
            if state.needsTick { Button(state.isEarned ? ui("Mark as open") : ui("Mark earned"), action: tick) }
        }
    }

    private func open() { router.open(.trophy(state.id)) }
    private func tick() { progress.tick(state.trophy, data: data) }
}
