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
    var tab: AppTab? = nil
    var markerID: String? = nil
    var privateCode = false
    var exactText = false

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
        list.append(.init(topic: .next, text: ui("What should I do next?"), symbol: "location.north.fill"))
        if play.canRoam { list.append(.init(topic: .plan, text: ui("What can I do in one trip?"), symbol: "map.fill")) }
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
        case .plan: found = urgent() + tripFacts() + deadlines(2)
        case .next: found = nextStep()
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
        "FACTS\n" + ([state] + facts.filter { !$0.privateCode }.map(\.line)).joined(separator: "\n") + "\n\nQUESTION\n" + question
    }

    // MARK: - Lists

    private func nextStep() -> [AskFact] {
        switch play.nextStep {
        case .guide: return guideFacts()
        case .trip: return tripFacts()
        case .before(let task, let mission):
            let row: AskFact
            switch task {
            case .missable(let warning): row = fact(warning, includeDeadline: false)
            case .quest(let quest): row = fact(quest, includeDeadline: false)
            }
            return [AskFact(id: row.id, kind: task.priorityLabel, title: row.title,
                            detail: task.timingLabel(before: mission) + " " + row.detail, route: row.route)]
        case .story(let option):
            let mission = option.mission
            let tip = play.lost(byStarting: mission).first { $0.isDuringMission }
            let reason = tip.map { ui("During the mission: %@", $0.title) }
                ?? (play.endsChapter(mission) ? ui("Save in a new slot first.") : option.explanation)
            return [AskFact(id: mission.id, kind: ui("Next story mission"), title: mission.name,
                            detail: reason + " " + mission.trigger, route: .mission(mission.id))]
        case .checklist(let category): return [fact(category)]
        case .trophies:
            return [AskFact(id: "roadmap", kind: ui("Trophies"), title: ui("The way to platinum"),
                            detail: ui("%lld of %lld trophies earned.", play.earnedTrophies, data.trophies.trophies.count), route: .roadmap)]
        case .complete:
            return [AskFact(id: "complete", kind: ui("Progress"), title: "100%", detail: ui("Everything on the list is done."), route: nil)]
        }
    }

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
        let pending = play.lost(byStarting: mission).map { deadline -> AskFact in
            switch deadline {
            case .missable(let warning): return fact(warning)
            case .quest(let item): return fact(item)
            }
        }
        if pending.isEmpty && facts.isEmpty {
            return [AskFact(id: "clear", kind: ui("Before you start"), title: mission.name,
                            detail: ui("No open deadline is linked to this mission."), route: .mission(mission.id))]
        }
        return pending + facts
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
            lines.append([pin.point.displayTitle ?? pin.layer.name, code, pin.point.desc].compactMap { $0 }.joined(separator: ". "))
        }
        if let mission = play.activeMission { lines += (mission.missables ?? []).map { data.text($0) } }
        if let quest = play.activeQuest { lines += [quest.tip, quest.goal].compactMap { $0 } }
        lines += guide.facts
        return [AskFact(id: "guide", kind: ui("Active mission"), title: guide.name,
                        detail: clip(lines.joined(separator: " "), isCompact ? 480 : 1100), route: .missionGuide,
                        exactText: !guide.codes.isEmpty)]
    }

    private func tripFacts() -> [AskFact] {
        guard play.canRoam else { return [] }
        let trip = ChapterTrip(play: play)
        if !trip.remaining.isEmpty {
            let names = trip.remaining.compactMap(data.marker).map { $0.point.displayTitle ?? $0.layer.name }
            return [AskFact(id: "trip", kind: ui("Chapter plan"), title: trip.progressText,
                            detail: names.joined(separator: " → "), route: .chapterPlan)]
        }
        let plan = ChapterPlan(play: play)
        guard let start = plan.start, !plan.stops.isEmpty else { return [] }
        let names = plan.stops.prefix(isCompact ? 4 : 8).map { $0.title }.joined(separator: ", ")
        return [AskFact(id: "trip", kind: ui("Chapter plan"), title: start.label,
                        detail: ui("Suggested stops within 750 m of here, in order: ") + names, route: .chapterPlan)]
    }

    // MARK: - Free questions

    private func urgent() -> [AskFact] {
        let reminders = play.deadlines.compactMap { deadline -> AskFact? in
            guard case .missable(let warning) = deadline, warning.alsoBefore != nil else { return nil }
            return fact(warning)
        }
        return reminders + play.timelyJobs.prefix(2).map(fact)
    }

    /// Codes are exact strings from a pin or an explicitly linked mission, never a guess by distance.
    private func pinFact(_ marker: GameData.PlacedMarker) -> AskFact? {
        let point = marker.point
        guard let id = point.id else { return nil }
        let safe = marker.layer.key == MapLayerInfo.safes
        let mine = play.profile.safeCodes[id]
        let code = safe ? point.safeCodeSummary : point.code
        let bits = [mine.map { ui("My code · %@", $0) }, code, point.desc, data.nearestName(to: point)].compactMap { $0 }
        return AskFact(id: id, kind: play.isFound(point) ? ui("Found") : marker.layer.name,
                       title: point.displayTitle ?? marker.layer.name, detail: bits.joined(separator: " · "),
                       route: nil, markerID: id, privateCode: mine != nil)
    }

    private func codeFacts(_ identifiers: [String]?, _ combinations: [String]?, title: String, route: Route) -> [AskFact] {
        let links = (identifiers ?? []).compactMap(data.marker).filter { $0.point.code != nil || $0.point.hintCodes != nil || $0.layer.key == MapLayerInfo.safes }
        let here = links.compactMap(pinFact)
        let texts = combinations ?? []
        guard !texts.isEmpty else { return here }
        return [AskFact(id: "combination-" + title, kind: ui("Mission codes"), title: title,
                        detail: texts.joined(separator: " · "), route: route, exactText: true)] + here
    }

    /// Codes on devices can belong to a mission without a pin. Match the actual clue or
    /// digits in either language, keeping repeated clues only once, in story order.
    private func devices(_ asked: Set<String>) -> [AskFact] {
        let terms = asked.subtracting(["code", "tresor", "tresorcode", "safe", "safecode", "kombination",
                                       "türcode", "passwort", "password", "door", "tür", "ein", "eine", "mir"])
        guard !terms.isEmpty else { return [] }
        let numbers = terms.filter(Profile.validCode)
        var matches: [(score: Int, fact: AskFact)] = []
        func add(_ combinations: [String]?, _ name: String, _ id: String, _ route: Route) {
            for line in combinations ?? [] {
                let words = Self.words(line + " " + (data.text.alias(line) ?? ""))
                guard numbers.isEmpty || !numbers.isDisjoint(with: words) else { continue }
                let count = terms.intersection(words).count
                guard count > 0 else { continue }
                let fact = AskFact(id: "device-" + line, kind: ui("Mission codes"), title: name,
                                   detail: line, route: route, exactText: true)
                matches.append((count * 2 + (id == play.profile.activeMissionID ? 1 : 0), fact))
            }
        }
        for m in data.missions { add(m.guideCodes, m.name, m.id, .mission(m.id)) }
        for q in data.items(in: "optional") { add(q.guideCodes, q.title, q.id, .item(q.id)) }
        for report in data.codeReports {
            let names = Self.words(report.name + " " + (data.text.alias(report.name) ?? ""))
            let byName = numbers.isEmpty && !names.subtracting(["house", "haus", "vice", "city", "downtown", "ocean", "beach"]).isDisjoint(with: terms)
            guard byName || !numbers.isDisjoint(with: report.codes) else { continue }
            let fact = AskFact(id: report.id, kind: ui("Reported · no exact pin"), title: report.name,
                               detail: report.codes.joined(separator: " / ") + " · " + report.note,
                               route: .codeBook(report.name), exactText: true)
            matches.append((2, fact))
        }
        let best = matches.map(\.score).max()
        return matches.filter { $0.score == best }.map(\.fact)
    }

    private func extras(_ points: [String]?, _ facts: [String]?, title: String, route: Route, eggs: Bool) -> [AskFact] {
        let pins = (points ?? []).compactMap(data.marker).filter { !eggs || $0.layer.group == "easter_eggs" }.compactMap(pinFact)
        guard !eggs, let facts, !facts.isEmpty else { return pins }
        return [AskFact(id: "facts-" + title, kind: ui("Good to know"), title: title,
                        detail: facts.joined(separator: " "), route: route)] + pins
    }

    private func atPins(asked: Set<String>, eggs: Bool) -> [AskFact] {
        let terms = asked.subtracting(["show", "codes", "code", "safe", "tresor", "tresore", "tresorcode", "safecode", "kombination",
                                       "türcode", "tuercode", "door", "zeige", "zeig", "mir", "gibt", "einen", "ein", "eine", "einem", "hier",
                                       "easter", "egg", "easteregg", "password", "passwort", "meine", "mein", "my", "öffnen", "open"])
        let numbers = terms.filter { Profile.validCode($0) }
        var result: [(Int, GameData.PlacedMarker)] = []
        for layer in data.map?.layers ?? [] {
            let isSafe = layer.key == MapLayerInfo.safes
            if eggs && layer.group != "easter_eggs" { continue }
            for p in data.points[layer.key] ?? [] {
                if !eggs && !isSafe && p.code == nil && p.hintCodes == nil { continue }
                guard let id = p.id else { continue }
                let mine = play.profile.safeCodes[id]
                let digits = Self.words([mine, p.code, p.hintCodes?.joined(separator: " ")].compactMap { $0 }.joined(separator: " "))
                if !numbers.isEmpty && digits.isDisjoint(with: numbers) { continue }
                let names = Self.words([p.title, data.text.alias(p.title)].compactMap { $0 }.joined(separator: " "))
                let details = Self.words(p.desc ?? "")
                let matches = names.union(details).union(digits).intersection(terms)
                var score = matches.count * 2 + names.intersection(terms).count * 4
                if score == 0 && !terms.isEmpty {
                    guard let place = data.nearestName(to: p), !Self.words(place).isDisjoint(with: terms) else { continue }
                    score = 1
                }
                if terms.isEmpty && !eggs && p.code == nil && mine == nil { continue }
                if !play.isFound(p) { score += 1 }
                if p.code != nil { score += 1 }
                if mine != nil { score += 2 }
                result.append((score, .init(layer: layer, point: p)))
            }
        }
        return result.sorted { $0.0 > $1.0 }.prefix(isCompact ? 3 : 7).compactMap { pinFact($0.1) }
    }

    /// Exact entry names, their English aliases and the mission number outrank generic keywords.
    private func answers(to question: String) -> [AskFact] {
        let asked = Self.words(question)
        let numbers = asked.filter(Profile.validCode)
        let codes = !numbers.isEmpty || !asked.isDisjoint(with: ["code", "safe", "tresor", "tresore", "tresorcode", "safecode", "passwort", "password", "türcode", "tuercode", "kombination", "laptop", "computer", "garagencode", "pin"])
        let eggs = !asked.isDisjoint(with: ["easter", "easteregg", "egg", "geheimnis", "eastereggs"])
        let details = eggs || !asked.isDisjoint(with: ["beute", "fundsachen", "fakten", "loot", "fact", "funfact", "fun", "tip", "tipp", "hinweise", "find", "trivia", "versteckt", "hidden"])
        let urgent = !asked.isDisjoint(with: ["deadline", "miss", "missable", "lose", "verpasse", "verpassen", "verpassbar", "verpassbare", "frist", "verliere", "vorher", "zuerst", "ablauf"])
        let explicit = question.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        var number: Int?
        for (i, part) in explicit.enumerated() where ["mission", "story", "aufgabe", "nr"].contains(part) && i + 1 < explicit.count {
            if explicit[i + 1].count < 4 { number = Int(explicit[i + 1]) }
        }
        if numbers.isEmpty && (question.contains("#") || explicit.count == 1), let n = explicit.compactMap(Int.init).first, n <= data.missions.count { number = n }

        func identifies(_ name: String) -> Bool {
            [name, data.text.alias(name)].compactMap { $0 }.contains { title in
                let tokens = Self.words(title)
                return !tokens.isEmpty && tokens.isSubset(of: asked) && (tokens.count > 1 || question.localizedStandardContains(title))
            }
        }
        if let number, !data.missions.contains(where: { $0.number == number }) { return [] }
        // Some titles are also districts. A local safe search for Ocean Beach should
        // not be answered with a plot summary for the mission named Ocean Beach.
        let wantsPlace = (codes || eggs) && !explicit.contains("mission") && !explicit.contains("story")
        let mission = data.missions.first { $0.number == number } ?? data.missions
            .filter { m in
                guard identifies(m.name) else { return false }
                return !wantsPlace || !data.mapPlaces.contains { $0.name == m.name }
            }.max { $0.name.count < $1.name.count }
        if let m = mission {
            if urgent { return leaving(m) }
            let links = codes ? codeFacts(m.guidePoints, m.guideCodes, title: m.name, route: .mission(m.id)) : []
            if codes && links.isEmpty { return [noCode(m.name, route: .mission(m.id))] }
            let more = details ? extras(m.guidePoints, m.trivia, title: m.name, route: .mission(m.id), eggs: eggs) : []
            return links + more + [fact(m, kind: ui("Story mission"))]
        }
        if let job = data.items(in: "optional").filter({ identifies($0.title) }).max(by: { $0.title.count < $1.title.count }) {
            let links = codes ? codeFacts(job.guidePoints, job.guideCodes, title: job.title, route: .item(job.id)) : []
            if codes && links.isEmpty { return [noCode(job.title, route: .item(job.id))] }
            let more = details ? extras(job.guidePoints, job.trivia, title: job.title, route: .item(job.id), eggs: eggs) : []
            return links + more + [fact(job)]
        }

        let wantsOwn = explicit.contains { ["my", "meine", "meinen", "eigene", "eigenen", "gespeicherte", "saved"].contains($0) }
        if codes, wantsOwn, numbers.isEmpty, !explicit.contains("mission"),
           !asked.isDisjoint(with: ["safe", "tresor", "tresore", "safecode", "tresorcode", "code"]) {
            return play.personalPlaces.filter { pin in
                pin.point.id.flatMap { play.profile.safeCodes[$0] } != nil
            }.compactMap(pinFact)
        }
        if !asked.isDisjoint(with: ["route", "trip", "plan", "nearby", "nähe", "umgebung", "tour", "kapitelplan"]) {
            if eggs { return ChapterPlan(play: play, focus: .secrets).stops.prefix(6).compactMap { pinFact($0.marker) } }
            if codes { return ChapterPlan(play: play, focus: .codes).stops.prefix(6).compactMap { pinFact($0.marker) } }
            return self.urgent() + tripFacts() + deadlines(2)
        }
        let current = !asked.isDisjoint(with: ["current", "active", "aktuell", "aktiven", "aktuelle", "aktuellen", "aktueller", "aktiver", "gerade", "dieser", "laufenden", "momentan", "jetzt"])
        if urgent {
            if current, let mission = play.activeMission { return leaving(mission) }
            return self.urgent() + deadlines(8)
        }
        if !codes && !details {
            let trophiesRequested = !asked.isDisjoint(with: ["trophy", "trophie", "trophäe", "trophäen", "trophae", "trophaen", "achievement", "erfolge"])
            if trophiesRequested, !data.trophies.trophies.contains(where: { identifies($0.name) }) {
                let open = trophies(8)
                if !open.isEmpty { return open }
                return [AskFact(id: "roadmap", kind: ui("Trophies"), title: ui("The way to platinum"),
                                detail: ui("%lld of %lld trophies earned.", play.earnedTrophies, data.trophies.trophies.count), route: .roadmap)]
            }
            if !asked.isDisjoint(with: ["fortschritt", "progress", "prozent", "fehlt", "percent"]) || question.contains("100%") || question.contains("100 %") {
                let overall = AskFact(id: "overall", kind: ui("Progress"), title: ui("%lld%% complete", play.percentDone),
                                      detail: state, route: nil, tab: .progress)
                return [overall] + closest(4)
            }
            if !asked.isDisjoint(with: ["quest", "optional", "nebenmission", "nebenmissionen", "nebenjob", "nebenaufgaben"]) && current {
                return sideQuests(6)
            }
            if !trophiesRequested && (!asked.isDisjoint(with: ["nächste", "nächstes", "nächsten", "weiter", "jetzt", "zunächst"])
                || explicit.contains("next") || (explicit.contains("now") && (asked.isEmpty || explicit.contains("do")))) {
                return nextStep()
            }
        }
        if let guide = MissionGuide(play), !asked.isEmpty && numbers.isEmpty && (current || asked.isSubset(of: ["code", "safe", "tresor", "tresore", "tresorcode", "safecode", "türcode", "tuercode", "beute", "easteregg", "egg", "easter", "fundsachen", "fakten", "loot", "fact", "funfact", "fun", "tip", "tipp"])) {
            if codes {
                let links = codeFacts(guide.linked.compactMap(\.point.id), guide.codes, title: guide.name, route: .missionGuide)
                return links.isEmpty ? [noCode(guide.name, route: .missionGuide)] : links
            }
            if eggs {
                let linked = guide.linked.filter { $0.layer.group == "easter_eggs" }.compactMap(pinFact)
                let nearby = guide.nearby.flatMap(\.markers).filter { $0.layer.group == "easter_eggs" }.compactMap(pinFact)
                if !linked.isEmpty || !nearby.isEmpty { return linked + nearby }
            }
            return guideFacts()
        }
        if codes || eggs {
            let pins = atPins(asked: asked, eggs: eggs)
            let clues = codes ? devices(asked) : []
            // The same bank can occur at several locations and in a mission. A specific
            // named branch is more useful than examples in a general bank briefing.
            let namedPin = pins.first.map { pin in
                let specific = asked.subtracting(["tresor", "tresore", "code", "safe", "türcode", "safecode"])
                return Self.words(pin.title).intersection(specific).count >= 2
            } ?? false
            return namedPin || pins.first?.privateCode == true ? pins + clues : clues + pins
        }
        if !asked.isDisjoint(with: ["ending", "ende"]), !asked.isDisjoint(with: ["best", "good", "beste", "besten", "gute"]) { return [bestEnding] }
        var hits: [(score: Int, fact: AskFact)] = []
        func look(at title: String, place: String? = nil, needed: Int = 2, _ fact: () -> AskFact) {
            let name = Self.words(title), shared = name.intersection(asked).count
            if identifies(title) { hits.append((30 + name.count, fact())) }
            else if shared > 0, shared >= min(needed, name.count) {
                hits.append((shared * 10 - name.count, fact()))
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
        if !asked.isDisjoint(with: ["quest", "optional", "nebenmission", "nebenmissionen", "nebenjob"]) { found += sideQuests(6) }
        if !asked.isDisjoint(with: ["trophy", "trophie", "trophäe", "trophäen"]) { found += trophies(5) }
        return found
    }

    private func noCode(_ name: String, route: Route) -> AskFact {
        AskFact(id: "no-combination", kind: ui("Code unknown"), title: name,
                detail: ui("There is no verified code for this mission. Nearby safes may be unrelated."), route: route)
    }

    private static let fillers: Set<String> = ["der", "die", "das", "den", "ich", "ist", "welche", "welcher", "welchen", "welches", "wie", "was", "und", "für", "kapitel", "wo", "lautet", "finde", "bekomme", "kann", "noch", "habe", "dem", "zum", "zur", "gibt", "man", "beim", "bei", "bitte", "aus", "vom", "brauche", "mein", "meine", "meiner", "meinen", "sind", "the", "and", "for", "are", "how", "what", "where", "when", "which", "who", "why", "can", "get", "find", "found", "still",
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
        let status: String
        if play.isDone(mission.id) { status = ui("Done.") }
        else if mission.chapter < play.chapter { status = ui("Earlier chapter") + "." }
        else if play.activeMission?.id == mission.id { status = ui("Guide active") + "." }
        else { status = play.isReady(mission) ? ui("Can be started now.") : ui("Not open yet.") }
        var parts = [status,
                     ui("Mission %lld, played as %@.", mission.number, mission.character), mission.trigger, ui("Place: %@.", mission.location?.label ?? mission.region)]
        if let needs = mission.needs { parts.append(ui("Needs: %@", clip(needs, 140))) }
        if play.endsChapter(mission) { parts.append(ui("Point of no return of its chapter.")) }
        if let text = mission.description {
            parts.append(play.hasReached(mission) ? clip(text, 220) : ui("What happens in it stays hidden until it is open."))
        }
        return AskFact(id: mission.id, kind: kind, title: mission.name, detail: parts.joined(separator: " "), route: .mission(mission.id))
    }

    private func fact(_ missable: Missable, includeDeadline: Bool = true) -> AskFact {
        let state = play.isDone(missable) ? ui("Done.") : play.isGone(missable) ? ui("The chance is gone.") : ui("Still open.")
        let deadline = Playthrough.Deadline.missable(missable)
        let info = [state, includeDeadline ? deadline.sourceNote : nil, includeDeadline ? sentence(missable.deadline) : nil,
                    missable.trigger.map { clip($0, 160) }, clip(missable.consequence, 160)]
        return AskFact(id: missable.id, kind: ui("Can be missed"), title: missable.title,
                       detail: info.compactMap { $0 }.joined(separator: " "), route: .missable(missable.id))
    }

    private func fact(_ item: Item) -> AskFact { fact(item, includeDeadline: true) }

    private func fact(_ item: Item, includeDeadline: Bool) -> AskFact {
        let category = data.category(ofItem: item.id)
        let isQuest = category?.id == "optional"
        let isLocked = isQuest ? !play.isAvailable(item) : (item.chapter ?? category?.unlockChapter ?? 0) > play.chapter
        var parts = [play.isDone(item.id) ? ui("Done.") : play.isGone(item) ? ui("The chance is gone.") : isLocked ? ui("Not open yet.") : ui("Still open.")]
        if let timing = item.timing { parts.append(timing) }
        if includeDeadline {
            let deadline = Playthrough.Deadline.quest(item)
            if let end = data.mission(item.availableUntil) {
                parts.append(deadline.priority == 0 ? ui("Gone once “%@” starts.", end.name) : deadline.timingLabel(before: end))
            } else if isQuest, let note = deadline.sourceNote {
                parts.insert(note, at: 1)
            }
        }
        if let place = item.location ?? item.region { parts.append(ui("Place: %@", sentence(clip(place, 120)))) }
        if let text = item.goal ?? item.trigger ?? item.tip { parts.append(clip(text, 180)) }
        if let tip = item.tip, tip != parts.last, item.goal != nil { parts.append(clip(tip, 160)) }
        return AskFact(id: item.id, kind: isQuest ? ui("Side quest") : category?.name ?? ui("Entry"), title: item.title, detail: parts.joined(separator: " "), route: .item(item.id))
    }

    private func fact(_ category: ChecklistCategory) -> AskFact {
        let value = play.count(category), left = play.isComplete(category) ? 0 : max(0, category.required - value)
        return AskFact(id: category.id, kind: ui("Activity"), title: category.name,
                       detail: ui("%@ of %@ done, %@. Worth %lld%% of the 100%%. ", category.amountText(value), category.amountText(category.required), left == 0 ? ui("complete") : ui("%@ to go", category.amountText(left)), category.weight)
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
