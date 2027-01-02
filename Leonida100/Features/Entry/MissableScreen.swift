import SwiftUI

/// Something the story takes away: what it is, until when, and what is lost without it.
struct MissableScreen: View {
    let data: GameData
    let missable: Missable
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        let play = progress.play(data), outcome = play.outcome(missable), quests = play.quests(of: missable)
        DetailPage(title: missable.title, hasHero: missable.location != nil) {
            header(outcome)
        } content: {
            if outcome != .done {
                DeadlineCard(data: data, deadline: missable.deadline, consequence: missable.consequence, mission: data.mission(missable.before),
                             trophyName: missable.trophyRisk, isPast: play.isClosed(missable))
                    .padding(.top, 20)
            }
            let ids = [missable.id] + quests.map(\.id) + [missable.missionPickup].compactMap { $0 }
            GlitchLinks(play: play, ids: ids, isCurrent: outcome == .open && !play.isClosed(missable))
            facts
            if !quests.isEmpty {
                PageSection(!play.isSideQuest(missable) ? ui("On the checklist") : quests.count == 1 ? ui("Side quest") : ui("Side quests")) {
                    VStack(spacing: 0) { ForEach(quests) { EntryRow(data: data, item: $0) } }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                if missable.note == nil { StatusNote(status: missable.status) }
                SourceFooter(sources: missable.sources)
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, 20)
        } actions: {
            EntryActions(word: ui("Done"), outcome: outcome, isClosed: play.isClosed(missable), press: { progress.press(missable, data: data) },
                         miss: { progress.miss(missable, data: data) },
                         showMap: missable.location == nil ? nil : { router.showOnMap(.missable(missable.id)) })
        } tools: {
            ReportMenu(name: missable.title, id: missable.id)
        }
    }

    private func header(_ outcome: Playthrough.Outcome) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let spot = missable.location {
                MapHero(data: data, spot: spot.point, name: missable.title) { router.showOnMap(.missable(missable.id)) }
            } else {
                SymbolDisc(url: nil, fallback: "hourglass", size: 72).padding(.horizontal, Space.margin).padding(.top, 8)
            }
            VStack(alignment: .leading, spacing: 6) {
                EntryTitle(name: missable.title)
                if let place = missable.location?.label { Text(place).placeFont(.title3).foregroundStyle(.inkSecondary) }
                if let chapter = data.chapter(missable.chapter) { Text(chapter.label).font(.subheadline).foregroundStyle(.inkSecondary) }
                if outcome == .done { DoneLabel(word: ui("Done")).padding(.top, 2) }
                if outcome == .missed { MissedLabel().padding(.top, 2) }
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, missable.location == nil ? 14 : -22)
        }
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let trigger = missable.trigger { Fact(label: ui("What to do"), symbol: "target", text: trigger) }
            if let character = missable.character { PersonFact(character: character) }
            if let blocks = missable.blocks100 {
                Fact(label: ui("For 100%"), symbol: "percent", text: blocks ? ui("Needed. Without it 100% is out of reach.") : ui("Not needed. You can still reach 100% without it."))
            }
            if let note = missable.note { Fact(label: ui("Good to know"), symbol: "info.circle.fill", text: note) }
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 14)
    }
}
