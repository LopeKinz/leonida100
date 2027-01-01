import Foundation

/// A question the app can prepare the right facts for.
enum AskTopic: Hashable {
    case guide, plan
    case next
    /// What starting this mission takes away.
    case leaving(String)
    case missable
    case sideQuests
    case closest
    case trophies
}

struct AskSuggestion: Identifiable {
    let topic: AskTopic
    let text: String
    let symbol: String
    var id: AskTopic { topic }
}

/// One true statement about the player or the game, taken from the data. The model may only use
/// these, and they are shown as they are when it cannot answer.
struct AskFact: Identifiable, Sendable {
    let id: String
    let kind: String
    let title: String
    let detail: String
    let route: Route?

    var line: String { "\(kind): \(title). \(detail)" }
}

/// Finds the facts behind a question. The app looks them up, the model only words them.
struct AskFacts: Sendable {
    let play: Playthrough
    /// Second attempt after the first did not fit into the model's memory.
    var isCompact = false

    private var data: GameData { play.data }

    var suggestions: [AskSuggestion] {
        var list: [AskSuggestion] = []
        let next = play.nextMissions
        if play.activeMission != nil || play.activeQuest != nil {
            list.append(.init(topic: .guide, text: ui("What should I look for in my current mission?"), symbol: "play.fill"))
        }
        if play.canRoam { list.append(.init(topic: .plan, text: ui("What can I do in one trip?"), symbol: "map.fill")) }
        if !next.isEmpty { list.append(.init(topic: .next, text: ui("What should I do next?"), symbol: "location.north.fill")) }
        if let last = next.first(where: play.endsChapter) {
            list.append(.init(topic: .leaving(last.id), text: ui("What do I lose when I start “%@”?", last.name), symbol: "nosign"))
        }
        if !play.deadlines.isEmpty { list.append(.init(topic: .missable, text: ui("What can I still miss in this chapter?"), symbol: "clock.badge.exclamationmark.fill")) }
        if !play.openSideQuests.isEmpty { list.append(.init(topic: .sideQuests, text: ui("Which side quests are open?"), symbol: "questionmark")) }
        if !play.openActivities.isEmpty { list.append(.init(topic: .closest, text: ui("Which activity is closest to done?"), symbol: "chart.pie.fill")) }
        if play.earnedTrophies < data.trophies.trophies.count { list.append(.init(topic: .trophies, text: ui("Which trophies are left?"), symbol: "trophy.fill")) }
        return list
    }

    /// Where the player is; goes in front of every question.
    var state: String {
        let chapter = data.chapter(play.chapter)
        var text = ui("Current chapter: %@. Overall progress: %lld%%. ", chapter?.label ?? ui("Chapter %lld", play.chapter), play.percentDone)
            + ui("Story missions done: %lld of %lld. Trophies earned: %lld of %lld.", play.storyDone, data.missions.count, play.earnedTrophies, data.trophies.trophies.count)
        if let end = chapter?.pointOfNoReturn { text += ui(" The point of no return of this chapter is the mission “%@”.", end) }
        // The lists below are cut to fit; the totals are not.
        text += ui(" Things that can still be missed in this chapter: %lld. Other side quests open now: %lld. Activities open now: %lld.", play.deadlines.count, play.openSideQuests.count, play.openActivities.count)
        if let name = play.activeMission?.name ?? play.activeQuest?.title { text += ui(" Active mission: %@.", name) }
        return text
    }

    func facts(topic: AskTopic?, question: String) -> [AskFact] {
        let found: [AskFact]
        switch topic {
        case .guide: found = guideFacts()
        case .plan: found = deadlines(2) + tripFacts()
        case .next: found = guideFacts() + next(3) + deadlines(3)
        case .leaving(let id): found = data.mission(id).map(leaving) ?? []
        case .missable: found = deadlines(8)
        case .sideQuests: found = sideQuests(10)
        case .closest: found = closest(6)
        case .trophies: found = trophies(8)
        case nil: found = answers(to: question)
        }
        var budget = isCompact ? 1_400 : 3_200, seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }.prefix { budget -= $0.line.count + 1; return budget >= 0 }
    }

    static func prompt(state: String, facts: [AskFact], question: String) -> String {
        "FACTS\n" + ([state] + facts.map(\.line)).joined(separator: "\n") + "\n\nQUESTION\n" + question
    }

    // MARK: - Lists

    private func next(_ count: Int) -> [AskFact] { play.nextMissions.prefix(isCompact ? 1 : count).map { fact($0, kind: ui("Next story mission")) } }

    private func deadlines(_ count: Int) -> [AskFact] {
        play.deadlines.prefix(isCompact ? 3 : count).map { deadline in
            switch deadline {
            case .missable(let m): return fact(m)
            case .quest(let q): return fact(q)
            }
        }
    }

    private func leaving(_ mission: Mission) -> [AskFact] {
        let loses = mission.loses ?? [], keeps = mission.keeps ?? []
        var facts: [AskFact] = []
        if !loses.isEmpty { facts.append(AskFact(id: "loses", kind: ui("Gone after"), title: mission.name, detail: ui("You lose: ") + loses.joined(separator: ", ") + ".", route: .mission(mission.id))) }
        if !keeps.isEmpty { facts.append(AskFact(id: "keeps", kind: ui("Kept after"), title: mission.name, detail: ui("You keep: ") + keeps.joined(separator: ", ") + ".", route: .mission(mission.id))) }
        return facts + deadlines(6)
    }

    private func sideQuests(_ count: Int) -> [AskFact] { play.openSideQuests.prefix(isCompact ? 4 : count).map(fact) }

    private func closest(_ count: Int) -> [AskFact] {
        play.openActivities.sorted { play.fraction($0) > play.fraction($1) }.prefix(isCompact ? 3 : count).map(fact)
    }

    private func trophies(_ count: Int) -> [AskFact] {
        let open = data.trophies.trophies.filter { !play.isEarned($0) && !play.state(of: $0).isSpoiler }
        // Those that can be lost come first.
        return (open.filter { $0.missable == true } + open.filter { $0.missable != true }).prefix(isCompact ? 3 : count).map(fact)
    }

    private func guideFacts() -> [AskFact] {
        guard let guide = MissionGuide(play) else { return [] }
        var lines = guide.codes
        for pin in guide.linked {
            let code = pin.layer.key == MapLayerInfo.safes ? pin.point.safeCodeSummary : pin.point.code
            lines.append([pin.point.title ?? pin.layer.name, code, pin.point.desc].compactMap { $0 }.joined(separator: ". "))
        }
        if let mission = play.activeMission { lines += (mission.missables ?? []).map { data.text($0) } }
        if let quest = play.activeQuest { lines += [quest.tip, quest.goal].compactMap { $0 } }
        lines += guide.facts
        return [AskFact(id: "guide", kind: ui("Active mission"), title: guide.name,
                        detail: clip(lines.joined(separator: " "), isCompact ? 480 : 1100), route: .missionGuide)]
    }

    private func tripFacts() -> [AskFact] {
        let plan = ChapterPlan(play: play)
        guard let start = plan.start, !plan.stops.isEmpty else { return [] }
        let names = plan.stops.prefix(isCompact ? 4 : 8).map { $0.title }.joined(separator: ", ")
        return [AskFact(id: "trip", kind: ui("Chapter plan"), title: start.label,
                        detail: ui("Suggested stops within 750 m of here, in order: ") + names, route: .chapterPlan)]
    }

    // MARK: - Free questions

    /// Entries whose name or place appears in the question, best match first.
    private func answers(to question: String) -> [AskFact] {
        let asked = Self.words(question)
        if !asked.isDisjoint(with: ["route", "trip", "plan", "nearby", "nähe", "umgebung", "tour", "kapitelplan"]) { return deadlines(2) + tripFacts() }
        var hits: [(score: Int, fact: AskFact)] = []
        if !asked.isDisjoint(with: ["current", "active", "code", "safe", "loot", "egg", "fact", "aktuell", "aktiven", "aktuelle", "gerade", "tresor", "tresorcode", "safecode", "türcode", "beute", "easteregg", "fundsachen", "fakten"]) {
            hits += guideFacts().map { (100, $0) }
        }

        func look(at title: String, place: String? = nil, needed: Int = 2, _ fact: () -> AskFact) {
            let name = Self.words(title), shared = name.intersection(asked).count
            if shared > 0, shared >= min(needed, name.count) {
                hits.append((shared * 10 - name.count + (shared == name.count ? 5 : 0), fact()))
            } else if let place = place?.split(separator: ",").first {
                let area = Self.words(String(place))
                if !area.isEmpty, area.isSubset(of: asked) { hits.append((4, fact())) }
            }
        }

        for c in data.checklist.categories { look(at: c.name, needed: 1) { fact(c) } }
        for m in data.missions { look(at: m.name, place: play.isDone(m.id) ? nil : m.region) { fact(m, kind: ui("Story mission")) } }
        for m in data.missables { look(at: m.title) { fact(m) } }
        // A hidden trophy only comes up when it is asked for by name, and a decision not before its mission: asking when that starts is no wish to know how it ends.
        for t in data.trophies.trophies where Self.words(t.name).isSubset(of: asked) || !play.state(of: t).isSpoiler { look(at: t.name) { fact(t) } }
        for c in data.checklist.categories {
            for item in data.items(in: c.id) { look(at: item.title, place: play.isDone(item.id) ? nil : item.region) { fact(item) } }
        }
        for d in data.choices.decisions where play.hasReached(d) { look(at: ([d.mission, d.title ?? ""] + d.options.map(\.choice)).joined(separator: " ")) { fact(d) } }

        var found = hits.enumerated().sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }
            .prefix(isCompact ? 3 : 7).map(\.element.fact)
        if !asked.isDisjoint(with: ["ending", "ende"]), !asked.isDisjoint(with: ["best", "good", "beste", "besten", "gute"]) { found.insert(bestEnding, at: 0) }
        if !asked.isDisjoint(with: ["quest", "optional", "nebenmission", "nebenmissionen", "nebenjob"]) { found += sideQuests(6) }
        if !asked.isDisjoint(with: ["trophy", "trophie", "trophäe", "trophäen"]) { found += trophies(5) }
        // Nothing matched: the general state is still worth more than silence.
        return found.isEmpty ? next(1) + deadlines(3) : found
    }

    private static let fillers: Set<String> = ["der", "die", "das", "den", "ich", "ist", "welche", "wie", "was", "und", "für", "kapitel", "the", "and", "for", "are", "how", "what", "where", "when", "which", "who", "why", "can", "get", "find", "found", "still",
                                               "with", "this", "that", "need", "does", "did", "you", "your", "have", "has", "from", "all", "many", "much", "left", "done",
                                               "next", "now", "should", "there", "into", "about", "mission", "start", "complete", "completed", "location", "chapter", "side"]

    /// Lower-case words without plural endings and fillers; numbers stay ("Flamingo 13").
    static func words(_ text: String) -> Set<String> {
        var words = Set<String>()
        for part in text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            var word = String(part)
            if word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") { word.removeLast() }
            if word.count > 2 || Int(word) != nil, !fillers.contains(word) { words.insert(word) }
        }
        return words
    }

    // MARK: - One entry

    private func fact(_ mission: Mission, kind: String) -> AskFact {
        var parts = [play.isDone(mission.id) ? ui("Done.") : play.isReady(mission) ? ui("Can be started now.") : ui("Not open yet."),
                     ui("Mission %lld, played as %@.", mission.number, mission.character), mission.trigger, ui("Place: %@.", mission.location?.label ?? mission.region)]
        if let needs = mission.needs { parts.append(ui("Needs: %@", clip(needs, 140))) }
        if play.endsChapter(mission) { parts.append(ui("Point of no return of its chapter.")) }
        if let text = mission.description {
            parts.append(play.hasReached(mission) ? clip(text, 220) : ui("What happens in it stays hidden until it is open."))
        }
        return AskFact(id: mission.id, kind: kind, title: mission.name, detail: parts.joined(separator: " "), route: .mission(mission.id))
    }

    private func fact(_ missable: Missable) -> AskFact {
        let state = play.isDone(missable) ? ui("Done.") : play.isGone(missable) ? ui("The chance is gone.") : ui("Still open.")
        return AskFact(id: missable.id, kind: ui("Can be missed"), title: missable.title,
                       detail: "\(state) \(missable.deadline). \(clip(missable.trigger ?? "", 160)) \(clip(missable.consequence, 160))", route: .missable(missable.id))
    }

    private func fact(_ item: Item) -> AskFact {
        let category = data.category(ofItem: item.id)
        let isQuest = category?.id == "optional"
        let isLocked = isQuest ? !play.isAvailable(item) : (item.chapter ?? category?.unlockChapter ?? 0) > play.chapter
        var parts = [play.isDone(item.id) ? ui("Done.") : play.isGone(item) ? ui("The chance is gone.") : isLocked ? ui("Not open yet.") : ui("Still open.")]
        if let end = data.mission(item.availableUntil) { parts.append(ui("Gone once “%@” starts.", end.name)) }
        if let place = item.location ?? item.region { parts.append(ui("Place: %@", sentence(clip(place, 120)))) }
        if let text = item.goal ?? item.trigger ?? item.tip { parts.append(clip(text, 180)) }
        return AskFact(id: item.id, kind: isQuest ? ui("Side quest") : category?.name ?? ui("Entry"), title: item.title, detail: parts.joined(separator: " "), route: .item(item.id))
    }

    private func fact(_ category: ChecklistCategory) -> AskFact {
        let value = play.count(category), left = max(0, category.required - value)
        return AskFact(id: category.id, kind: ui("Activity"), title: category.name,
                       detail: ui("%@ of %@ done, %@. Worth %lld%% of the 100%%. ", category.amountText(value), category.amountText(category.required), left == 0 ? ui("complete") : "\(category.amountText(left)) to go", category.weight)
                           + clip(category.summary ?? "", 120) + " " + clip(category.unlockNote, 140), route: .category(category.id))
    }

    private func fact(_ trophy: Trophy) -> AskFact {
        AskFact(id: trophy.id, kind: ui("%@ trophy", ui(trophy.grade)), title: trophy.name,
                detail: ui("%@%@ %@", play.isEarned(trophy) ? ui("Earned.") : ui("Not earned yet."), trophy.missable == true ? ui(" Can be missed.") : "", clip(trophy.howToGet, 200)), route: .trophy(trophy.id))
    }

    private func fact(_ decision: Decision) -> AskFact {
        let options = decision.options.map { ui("“%@”%@: %@ %@", $0.choice, $0.best == true ? ui(" (fits the best ending)") : "", $0.immediate, $0.longTerm) }
        return AskFact(id: decision.id, kind: ui("Decision"), title: decision.title ?? decision.mission, detail: clip(options.joined(separator: " "), 420),
                       route: decision.missionId.map(Route.mission))
    }

    private var bestEnding: AskFact {
        let best = data.choices.bestEnding
        return AskFact(id: "best-ending", kind: ui("Goal"), title: ui("Best ending"),
                       detail: [best.jason, best.lucia, best.relationship, best.mendez, best.bridge, best.deadline].joined(separator: " "), route: nil)
    }

    private func sentence(_ text: String) -> String { text.last.map { ".!?…".contains($0) } == true ? text : text + "." }

    /// Shortened at a word; the whole text is behind the link.
    private func clip(_ text: String, _ limit: Int) -> String {
        guard text.count > limit else { return text }
        let cut = text.prefix(limit)
        return cut[..<(cut.lastIndex(of: " ") ?? cut.endIndex)] + "…"
    }
}

extension Playthrough {
    /// Whole percent, rounded down like everywhere in the app; 100 only when everything is done.
    var percentDone: Int { isFinished ? 100 : min(99, Int(overall * 100 + 1e-9)) }
}
