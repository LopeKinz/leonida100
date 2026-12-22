import SwiftUI

/// What your decisions change: the systems behind them, then every decision by chapter.
struct ChoicesPage: View {
    let data: GameData
    @AppStorage(SpoilerGate.key) private var revealed = 0
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        let choices = data.choices
        PageSection("How choices count") {
            VStack(spacing: 0) {
                ForEach(choices.systems) { SystemRow(system: $0) }
            }
            .padding(.horizontal, Space.margin)
        }
        if !choices.relationshipLevels.isEmpty { LevelSection(levels: choices.relationshipLevels) }
        if !choices.criminalProfiles.isEmpty { ProfileSection(names: choices.criminalProfiles, note: choices.profileNote) }
        ForEach(data.chapters) { chapter in
            let decisions = decisions(in: chapter)
            if !decisions.isEmpty {
                heading(chapter, count: decisions.count)
                if SpoilerGate.isOpen(chapter.number, current: progress.currentChapter, revealed: revealed) {
                    ForEach(decisions) { DecisionRow(data: data, decision: $0) }
                } else {
                    SpoilerGate(chapter: chapter)
                }
            }
        }
        SourceFooter(sources: distinct(choices.systems.flatMap(\.sources) + choices.decisions.flatMap(\.sources)))
            .padding(.horizontal, Space.margin)
            .padding(.top, Space.section)
    }

    private func heading(_ chapter: Chapter, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(chapter.name).signFont(36).foregroundStyle(.ink)
            Text(count == 1 ? "1 decision" : "\(count) decisions").font(.subheadline).foregroundStyle(.inkTertiary)
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, Space.section)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// By mission number; a decision outside a mission stays behind the one it follows in the data.
    private func decisions(in chapter: Chapter) -> [Decision] {
        var latest = 0
        let numbered = data.choices.decisions.filter { $0.chapter == chapter.number }.map { decision -> (Decision, Int) in
            let number = data.mission(decision.missionId)?.number ?? latest
            latest = max(latest, number)
            return (decision, number)
        }
        return numbered.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0)
    }
}

/// Every text once, in the order of appearance.
func distinct(_ texts: [String]) -> [String] {
    var seen: Set<String> = []
    return texts.filter { seen.insert($0).inserted }
}

// MARK: - Systems

private struct SystemRow: View {
    let system: GameSystem

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 18) {
                list("Raises it", system.raises, symbol: "arrow.up", color: .go)
                list("Lowers it", system.lowers, symbol: "arrow.down", color: .caution)
                paragraph("How it changes", system.howItChanges)
                paragraph("What it does", system.effects)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
            .padding(.bottom, 18)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(system.name).font(.body.weight(.semibold)).foregroundStyle(.ink)
                if let summary = system.summary { Text(summary).font(.subheadline).foregroundStyle(.inkSecondary) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 13)
        }
        .tint(.inkSecondary)
        .overlay(alignment: .bottom) { Hairline() }
    }

    @ViewBuilder private func list(_ title: String, _ entries: [String]?, symbol: String, color: Color) -> some View {
        if let entries, !entries.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).headingFont(20).foregroundStyle(color).accessibilityAddTraits(.isHeader)
                ForEach(entries, id: \.self) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: symbol).font(.footnote.weight(.bold)).foregroundStyle(color).accessibilityHidden(true)
                        Text(entry).foregroundStyle(.ink)
                    }
                    .font(.callout)
                }
            }
        }
    }

    @ViewBuilder private func paragraph(_ title: String, _ text: String) -> some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).headingFont(20).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                Text(text).font(.callout).foregroundStyle(.inkSecondary)
            }
        }
    }
}

private struct LevelSection: View {
    let levels: [RelationshipLevel]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let top = max(0, levels.map(\.level).max() ?? 0)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 14))
        PageSection("Relationship levels") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(levels) { level in
                    layout {
                        hearts(level.level, of: top)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(level.name).font(.body.weight(.semibold)).foregroundStyle(.ink)
                            if let note = level.note { Text(note).font(.subheadline).foregroundStyle(.inkSecondary) }
                        }
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue("\(level.level) of \(top) hearts")
                }
            }
            .padding(.horizontal, Space.margin)
        }
    }

    private func hearts(_ count: Int, of top: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<top, id: \.self) { index in
                Image(systemName: index < count ? "heart.fill" : "heart").foregroundStyle(index < count ? .ink : .track)
            }
        }
        .font(.footnote)
        .accessibilityHidden(true)
    }
}

private struct ProfileSection: View {
    let names: [String]
    let note: String

    var body: some View {
        PageSection("Criminal profiles", detail: "Best to worst") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                    FactRow {
                        Text("\(index + 1)").signFont(24).foregroundStyle(.inkTertiary).fixedSize()
                    } content: {
                        Text(name).font(.body.weight(.semibold)).foregroundStyle(.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
                if !note.isEmpty { Text(note).font(.callout).foregroundStyle(.inkSecondary).padding(.top, 10) }
            }
            .padding(.horizontal, Space.margin)
        }
    }
}

// MARK: - Decisions

private struct DecisionRow: View {
    let data: GameData
    let decision: Decision
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let mission = data.mission(decision.missionId) {
                Button { router.open(.mission(mission.id)) } label: {
                    HStack(spacing: 10) {
                        title
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.row)
                .accessibilityHint("Opens the mission")
            } else {
                title.accessibilityElement(children: .combine)
            }
            ForEach(decision.options) { OptionRow(option: $0) }
        }
        .padding(.top, 10)
        .padding(.bottom, 18)
        .padding(.horizontal, Space.margin)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin) }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(decision.mission).headingFont(22).foregroundStyle(.ink)
            if let title = decision.title { Text(title).font(.subheadline).foregroundStyle(.inkSecondary) }
        }
        .multilineTextAlignment(.leading)
    }
}

/// What to choose and what comes of it. Also on Now.
struct OptionRow: View {
    let option: DecisionOption

    private var isBest: Bool { option.best == true }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: isBest ? "checkmark.seal.fill" : "arrow.turn.down.right")
                .font(.callout.weight(.semibold))
                .foregroundStyle(isBest ? .go : .road)
                .frame(minWidth: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(option.choice).font(.body.weight(.semibold)).foregroundStyle(.ink)
                ForEach([option.immediate, option.longTerm].filter { !$0.isEmpty }, id: \.self) {
                    Text($0).font(.subheadline).foregroundStyle(.inkSecondary)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { ChoiceTags(option: option) }
                    VStack(alignment: .leading, spacing: 5) { ChoiceTags(option: option) }
                }
                .padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
