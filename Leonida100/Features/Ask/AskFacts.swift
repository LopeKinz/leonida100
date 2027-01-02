import Foundation

/// A question the app can prepare the right facts for.
enum AskTopic: Hashable {
    case guide, nearby, plan, glitches
    case next, compareMissions, waiting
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
    var guided = false
    var privateCode = false
    var exactText = false

    var mapFocus: MapFocus? {
        guard let id = markerID else { return nil }
        return guided ? .guide([id], selected: id) : .stops([id], selected: id)
    }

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
            if play.canRoam, play.activeStage?.usesMissionStart != false, play.activeMission?.location != nil || play.activeQuest?.points?.isEmpty == false {
                list.append(.init(topic: .nearby, text: ui("What is still open near my mission start?"), symbol: "mappin.and.ellipse"))
            }
        }
        list.append(.init(topic: .next, text: ui("What should I do next?"), symbol: "location.north.fill"))
        if !play.waitingMissions.isEmpty {
            list.append(.init(topic: .waiting, text: ui("Which missions are waiting?"), symbol: "pause.circle"))
        }
        if next.count > 1, play.activeMission == nil, play.activeQuest == nil {
            list.append(.init(topic: .compareMissions, text: ui("Which story mission should I do first?"), symbol: "arrow.triangle.branch"))
        }
        if play.canRoam { list.append(.init(topic: .plan, text: ui("What can I do in one trip?"), symbol: "map.fill")) }
        if let last = next.first(where: play.endsChapter) {
            list.append(.init(topic: .leaving(last.id), text: ui("What do I lose when I start “%@”?", last.name), symbol: "nosign"))
        }
        if !play.deadlines.isEmpty { list.append(.init(topic: .missable, text: ui("What can I still miss in this chapter?"), symbol: "clock.badge.exclamationmark.fill")) }
        if !data.glitches.isEmpty {
            list.append(.init(topic: .glitches, text: ui("Which glitches should I know about?"), symbol: "ladybug"))
        }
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
        if let stage = play.activeStage, stage.hasParts { text += " " + stage.status + "." }
        return text
    }

    func facts(topic: AskTopic?, question: String) -> [AskFact] {
        let found: [AskFact]
        switch topic {
        case .guide: found = guideFacts()
        case .nearby: found = nearby(eggs: false, codes: false, loot: false)
        case .plan: found = urgent() + tripFacts() + deadlines(2)
        case .glitches: found = glitchFacts([], target: nil)
        case .next: found = nextStep()
        case .waiting: found = waitingFacts()
        case .compareMissions: found = compareMissions()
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
        case .waiting(let stage): return [stageFact(stage)]
        case .trip: return tripFacts()
        case .activity(let target):
            return [AskFact(id: target.id, kind: target.category.name, title: target.title,
                            detail: target.reason, route: target.route)]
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
            if let stage = play.stage(for: mission.id), stage.hasParts { return [stageFact(stage)] }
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

    /// Keep the same order as the story list. The most unlocks can cost an open deadline.
    private func compareMissions() -> [AskFact] {
        let options = play.missionOptions
        let most = options.map(\.opens).max() ?? 0
        let differs = options.contains { $0.opens < most }
        return options.map { option in
            var detail = [ui("Closes %lld · Opens %lld", option.lost, option.opens)]
            if differs, option.opens == most { detail.append(ui("Most unlocks")) }
            if option.lost > 0, let task = play.lost(byStarting: option.mission).first(where: { !$0.isDuringMission }) {
                detail.append(ui("Before you start") + " · " + task.title)
            }
            if !option.examples.isEmpty {
                detail.append(ui("Opens up") + " · " + option.examples.prefix(isCompact ? 1 : 2).joined(separator: ", "))
            }
            return AskFact(id: option.id, kind: ui("Story mission"), title: option.mission.name,
                           detail: detail.joined(separator: "\n"), route: .mission(option.id))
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
        let stage = play.activeStage
        var lines = guide.pickup.map { [ui("During the mission: %@", $0.title)] } ?? []
        let warning = (play.activeMission?.id ?? play.activeQuest?.id).flatMap(play.firstGlitchWarning(for:))
        if let warning { lines.insert([warning.status.title, warning.title, warning.summary].joined(separator: " · "), at: 0) }
        if let stage, stage.hasParts { lines.insert(stage.summary, at: 0) }
        let pins = [guide.focus].compactMap { $0 } + guide.openLinked.filter { $0.point.id != guide.focus?.point.id }
        let places = pins.compactMap(guidePinFact)
        for place in places {
            lines.append([place.title, place.detail].filter { !$0.isEmpty }.joined(separator: " · "))
        }
        lines += guide.codes + guide.openHints
        // A whole-mission synopsis can give away what the player will do in a later part.
        if let quest = play.activeQuest, stage == nil { lines += [quest.tip, quest.goal].compactMap { $0 } }
        let moreParts = stage.map { $0.number < ($0.total ?? 0) } ?? false
        if !moreParts || stage?.part?.trivia != nil { lines += guide.facts }
        if lines.isEmpty { lines.append(ui("Continue guide")) }
        return [AskFact(id: "guide", kind: ui("Active mission"), title: guide.name,
                        detail: clip(lines.joined(separator: " "), isCompact ? 480 : 1100), route: .missionGuide,
                        privateCode: places.contains(where: \.privateCode), exactText: stage?.hasParts == true || warning != nil || !guide.codes.isEmpty || !places.isEmpty)]
    }

    /// Only the guide's unvisited places, never an inferred player position or a mission requirement.
    private func nearby(eggs: Bool, codes: Bool, loot: Bool) -> [AskFact] {
        guard let guide = MissionGuide(play) else { return [] }
        guard play.canRoam, let start = guide.start else {
            return [AskFact(id: "nearby", kind: ui("Around the start"), title: guide.name,
                            detail: play.canRoam ? ui("No places are known for this yet.") : ui("Finish this story sequence to get back to free roam."),
                            route: .missionGuide)]
        }
        let group = eggs ? "Easter eggs" : codes ? "Safes & doors" : loot ? "Loot & finds" : nil
        let pins = guide.nearby.filter { group == nil || $0.id == group }.flatMap(\.markers).sorted {
            StoryRoute.distance(start.point, $0.position) < StoryRoute.distance(start.point, $1.position)
        }
        let message = pins.isEmpty ? ui("No matching open places within 300 m of %@.", start.label)
            : ui("Unfound places within 300 m of %@. These are optional and may only be accessible in free roam.", start.label)
        let context = AskFact(id: "nearby", kind: ui("Around the start"), title: guide.name, detail: message, route: .missionGuide)
        return [context] + pins.prefix(isCompact ? 3 : 6).compactMap { pinFact($0, from: start) }
    }

    private func tripFacts() -> [AskFact] {
        guard play.canRoam else { return [] }
        let trip = ChapterTrip(play: play)
        if !trip.remaining.isEmpty {
            var names = trip.remaining.compactMap { id -> String? in
                if let goal = trip.goals[id].flatMap(data.item) { return goal.title }
                guard let marker = data.marker(id) else { return nil }
                return data.item(of: marker.point)?.title ?? marker.point.displayTitle ?? marker.layer.name
            }
            if let destination = trip.destination { names.append(ui("Mission %lld, %@", destination.number, destination.name)) }
            return [AskFact(id: "trip", kind: ui("Chapter plan"), title: trip.progressText,
                            detail: names.joined(separator: " → "), route: .chapterPlan)]
        }
        if let destination = trip.destination {
            return [fact(destination, kind: ui("Next story mission"))] + leaving(destination)
        }
        let plan = ChapterPlan(play: play, limit: 6)
        guard let start = plan.start, !plan.stops.isEmpty else { return [] }
        let names = plan.stops.prefix(isCompact ? 4 : 6).map { $0.title }.joined(separator: ", ")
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
        pinFact(marker, from: nil)
    }

    /// An explicit guide link can be a location only, even when a separate task uses the same pin.
    private func guidePinFact(_ marker: GameData.PlacedMarker) -> AskFact? {
        pinFact(marker, from: nil, guided: true)
    }

    private func pinFact(_ marker: GameData.PlacedMarker, from start: MapSpot?, guided: Bool = false) -> AskFact? {
        let point = marker.point
        guard let id = point.id else { return nil }
        let safe = marker.layer.key == MapLayerInfo.safes
        let mine = play.profile.safeCodes[id]
        let code = safe ? point.safeCodeSummary : point.code
        let distance = start.map { MapDistance.text(from: $0.point, to: marker.position) }
        let bits = [distance, mine.map { ui("My code · %@", $0) }, code, point.desc, data.nearestName(to: point)].compactMap { $0 }
        let found = (!guided || play.canCheckGuidePin(marker)) && play.isFound(point)
        return AskFact(id: id, kind: found ? ui("Found") : marker.layer.name,
                       title: point.displayTitle ?? marker.layer.name, detail: bits.joined(separator: " · "),
                       route: nil, markerID: id, guided: guided, privateCode: mine != nil)
    }

    private func codeFacts(_ identifiers: [String]?, _ combinations: [String]?, title: String, route: Route) -> [AskFact] {
        let links = (identifiers ?? []).compactMap(data.marker).filter { $0.point.code != nil || $0.point.hintCodes != nil || $0.layer.key == MapLayerInfo.safes }
        let here = links.compactMap(guidePinFact)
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
        let numbers = terms.filter(CodeBook.isClueNumber)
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
        let pins = (points ?? []).compactMap(data.marker).filter { !eggs || $0.layer.group == "easter_eggs" }.compactMap(guidePinFact)
        guard !eggs, let facts, !facts.isEmpty else { return pins }
        return [AskFact(id: "facts-" + title, kind: ui("Good to know"), title: title,
                        detail: facts.joined(separator: " "), route: route)] + pins
    }

    private func atPins(asked: Set<String>, eggs: Bool) -> [AskFact] {
        let terms = asked.subtracting(["show", "codes", "code", "safe", "tresor", "tresore", "tresorcode", "safecode", "kombination",
                                       "türcode", "tuercode", "door", "zeige", "zeig", "mir", "gibt", "einen", "ein", "eine", "einem", "hier",
                                       "easter", "egg", "easteregg", "password", "passwort", "meine", "mein", "my", "öffnen", "open"])
        let numbers = terms.filter(CodeBook.isClueNumber)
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

    private static let glitchTerms: Set<String> = [
        "glitch", "glitches", "exploit", "exploits", "bug", "bugs", "fehler", "trick", "tricks",
        "patch", "patches", "gepatcht", "behoben", "patched", "fixed", "fixes", "unpatched", "ungepatcht"
    ]
    private static let recentTerms: Set<String> = [
        "aktuell", "aktuelle", "aktuelles", "aktueller", "aktuellen", "heute", "jetzt", "derzeit", "momentan",
        "neu", "neue", "neuen", "neuste", "neusten", "neueste", "neuesten", "neuester", "neuster",
        "new", "newest", "latest", "recent", "current", "currently", "today", "now"
    ]
    private static let helpfulTerms: Set<String> = [
        "hilfreich", "hilfreiche", "hilfreichen", "hilfreicher", "nützlich", "nützliche", "nützlichen",
        "nuetzlich", "nuetzliche", "nuetzlichen", "nutzlich", "nutzliche", "nutzlichen", "lohnende",
        "gute", "guten", "beste", "besten", "empfohlen", "empfehlenswert", "praktische", "sinnvolle",
        "funktioniert", "funktionieren", "funktionierende", "funktionierenden", "klappt", "klappen", "gehen",
        "helpful", "useful", "good", "best", "working", "work", "works", "recommended", "worth", "trying"
    ]
    private static let lootTerms: Set<String> = ["geld", "money", "cash", "loot", "beute", "kohle"]
    private static let vehicleTerms: Set<String> = [
        "auto", "autos", "wagen", "fahrzeug", "fahrzeuge", "fahrzeugen", "car", "cars", "vehicle", "vehicles"
    ]
    private static let equipmentTerms: Set<String> = [
        "waffe", "waffen", "ausrüstung", "ausruestung", "gun", "guns", "weapon", "weapons", "equipment"
    ]

    private static let compoundSubjects = lootTerms.union(vehicleTerms).union(equipmentTerms)
        .union(["wetter", "hotdog", "leiter"])

    /// Use the same one-letter correction as search, restricted to the glitch noun.
    /// A typo in a normal mission name must not change its lookup.
    private static func glitchTokens(_ tokens: [String]) -> [String] {
        var result: [String] = []
        for token in tokens {
            let prefix = compoundSubjects.filter { token.hasPrefix($0) && token.count >= $0.count + 3 }
                .max { $0.count < $1.count }
            let suffix = String(token.dropFirst(prefix?.count ?? 0))
            if ["bug", "bugs", "trick", "tricks"].contains(suffix) {
                if let prefix { result.append(prefix) }
                result.append(suffix)
            } else if suffix.hasPrefix("g") && (SearchIndex.isTypo(suffix, of: "glitch")
                        || SearchIndex.isTypo(suffix, of: "glitches") || ["glitchs", "glitsches", "glichts"].contains(suffix)) {
                if let prefix { result.append(prefix) }
                result.append("glitch")
            } else {
                result.append(token)
            }
        }
        return result
    }

    /// Keep a mission question tied to its own entries and guide pins, even if none are known.
    private func glitchFacts(_ tokens: [String], target: String?) -> [AskFact] {
        let query = Set(tokens)
        let current = !query.isDisjoint(with: ["current", "active", "this", "my", "dieser", "diese", "aktuell",
                                              "aktuelle", "aktuellen", "aktive", "aktiven", "meine", "meiner", "laufenden"])
            && !query.isDisjoint(with: ["mission", "quest", "nebenmission", "aufgabe", "guide"])
        let id = target ?? (current ? (play.activeMission?.id ?? play.activeQuest?.id) : nil)
        let kind = ui("Glitches & fixes")
        if current && id == nil {
            return [AskFact(id: "glitches-inactive", kind: kind, title: ui("No active mission"),
                            detail: ui("Open Story and start a guide to check this mission."), route: nil, tab: .story, exactText: true)]
        }
        let pins = Set(data.mission(id)?.guidePoints ?? id.flatMap(data.item)?.guidePoints ?? [])
        let chapter = tokens.indices.dropLast().first { ["chapter", "kapitel"].contains(tokens[$0]) }
            .flatMap { Int(tokens[$0 + 1]) }
        let patchQuery = !query.isDisjoint(with: ["patch", "patches", "gepatcht", "behoben", "patched", "fixed", "fixes"])
        let unpatched = !query.isDisjoint(with: ["unpatched", "ungepatcht"]) || (patchQuery && !query.isDisjoint(with: ["not", "nicht"]))
        let bugs = !query.isDisjoint(with: ["bug", "bugs", "fehler"])
        let tricks = !query.isDisjoint(with: ["trick", "tricks", "exploit", "exploits"])
        let marked = !query.isDisjoint(with: ["gespeichert", "gemerkt", "gemerkte", "gemerkten", "markiert", "markierte", "saved", "bookmarked", "marked"])
        let failure = !query.isDisjoint(with: ["failed", "fehlgeschlagen", "fehlgeschlagene", "fehlgeschlagenen"])
        let personalResult = failure || (!query.isDisjoint(with: ["funktioniert", "geklappt", "worked", "work"])
            && !query.isDisjoint(with: ["mir", "me"]))
        let failed = failure || !query.isDisjoint(with: ["nicht", "not", "didn"])
        let latest = !query.isDisjoint(with: Self.recentTerms) && (!current ||
            !query.isDisjoint(with: ["latest", "newest", "recent", "neueste", "neuesten", "neuste", "neusten"]))
        let helpful = !query.isDisjoint(with: Self.helpfulTerms)
        let recommend = (latest || helpful || unpatched) && !(patchQuery && !unpatched) && !personalResult
        let money = !query.isDisjoint(with: Self.lootTerms)
        let byCategory = !bugs && !patchQuery
        let vehicles = byCategory && !query.isDisjoint(with: Self.vehicleTerms)
        let equipment = byCategory && !query.isDisjoint(with: Self.equipmentTerms)
        let ignored: Set<String> = ["wurde", "wurden", "schon", "bereits", "gibt", "zeige", "zeig", "mir", "alle", "bekannte",
                                    "nicht", "not", "yet", "mich", "mit", "known", "any", "show", "list", "tell", "some",
                                    "know", "verdienen", "make", "earn", "auch", "denn", "aus", "derzeit", "gerade", "ein",
                                    "eine", "nach", "seit", "after", "right", "please", "bitte", "really", "wirklich",
                                    "noch", "still", "gta", "fürs", "fur", "fuer", "immer", "denen", "most", "aktiven", "der", "sich"]
        var subjects = query.subtracting(Self.glitchTerms).subtracting(Self.recentTerms)
            .subtracting(Self.helpfulTerms).subtracting(Self.lootTerms).subtracting(ignored)
        if vehicles { subjects.subtract(Self.vehicleTerms) }
        if equipment { subjects.subtract(Self.equipmentTerms) }
        if query.contains("gta") { subjects.remove("6") }
        var terms = Self.words(subjects.joined(separator: " "))
        if marked || personalResult { terms = [] }
        if let chapter { terms.remove(String(chapter)) }
        // A named status check needs the actual report even when no fix has been published.
        let statusCheck = !terms.isEmpty && patchQuery && !unpatched && !bugs
        let patched = patchQuery && !unpatched && !statusCheck
        var matches = play.glitchSuggestions.filter { row in
            let note = row.note
            let mark = play.profile.glitchMarks[note.id]
            if marked && mark == nil { return false }
            if personalResult && mark != (failed ? GlitchMark.failed : .worked) { return false }
            if let chapter, note.chapter != chapter { return false }
            if patched && note.status != .patched { return false }
            if bugs && !tricks && note.kind != .bug && note.status != .patched { return false }
            if tricks && !bugs && note.kind != .trick { return false }
            if money {
                if byCategory && (terms.isEmpty || recommend) {
                    guard note.isLootTrick else { return false }
                } else {
                    let loot = note.targets.contains { $0.hasPrefix("bankjobs") || $0.hasPrefix("vaults") || $0.hasPrefix("fence-") }
                    guard loot || !Self.words(note.searchText).isDisjoint(with: ["money", "cash", "geld", "buckme"]) else { return false }
                    if byCategory && note.kind != .trick { return false }
                }
            }
            if vehicles && !note.isVehicleTrick { return false }
            if equipment && !note.isEquipmentTrick { return false }
            let direct = id.map { note.targets.contains($0) || !pins.isDisjoint(with: note.pins) } ?? false
            if let id, !direct && note.afterMission != id { return false }
            if recommend {
                if latest && id == nil && terms.isEmpty && note.reportedOn == nil { return false }
                guard mark != .failed, note.status != .patched, note.status != .disputed else { return false }
                // A mission-specific workaround is useful even if the underlying issue is a bug.
                if (direct || bugs) && !tricks && note.kind != .trick {
                    return note.steps != nil || note.remedy != nil
                }
                return note.isActionableTrick
            }
            if id == nil, !marked && !personalResult && terms.isEmpty && !patched {
                if note.isDisputedTrick || (note.kind == .trick && mark == .failed) { return false }
            }
            return true
        }
        if id == nil, !terms.isEmpty {
            let scores = matches.map { terms.intersection(Self.words($0.note.keywords(in: data) + " " + $0.note.searchText)).count }
            let best = max(1, scores.max() ?? 0)
            matches = zip(matches, scores).compactMap { $1 == best ? $0 : nil }
        }
        if latest { matches = GlitchScope.latest.ordered(matches) }
        let visible = matches.filter { !$0.covered }
        if visible.isEmpty {
            if let first = matches.first {
                return [AskFact(id: "glitches-covered", kind: kind, title: ui("Spoiler hidden"),
                                detail: ui("This report is ahead of your save. Open it to choose whether to see the details."),
                                route: .glitch(first.id), exactText: true)]
            }
            return [AskFact(id: "glitches-none", kind: kind, title: ui("No matching report"),
                            detail: ui("Open Glitches & fixes to browse all reports."), route: .glitches, exactText: true)]
        }
        return visible.prefix(isCompact ? 3 : 6).map { row in
            let note = row.note
            let label = note.datedLabel + (note.isWarning ? " · " + note.risk.title : "")
            let showSteps = visible.count == 1 && note.status != .patched && !note.isDisputedTrick && !statusCheck
            let lines = [label, note.summary, showSteps ? note.steps : nil, note.remedy]
            return AskFact(id: note.id, kind: kind, title: note.title, detail: lines.compactMap { $0 }.joined(separator: "\n"),
                           route: .glitch(note.id), exactText: true)
        }
    }

    // MARK: - Mission progress

    private func waitingFacts() -> [AskFact] {
        let paused = play.waitingMissions
        if paused.isEmpty {
            return [AskFact(id: "no-pauses", kind: ui("Story"), title: ui("No missions are paused."),
                            detail: ui("Choose a mission"), route: nil, tab: .story, exactText: true)]
        }
        return paused.map { stageFact($0) }
    }

    /// Only describe the current part. A paused guide must explain what unlocks it
    /// without revealing the objective behind that gate.
    private func stageFact(_ stage: MissionStage, requested: Int? = nil, timing: Bool = false) -> AskFact {
        let active = play.activeStage?.id == stage.id
        var lines: [String] = []
        if let requested, requested != stage.number {
            let label = ui("Part %lld", requested)
            if requested < 1 || requested > (stage.total ?? stage.number) {
                lines.append(ui("No instructions are recorded for that part."))
            } else {
                lines.append(label + " · " + (requested < stage.number ? ui("Done.") : ui("Not open yet.")))
            }
        }
        if stage.isWaiting {
            lines.append(stage.status)
            if let condition = stage.condition { lines.append(condition) }
        } else {
            if timing && !active, let condition = stage.condition { lines.append(condition) }
            lines.append(stage.summary)
        }
        if let item = data.item(stage.id), let end = data.mission(item.availableUntil) {
            lines.append(Playthrough.Deadline.quest(item).timingLabel(before: end))
        }
        let kind = active ? ui("Active mission") : stage.isOptional ? ui("Side quest") : ui("Story mission")
        return AskFact(id: stage.id, kind: kind, title: stage.name, detail: lines.joined(separator: "\n"),
                       route: active ? .missionGuide : stage.route, exactText: true)
    }

    private static let partWords: Set<String> = ["part", "parts", "teil", "teile", "abschnitt", "abschnitte", "stage", "phase"]
    private static let pauseWords: Set<String> = [
        "wait", "waiting", "paused", "pause", "pending", "resume", "pausiert", "pausierte", "pausierten",
        "warte", "warten", "wartet", "wartende", "wartenden", "wartezeit", "unterbrochen", "fortsetzen", "fortsetzung"
    ]

    /// "Part 2 of #37" and "Mission #37, part 2" have the same two independent numbers.
    private static func labels(in question: String) -> (mission: Int?, part: Int?) {
        let words = question.lowercased().replacingOccurrences(of: "#", with: " # ")
            .split { !$0.isLetter && !$0.isNumber && $0 != "#" }.map(String.init)
        var mission: Int?, part: Int?
        for (i, word) in words.enumerated() {
            guard word.count < 4, let n = Int(word) else { continue }
            let previous = i > 0 ? words[i - 1] : ""
            let numbered = ["#", "nr", "number", "no"].contains(previous)
            let label = numbered && i > 1 ? words[i - 2] : previous
            if partWords.contains(label) {
                part = n
            } else if numbered || words.count == 1 || ["mission", "story", "aufgabe", "hauptmission"].contains(label) {
                mission = n
            } else if i + 1 < words.count && partWords.contains(words[i + 1]) {
                part = n
            }
        }
        return (mission, part)
    }

    private func partFacts(id: String, requested: Int?) -> [AskFact] {
        if let mission = data.mission(id) {
            if play.isDone(id), let next = mission.continuation, data.item(next) != nil,
               requested.map({ $0 > (mission.parts?.count ?? 0) }) ?? true {
                return partFacts(id: next, requested: requested)
            }
            if !play.hasReached(mission), !play.canStartPart(mission),
               !play.waitingMissions.contains(where: { $0.id == id }) {
                return unlock(mission)
            }
        } else if let item = data.item(id), let parent = data.mission(item.unlockedBy),
                  parent.continuation == id && !play.hasPassed(parent) {
            return partFacts(id: parent.id, requested: requested)
        }
        guard let stage = play.stage(for: id) else { return [] }
        if play.isDone(id) || data.item(id).map({ !play.isUnlocked($0) }) == true {
            let gone = data.item(id).map(play.isGone) == true
            let status = play.isDone(id) ? ui("Done.") : gone ? ui("The chance is gone.") : ui("Not open yet.")
            return [AskFact(id: id, kind: ui("Story"), title: stage.name, detail: status, route: stage.route, exactText: true)]
        }
        return [stageFact(stage, requested: requested, timing: true)]
    }

    /// The story list calls this job “Statue Appraisal” even though it belongs to
    /// “Dubious Provenance”. The saved choice decides who needs to call whom.
    private func halifaxFacts(_ terms: Set<String>, mission: Mission?, job: Item?, requested: Int?, details: Bool) -> [AskFact]? {
        guard let first = data.mission("m37-dubious-provenance"), let next = first.continuation,
              mission == nil || mission?.id == first.id, job == nil || job?.id == next else { return nil }
        let named = mission != nil || job != nil || !terms.isDisjoint(with: ["halifax", "halifaxs", "evelyn", "evelyns"])
        let context = named || play.profile.activeMissionID == next || play.profile.activeMissionID == first.id
        let appraisal = !terms.isDisjoint(with: ["statuenschätzung", "statuenschaetzung", "statuenschatzung"])
            || (terms.contains("statue") && !terms.isDisjoint(with: ["appraisal", "schätzung", "schaetzung"]))
        let keep = !terms.isDisjoint(with: ["behalten", "behalte", "keep", "kept"])
        let statue = terms.contains("statue") && (context || keep || !terms.isDisjoint(with:
            ["mache", "machen", "tun", "abgeben", "geben", "übergeben", "do", "give", "hand", "gave"]))
        let motel = !terms.isDisjoint(with: ["raum", "zimmer", "motelzimmer", "zimmernummer", "room", "motel", "111", "115"])
        let car = !terms.isDisjoint(with: ["hustler", "lagerraum", "lockup", "storage"]) || (named && !terms.isDisjoint(with: Self.vehicleTerms))
        let loot = !terms.isDisjoint(with: ["schmuck", "jewelry", "zeitung", "zeitungsausschnitt", "newspaper", "clipping", "clippings"])
        guard appraisal || statue || named || (context && (motel || car || loot)) else { return nil }

        let current = partFacts(id: first.id, requested: requested)
        guard current.first?.id == next, play.canResume(next), let stage = play.stage(for: next),
              let part = stage.part, requested == nil || requested == stage.number else { return current }
        // A legacy save may have the story tick but no recorded answer. A question
        // about keeping the statue can explain that option without editing the save.
        let callback = terms.contains("halifax") && !terms.isDisjoint(with: ["anruf", "ruft", "meldet", "call", "calling", "callback"])
        if stage.path == nil, part.id == "find-halifax", appraisal || callback || (statue && keep),
           let hint = part.paths?.first(where: { $0.id == (keep ? "kept" : "first-offer") })?.wait {
            return [AskFact(id: next, kind: stage.status, title: stage.name, detail: hint,
                            route: current.first?.route, exactText: true)]
        }
        guard !stage.isWaiting else { return current }
        let roomHint = part.id == "find-halifax" && motel
        let lootHint = part.id == "speak-evelyn" && (car || loot)
        guard roomHint || lootHint || details else { return current }
        let pins = lootHint || details ? (part.guidePoints ?? []).compactMap(data.marker).compactMap(guidePinFact) : []
        guard let clue = part.trivia?.first else { return pins + current }
        return pins + [AskFact(id: next, kind: stage.status, title: part.title, detail: clue,
                               route: current.first?.route, exactText: true)]
    }

    /// Exact entry names, their English aliases and the mission number outrank generic keywords.
    private func answers(to question: String) -> [AskFact] {
        let asked = Self.words(question)
        let numbers = asked.filter(CodeBook.isClueNumber)
        let codes = !numbers.isEmpty || !asked.isDisjoint(with: ["code", "safe", "tresor", "tresore", "tresorcode", "safecode", "passwort", "password", "türcode", "tuercode", "kombination", "laptop", "computer", "garagencode", "pin"])
        let eggs = !asked.isDisjoint(with: ["easter", "easteregg", "egg", "geheimnis", "eastereggs"])
        let details = eggs || !asked.isDisjoint(with: ["beute", "fundsachen", "fakten", "loot", "fact", "funfact", "fun", "tip", "tipp", "hinweise", "find", "trivia", "versteckt", "hidden"])
        let prerequisites = !asked.isDisjoint(with: ["prerequisite", "unlock", "locked", "voraussetzung", "voraussetzungen", "freischalten", "gesperrt", "abschließen"])
        let urgent = !asked.isDisjoint(with: ["deadline", "miss", "missable", "lose", "verpasse", "verpassen", "verpassbar", "verpassbare", "frist", "verliere", "vorher", "ablauf"])
            || (!prerequisites && !asked.isDisjoint(with: ["zuerst", "before", "bevor", "vor"]))
        let explicit = question.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let (number, part) = Self.labels(in: question)
        let pause = !Self.pauseWords.isDisjoint(with: explicit)
        let wantsPart = !Self.partWords.isDisjoint(with: explicit)

        let phrase = SearchIndex.plain(question) + " "
        func identifies(_ name: String) -> Bool {
            [name, data.text.alias(name)].compactMap { $0 }.contains { title in
                let full = SearchIndex.plain(title)
                return !full.isEmpty && phrase.contains(full + " ")
            }
        }
        if let number, !data.missions.contains(where: { $0.number == number }) { return [] }
        // Some titles are also districts. A local safe search for Ocean Beach should
        // not be answered with a plot summary for the mission named Ocean Beach.
        let glitchQuery = Self.glitchTokens(explicit)
        let glitches = !Self.glitchTerms.isDisjoint(with: glitchQuery)
        let wantsPlace = (codes || eggs || glitches) && !explicit.contains("mission") && !explicit.contains("story")
        let mission = data.missions.first { $0.number == number } ?? data.missions
            .filter { m in
                // English data has no reverse translation table. Accept the German story title as a search term too.
                guard identifies(m.name) || (m.id == "m37-dubious-provenance" && identifies("Dubiose Herkunft")) else { return false }
                return !wantsPlace || !data.mapPlaces.contains { $0.name == m.name }
            }.max { $0.name.count < $1.name.count }
        let job = data.items(in: "optional").filter { identifies($0.title) }.max { $0.title.count < $1.title.count }
        if glitches {
            let story = number != nil || (mission?.name.count ?? 0) >= (job?.title.count ?? 0)
            return glitchFacts(glitchQuery, target: story ? mission?.id : job?.id)
        }
        if !codes && !urgent, let rows = halifaxFacts(Set(explicit), mission: mission, job: job, requested: part, details: details) {
            return rows
        }
        if numbers.isEmpty && (wantsPart || pause || explicit.contains(where: { ["when", "wann", "weiter", "continue"].contains($0) })) {
            if pause, !asked.isDisjoint(with: ["while", "meanwhile", "während", "waehrend", "inzwischen", "solange"]) {
                return nextStep() + waitingFacts()
            }
            if let mission, number != nil || mission.name.count >= (job?.title.count ?? 0) {
                return partFacts(id: mission.id, requested: part)
            }
            if let job, job.parts != nil { return partFacts(id: job.id, requested: part) }
            if let continuation = data.items(in: "optional").first(where: {
                $0.parts != nil && $0.group.map(identifies) == true
            }) {
                return partFacts(id: continuation.id, requested: part)
            }
            let resume = (explicit.contains("wann") && explicit.contains("weiter"))
                || (explicit.contains("when") && explicit.contains("continue"))
            if !wantsPart && (pause || (resume && !play.waitingMissions.isEmpty)) { return waitingFacts() }
            if wantsPart {
                if let active = play.activeStage { return [stageFact(active, requested: part)] }
                if !play.waitingMissions.isEmpty { return waitingFacts() }
                return [AskFact(id: "part-inactive", kind: ui("Story"), title: ui("No active mission"),
                                detail: ui("Open Story and start a guide to check this mission."), route: nil, tab: .story)]
            }
        }
        let trophiesRequested = !asked.isDisjoint(with: ["trophy", "trophie", "trophäe", "trophäen", "trophae", "trophaen", "achievement", "erfolg", "erfolge", "platin", "platinum"])
        if number == nil, trophiesRequested || (mission == nil && job == nil) {
            if let trophy = data.trophies.trophies.first(where: { identifies($0.name) }) {
                return trophyFacts(trophy)
            }
        }
        let near = !asked.isDisjoint(with: ["near", "nearby", "around", "nähe", "naehe", "umgebung", "umkreis"])
            && !data.mapPlaces.contains(where: { identifies($0.name) })
        let trip = !asked.isDisjoint(with: ["route", "trip", "tour", "kapitelplan"])
        if near, !trip, numbers.isEmpty, let active = play.activeMission?.id ?? play.activeQuest?.id,
           (mission?.id ?? job?.id ?? active) == active {
            return nearby(eggs: eggs, codes: codes, loot: !asked.isDisjoint(with: ["loot", "beute", "fundsachen", "funde"]))
        }
        // “Steal Vehicles for Moses” is the side quest. “Moses” alone is the story mission.
        if let m = mission, number != nil || m.name.count >= (job?.title.count ?? 0) {
            if urgent { return leaving(m) }
            if !codes && !details && (m.parts != nil || play.profile.missionStages[m.id] != nil) {
                return partFacts(id: m.id, requested: nil)
            }
            let links = codes ? codeFacts(m.guidePoints, m.guideCodes, title: m.name, route: .mission(m.id)) : []
            if codes && links.isEmpty { return [noCode(m.name, route: .mission(m.id))] }
            let more = details ? extras(m.guidePoints, m.trivia, title: m.name, route: .mission(m.id), eggs: eggs) : []
            if !codes && !details && !play.hasReached(m) { return unlock(m) }
            return links + more + [fact(m, kind: ui("Story mission"))]
        }
        if let job {
            let links = codes ? codeFacts(job.guidePoints, job.guideCodes, title: job.title, route: .item(job.id)) : []
            if codes && links.isEmpty { return [noCode(job.title, route: .item(job.id))] }
            let more = details ? extras(job.guidePoints, job.trivia, title: job.title, route: .item(job.id), eggs: eggs) : []
            return links + more + [fact(job)]
        }

        let wantsOwn = explicit.contains { ["my", "mein", "meine", "meinen", "eigene", "eigenen", "gespeicherte", "saved"].contains($0) }
        if codes, wantsOwn, numbers.isEmpty, !explicit.contains("mission"),
           !asked.isDisjoint(with: ["safe", "tresor", "tresore", "safecode", "tresorcode", "code"]) {
            return play.personalPlaces.filter { pin in
                pin.point.id.flatMap { play.profile.safeCodes[$0] } != nil
            }.compactMap(pinFact)
        }
        if trip || asked.contains("plan") || near {
            if eggs { return ChapterPlan(play: play, focus: .secrets, limit: 6).stops.compactMap { pinFact($0.marker) } }
            if codes { return ChapterPlan(play: play, focus: .codes, limit: 6).stops.compactMap { pinFact($0.marker) } }
            return self.urgent() + tripFacts() + deadlines(2)
        }
        // A named mission or an explicit number was handled above and keeps its own answer.
        if !codes && !details && !trophiesRequested && !play.nextMissions.isEmpty,
           explicit.contains(where: { ["mission", "missionen", "missions", "storymission", "storymissionen"].contains($0) }),
           explicit.contains(where: { ["first", "most", "safest", "compare", "zuerst", "erstes", "meisten", "sichersten", "vergleiche", "vergleichen"].contains($0) }) {
            return compareMissions()
        }
        let current = !asked.isDisjoint(with: ["current", "active", "aktuell", "aktiven", "aktuelle", "aktuellen", "aktueller", "aktiver", "gerade", "dieser", "laufenden", "momentan", "jetzt"])
        if urgent {
            if current, let mission = play.activeMission { return leaving(mission) }
            return self.urgent() + deadlines(8)
        }
        if !codes && !details {
            let progress = !asked.isDisjoint(with: ["fortschritt", "progress", "prozent", "fehlt", "percent"]) || question.contains("100%") || question.contains("100 %")
            let count = progress || trophiesRequested || explicit.contains { ["many", "much", "need", "skip", "left", "missing", "remain", "remaining", "viele", "wieviele", "viel", "wieviel", "oft", "brauche", "fehlen", "überspringen", "auslassen"].contains($0) }
            if let category = data.checklist.categories.first(where: { identifies($0.name) })
                ?? ((count || explicit.count == 1) ? category(for: asked) : nil) {
                return categoryFacts(category, trophyFirst: trophiesRequested)
            }
            if trophiesRequested {
                let open = trophies(8)
                if !asked.isDisjoint(with: ["platin", "platinum"]), let platinum = data.trophies.trophies.first(where: { $0.autoEarn?.rule == "platinum" }) {
                    return [fact(platinum)] + open
                }
                if !open.isEmpty { return open }
                return [AskFact(id: "roadmap", kind: ui("Trophies"), title: ui("The way to platinum"),
                                detail: ui("%lld of %lld trophies earned.", play.earnedTrophies, data.trophies.trophies.count), route: .roadmap)]
            }
            if progress {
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
                let linked = guide.openLinked + guide.linked.filter { play.isFound($0.point) }
                let links = codeFacts(linked.compactMap(\.point.id), guide.codes, title: guide.name, route: .missionGuide)
                return links.isEmpty ? [noCode(guide.name, route: .missionGuide)] : links
            }
            if eggs {
                let linked = guide.linked.filter { $0.layer.group == "easter_eggs" }.compactMap(guidePinFact)
                return linked + nearby(eggs: true, codes: false, loot: false)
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
        for t in data.trophies.trophies where !play.state(of: t).isSpoiler { look(at: t.name) { fact(t) } }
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

    /// Common short names, including German compounds. A drone race is a drone trial,
    /// and selling a car to a fence does not advance the vehicle scanner.
    private func category(for words: Set<String>) -> ChecklistCategory? {
        if !words.isDisjoint(with: ["fahrzeug", "fahrzeuge", "auto", "vehicle", "car"]),
           !words.isDisjoint(with: ["hehler", "verkaufen", "verkauft", "fence", "fenced", "sell", "sold"]) {
            return data.category("fence-veh")
        }
        if words.contains("race") && !words.isDisjoint(with: ["gold", "challenge"]) { return data.category("racegold") }
        return Self.activities.first { !words.isDisjoint(with: $0.1) }.flatMap { data.category($0.0) }
    }

    private static let activities: [(String, Set<String>)] = [
        ("drones", ["drone", "drohne", "drohnen", "drohnenrennen", "drohnenzeitfahren"]),
        ("shooting", ["shooting", "schießstand", "schiessstand"]),
        ("racegold", ["racegold", "rennherausforderungen", "rennherausforderung"]),
        ("races", ["race", "rennen"]),
        ("challenges", ["challenge", "herausforderung", "herausforderungen"]),
        ("flamingos", ["flamingo", "kokainflamingo"]),
        ("stunts", ["stunt", "stuntsprünge"]),
        ("meditation", ["meditation", "meditate", "meditieren", "meditationsorte", "meditationsstellen"]),
        ("cards", ["card", "karte", "karten", "sammelkarten", "sammelkartenset", "kartenset"]),
        ("gangops", ["gang", "gangoperationen", "gangverstecke", "gangversteck"]),
        ("vaults", ["vault", "banktresor", "banktresore"]),
        ("bankjobs", ["bankjob", "bank", "banken", "banküberfälle", "banküberfall"]),
        ("payday", ["payday", "kreditläden"]),
        ("smash", ["smash", "juwelier", "pfandhaus", "pfandhäuser"]),
        ("stickups", ["stickup", "ladenüberfälle", "ladenüberfall"]),
        ("fence-narc", ["narcotic", "drug", "drogen"]),
        ("fence-jewel", ["jewelry", "jewellery", "schmuck"]),
        ("fence-bills", ["bill", "geldscheine", "scheine"]),
        ("kenton", ["kenton", "schatzset"]),
        ("waink-loc", ["waink", "sehenswürdigkeiten", "landmark"]),
        ("underwater", ["underwater", "unterwasserfund", "unterwasserfunde"]),
        ("mags", ["magazine", "magazin", "zeitschriften", "comic", "book", "bücher"]),
        ("playlists", ["playlist"]),
        ("styles", ["style"]),
        ("videogames", ["videogame", "videospiel", "videospiele"]),
        ("pool", ["pool", "billard", "billardgegner"]),
        ("minigolf", ["minigolf", "minigolfplätze", "golf"]),
        ("hoops", ["hoop", "basketball", "basketballkörbe", "körbe"]),
        ("bret", ["bret", "jagdset"]),
        ("vehicles", ["vehicle", "car", "fahrzeug", "fahrzeuge", "auto", "fahrzeugmodelle"]),
        ("weapons", ["weapon", "waffe", "waffen", "standardwaffen"]),
        ("animals", ["animal", "tier", "tiere", "tierarten"]),
        ("optional", ["nebenaufgaben", "nebenmissionen", "nebenjob", "quest"]),
        ("story", ["story", "storyfortschritt", "hauptmissionen", "storymissionen"])
    ]

    private func categoryFacts(_ category: ChecklistCategory, trophyFirst: Bool) -> [AskFact] {
        let checklist = fact(category)
        let linked = data.trophies.trophies.filter {
            $0.autoEarn?.category == category.id && !play.state(of: $0).isSpoiler
        }.map(fact)
        return trophyFirst ? linked + [checklist] : [checklist] + linked
    }

    private func trophyFacts(_ trophy: Trophy) -> [AskFact] {
        let state = play.state(of: trophy)
        guard !state.isSpoiler, let category = state.goal?.category else { return [fact(trophy)] }
        return [fact(trophy), fact(category)]
    }

    /// Only list playable branches on the path to the target, without exposing the target's plot.
    private func unlock(_ mission: Mission) -> [AskFact] {
        let required = Set(play.pathToStart(mission).filter {
            $0.chapter >= play.chapter && !play.isDone($0.id)
        }.map(\.id))
        let count = required.count == 1 ? ui("1 mission to go") : ui("%lld missions to go", required.count)
        let gate = AskFact(id: mission.id, kind: ui("Story mission"), title: mission.name,
                           detail: ui("Not open yet.") + " " + count + ".", route: .mission(mission.id))
        return [gate] + play.missionOptions.filter { required.contains($0.id) }.prefix(3).map {
            AskFact(id: $0.id, kind: ui("Open now"), title: ui("Mission %lld, %@", $0.mission.number, $0.mission.name),
                    detail: ui("Can be started now.") + " " + $0.explanation, route: .mission($0.id))
        }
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
        if let stage = play.stage(for: mission.id), stage.hasParts || stage.pause != nil {
            if play.canStartPart(mission) || play.waitingMissions.contains(where: { $0.id == mission.id }) {
                return stageFact(stage)
            }
        }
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
        if item.parts != nil, let row = partFacts(id: item.id, requested: nil).first { return row }
        let category = data.category(ofItem: item.id)
        let isQuest = category?.id == "optional"
        let isLocked = !play.isReachable(item) || (category?.unlockChapter ?? 0) > play.chapter
        var parts = [play.isDone(item.id) ? ui("Done.") : play.isGone(item) ? ui("The chance is gone.") : isLocked ? ui("Not open yet.") : ui("Still open.")]
        if let event = play.requiredInvitation(for: item), !play.isDone(event), !play.isDone(item.id) {
            parts.append(play.isGone(event) ? ui("“%@” was missed", event.title) : ui("Complete first · %@", event.title))
        }
        if isLocked && play.outcome(item) == .open {
            if let mission = data.mission(item.unlockedBy), !play.isDone(mission.id), mission.chapter >= play.chapter {
                parts.append(ui("Opens after mission %lld", mission.number) + " · " + mission.name + ".")
            }
            let previous = item.prerequisites.filter { !play.isDone($0) }.compactMap(data.item)
            if !previous.isEmpty { parts.append(ui("Complete first · %@", previous.map(\.title).joined(separator: ", "))) }
        }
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
        let value = category.id == "story" ? play.storyDone : play.count(category)
        let left = play.isComplete(category) ? 0 : max(0, category.required - value)
        var details = [ui("%@ of %@ done, %@. Worth %lld%% of the 100%%. ", category.amountText(value), category.amountText(category.required),
                          left == 0 ? ui("complete") : ui("%@ to go", category.amountText(left)), category.weight).trimmingCharacters(in: .whitespaces)]
        if left > 0, category.id != "story", let spare = category.spare {
            let missed = data.items(in: category.id).filter { play.outcome($0) == .missed }.reduce(0) { $0 + ($1.amount ?? 1) }
            details.append(spare > missed ? ui("You can still skip up to %lld for 100%%.", spare - missed) : ui("No spares") + ".")
        }
        if left > 0 {
            if let summary = category.summary { details.append(clip(summary, 120)) }
            details.append(clip(category.unlockNote, 140))
        }
        return AskFact(id: category.id, kind: ui("Activity"), title: category.name,
                       detail: details.joined(separator: " "), route: .category(category.id))
    }

    private func fact(_ trophy: Trophy) -> AskFact {
        let state = play.state(of: trophy)
        if state.isSpoiler {
            return AskFact(id: trophy.id, kind: ui("Trophies"), title: ui("Hidden trophy"),
                           detail: ui("Could spoil the story. Open it to reveal."), route: .trophy(trophy.id))
        }
        var details = [state.isEarned ? ui("Earned.") : ui("Not earned yet.")]
        if !state.isEarned {
            if let goal = state.goal, goal.target > goal.value {
                details = [goal.line + " · " + ui("%@ to go", goal.text(goal.target - goal.value)) + "."]
                let groups = play.missingGroups(for: trophy).compactMap(\.group)
                if !groups.isEmpty { details.append(ui("Still missing") + " · " + groups.prefix(3).joined(separator: ", ") + (groups.count > 3 ? "…" : ".")) }
            }
            if state.risk == .passed { details.append(ui("The chance is gone.")) }
            else if state.risk == .open { details.append(ui("Can be missed") + ".") }
        }
        details.append(clip(trophy.howToGet, 200))
        return AskFact(id: trophy.id, kind: ui("%@ trophy", ui(trophy.grade)), title: trophy.name,
                       detail: details.joined(separator: " "), route: .trophy(trophy.id))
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
