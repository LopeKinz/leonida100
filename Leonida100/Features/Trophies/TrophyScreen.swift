import SwiftUI

struct TrophyScreen: View {
    let data: GameData
    let trophy: Trophy
    @Environment(ProgressStore.self) private var progress
    @State private var isRevealed = false

    var body: some View {
        let play = progress.play(data), state = play.state(of: trophy)
        if state.isSpoiler && !isRevealed {
            DetailPage(title: ui("Hidden trophy")) {
                ConcealedHeader(state: state, chapter: data.chapter(trophy.chapter)?.shortLabel)
            } content: {
            } actions: {
                Button("Show trophy") { withAnimation(.easeInOut(duration: 0.25)) { isRevealed = true } }.buttonStyle(.secondary)
            } tools: {
                ReportMenu(name: trophy.name, id: trophy.id)
            }
        } else if state.reason != nil {
            DetailPage(title: trophy.name) {
                TrophyHeader(state: state)
            } content: {
                TrophyDetails(data: data, play: play, state: state)
            } tools: {
                ReportMenu(name: trophy.name, id: trophy.id)
            }
        } else {
            DetailPage(title: trophy.name) {
                TrophyHeader(state: state)
            } content: {
                TrophyDetails(data: data, play: play, state: state)
            } actions: {
                EarnButton(isEarned: state.isEarned) {
                    isRevealed = true  // taking the tick back must not hide the page you are reading
                    progress.tick(trophy, data: data)
                }
            } tools: {
                ReportMenu(name: trophy.name, id: trophy.id)
            }
        }
    }
}

private struct EarnButton: View {
    let isEarned: Bool
    let action: () -> Void

    var body: some View {
        ZStack {
            if isEarned {
                Button(action: action) { Label("Mark as open", systemImage: "arrow.uturn.backward") }.buttonStyle(.secondary)
            } else {
                Button(action: action) { Label("Mark earned", systemImage: "checkmark") }.buttonStyle(.primary)
            }
        }
    }
}

private struct ConcealedHeader: View {
    let state: TrophyState
    let chapter: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TrophyMedal(state: state, isConcealed: true, size: 96).padding(.bottom, 8)
            Text("Hidden trophy").signFont(48).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            Text([ui("%@ trophy", ui(state.grade.rawValue)), chapter].compactMap { $0 }.joined(separator: ", ")).font(.headline).foregroundStyle(.inkSecondary)
            Text("Its name and description could spoil the story.").font(.body).foregroundStyle(.ink)
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 12)
    }
}

private struct TrophyHeader: View {
    let state: TrophyState

    var body: some View {
        let trophy = state.trophy
        VStack(alignment: .leading, spacing: 10) {
            TrophyMedal(state: state, size: 96)
                .shadow(color: .black.opacity(state.isEarned ? 0.35 : 0), radius: 9, y: 7)
                .padding(.bottom, 8)
            Text(trophy.name).signFont(48).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(ui("%@ trophy", ui(state.grade.rawValue)) + (trophy.gamerscore > 0 ? ui(", %lld Gamerscore on Xbox", trophy.gamerscore) : ""))
                .font(.headline).foregroundStyle(.inkSecondary)
            Text(trophy.description).font(.title3).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            if let earned = state.earnedText {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").font(.title3).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Earned").font(.headline)
                        Text(earned).font(.subheadline)
                    }
                }
                .foregroundStyle(.go)
                .padding(.top, 6)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 12)
    }
}

private struct TrophyDetails: View {
    let data: GameData
    let play: Playthrough
    let state: TrophyState
    @Environment(Router.self) private var router

    var body: some View {
        let trophy = state.trophy, missables = play.missables(for: trophy)
        let missions = (trophy.autoEarn?.missions ?? []).compactMap { data.mission($0) }
        // Ticked by hand: the game counted differently, so "31 to go" would contradict it.
        if let goal = state.goal, !state.isEarned || state.reason != nil { GoalRow(data: data, goal: goal).padding(.top, 26) }
        GlitchLinks(play: play, ids: [trophy.id], isCurrent: !state.isEarned)

        let missing = play.missingGroups(for: trophy)
        if !missing.isEmpty, !state.isEarned {
            PageSection(ui("Still missing")) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("One win per group. Tap a group for a suggested entry.")
                        .font(.subheadline).foregroundStyle(.inkSecondary)
                    ForEach(missing) { item in
                        FactLink(label: item.group ?? item.title, symbol: "scope", text: item.title, isDone: false) {
                            router.open(.item(item.id))
                        }
                    }
                }
                .padding(.horizontal, Space.margin)
            }
        }

        PageSection(ui("How to get it")) {
            VStack(alignment: .leading, spacing: 10) {
                Text(trophy.howToGet).font(.body).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
                if let note = trophy.chapterNote {
                    FactRow(symbol: "book.fill") { Text(note).font(.callout).foregroundStyle(.inkSecondary) }
                }
                if trophy.comesWith100 == true && trophy.autoEarn?.rule != "100%" {
                    FactRow(symbol: "checkmark.seal.fill") { Text("You get it on the way to 100% completion.").font(.callout).foregroundStyle(.inkSecondary) }
                }
                if let tips = trophy.tips { TipLine(text: tips).padding(.top, 4) }
            }
            .padding(.horizontal, Space.margin)
        }

        if !missions.isEmpty {
            PageSection(missions.count == 1 ? ui("Mission that earns it") : ui("Missions that earn it")) {
                VStack(spacing: 0) {
                    ForEach(missions) { MissionLink(mission: $0, chapter: data.chapter($0.chapter)?.shortLabel, isDone: play.isDone($0.id)) }
                }
            }
        }

        if trophy.missableReason != nil || !missables.isEmpty {
            PageSection(ui("Why it can be missed")) {
                VStack(alignment: .leading, spacing: 8) {
                    if let reason = trophy.missableReason {
                        Text(reason).font(.body).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true).padding(.horizontal, Space.margin)
                    }
                    ForEach(missables) { MissableLink(missable: $0, outcome: play.outcome($0)) }
                }
            }
        }

        SourceFooter(sources: trophy.sources).padding(.horizontal, Space.margin).padding(.top, Space.section)
    }
}

/// Live counter; opens the category it counts, or the way to platinum.
private struct GoalRow: View {
    let data: GameData
    let goal: TrophyGoal
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isDone = goal.value >= goal.target
        let status = isDone ? ui("Complete") : ui("%@ to go", goal.text(goal.target - goal.value))
        // Dollar amounts leave no room for the name on the same line.
        let layout = typeSize.isAccessibilitySize || goal.category?.isMoney == true ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                                  : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        Button(action: open) {
            HStack(alignment: .top, spacing: 14) {
                if let category = goal.category { SymbolDisc(category, data: data) } else { SymbolDisc(url: nil, fallback: "trophy.fill") }
                VStack(alignment: .leading, spacing: 6) {
                    layout {
                        Text(goal.name).font(.body.weight(.semibold)).foregroundStyle(.ink).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        CountLabel(value: goal.text(goal.value), needed: goal.text(goal.target), isDone: isDone)
                    }
                    CountBar(value: goal.value, needed: goal.target)
                    Text(status).font(.subheadline).foregroundStyle(isDone ? Color.go : .inkTertiary)
                }
            }
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(goal.name)
        .accessibilityValue("\(goal.text(goal.value)) of \(goal.text(goal.target)), \(status)")
        .accessibilityHint(goal.category == nil ? ui("Opens the way to platinum") : ui("Opens the category"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
    }

    private func open() {
        if let category = goal.category { router.open(.category(category.id)) } else { router.open(.roadmap) }
    }
}

private struct MissionLink: View {
    let mission: Mission
    let chapter: String?
    let isDone: Bool
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.open(.mission(mission.id)) } label: {
            HStack(spacing: 14) {
                MissionShield(number: mission.number, size: 24).frame(minWidth: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mission.name).font(.body.weight(.semibold)).foregroundStyle(.ink)
                    if let chapter { Text(chapter).font(.subheadline).foregroundStyle(.inkSecondary) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isDone { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.go).accessibilityLabel("Done") }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track).accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 60)
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
    }
}

private struct MissableLink: View {
    let missable: Missable
    let outcome: Playthrough.Outcome
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.open(.missable(missable.id)) } label: {
            HStack(spacing: 14) {
                Image(systemName: outcome == .done ? "checkmark.circle.fill" : outcome == .missed ? "xmark.circle.fill" : "hourglass")
                    .font(.title2)
                    .foregroundStyle(outcome == .done ? Color.go : .caution)
                    .frame(width: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(missable.title).font(.body.weight(.semibold)).foregroundStyle(.ink)
                    if outcome == .done {
                        Text("Done").font(.subheadline).foregroundStyle(.go)
                    } else {
                        Text(outcome == .missed ? ui("Missed") : missable.deadline).font(.subheadline.weight(.semibold)).foregroundStyle(.caution)
                        Text(missable.consequence).font(.subheadline).foregroundStyle(.inkSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track).accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 60)
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
    }
}
