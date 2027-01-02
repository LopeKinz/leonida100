import Foundation

/// One player's state applied to the game data: what is done, what is open, what comes next
/// and what is about to be lost. Pure functions, no UI, no storage.
struct Playthrough {
    let data: GameData
    let profile: Profile

    var chapter: Int { profile.currentChapter }
    func isDone(_ id: String) -> Bool { profile.checked.contains(id) }

    // MARK: - Checklist

    func count(_ category: ChecklistCategory) -> Int { profile.counts[category.id] ?? 0 }
    /// A single out-of-order tick must not skip the story. A player who set a later
    /// chapter manually can leave earlier chapters unrecorded, as in isReady.
    var storyFinished: Bool {
        guard let finale = data.missions.last, isDone(finale.id) else { return false }
        return data.finalePath.allSatisfy { $0.chapter < chapter || isDone($0.id) }
    }
    func fraction(_ category: ChecklistCategory) -> Double {
        isComplete(category) ? 1 : Double(count(category)) / Double(max(category.required, 1))
    }
    func isComplete(_ category: ChecklistCategory) -> Bool {
        category.id == "story" ? storyFinished : count(category) >= category.required
    }

    /// Overall 100 % progress (0...1); the category weights add up to 100.
    var overall: Double { data.checklist.categories.reduce(0) { $0 + Double($1.weight) * fraction($1) } / 100 }
    var isFinished: Bool { data.checklist.categories.allSatisfy(isComplete) }
    var completeCategories: Int { data.checklist.categories.filter(isComplete).count }

    func fraction(ofGroup group: String) -> Double {
        let categories = data.checklist.categories.filter { $0.group == group }
        let weight = categories.reduce(0) { $0 + $1.weight }
        return weight == 0 ? 0 : categories.reduce(0) { $0 + Double($1.weight) * fraction($1) } / Double(weight)
    }

    var remainingHours: Double { data.checklist.categories.reduce(0) { $0 + $1.hours * (1 - fraction($1)) } }
    /// Whole hours, rounded up, so that every screen shows the same number.
    var hoursToGo: Int { Int(remainingHours.rounded(.up)) }

    func categoryGate(_ category: ChecklistCategory) -> Mission? {
        guard let mission = data.mission(category.unlockedBy), !hasPassed(mission) else { return nil }
        return mission
    }

    /// Activities that are unlocked in the current chapter and not finished yet.
    var openActivities: [ChecklistCategory] {
        guard canRoam else { return [] }
        return data.checklist.categories.filter { category in
            guard category.id != "story", category.id != "optional",
                  (category.unlockChapter ?? 1) <= chapter, categoryGate(category) == nil, !isComplete(category) else { return false }
            let entries = data.items(in: category.id)
            return entries.isEmpty || entries.contains(where: recommendable)
        }
    }

    // MARK: - Story

    var storyDone: Int { data.missions.filter { isDone($0.id) }.count }

    /// Position on the story road: whole chapters plus the part of the current one.
    var roadProgress: Double {
        let p = progress(ofChapter: chapter)
        return Double(chapter) + (p.total == 0 ? 0 : Double(p.done) / Double(p.total))
    }

    /// Everything that has to be finished before this mission, itself included, in story order.
    func path(to mission: Mission) -> [Mission] {
        let full = data.path(to: mission)
        guard let gate = mission.afterPart else { return full }
        return full.filter { $0.id != gate.mission }
    }

    func progress(ofChapter number: Int) -> (done: Int, total: Int) {
        let missions = data.missions(in: number)
        return (missions.filter { isDone($0.id) }.count, missions.count)
    }

    func isChapterDone(_ number: Int) -> Bool {
        guard let finale = data.missions(in: number).last, isDone(finale.id) else { return false }
        return path(to: finale).allSatisfy { $0.chapter != number || isDone($0.id) }
    }

    func finishesChapter(_ mission: Mission) -> Bool {
        guard let finale = data.missions(in: mission.chapter).last,
              mission.id == finale.id || isDone(finale.id) else { return false }
        let required = path(to: finale).filter { $0.chapter == mission.chapter }
        return required.contains { $0.id == mission.id } && required.allSatisfy { $0.id == mission.id || isDone($0.id) }
    }

    /// Prerequisites of a mission: the listed ones, else simply the mission before it.
    func prerequisites(of mission: Mission) -> [Mission] {
        if let requires = mission.requires { return requires.compactMap(data.mission) }
        return data.mission(before: mission).map { [$0] } ?? []
    }

    func isReady(_ mission: Mission) -> Bool {
        prerequisites(of: mission).allSatisfy { meets($0, for: mission) }
    }

    func meets(_ required: Mission, for mission: Mission) -> Bool {
        if hasPassed(required) { return true }
        guard let gate = mission.afterPart, gate.mission == required.id,
              let parts = required.parts, let saved = profile.missionStages[required.id],
              let index = parts.firstIndex(where: { $0.id == gate.part }),
              let id = saved.partID, let ongoing = parts.firstIndex(where: { $0.id == id }) else { return false }
        return ongoing > index && isReady(required)
    }

    /// Done, open to start or in a chapter already left behind. Whatever tells what happens beyond that stays covered, everywhere in the app.
    func hasReached(_ mission: Mission) -> Bool { isDone(mission.id) || isReady(mission) || mission.chapter < chapter }
    func hasReached(_ decision: Decision) -> Bool { data.mission(of: decision).map(hasReached) ?? (decision.chapter <= chapter) }

    /// Nothing of the chapter has been reached, so its flowchart stays closed as a whole.
    func isAhead(_ chart: Flowchart) -> Bool { !data.missions(in: chart.chapter).contains(where: hasReached) }
    /// The signs of a flowchart that stay covered: decisions and what comes of them. Missions can always be read.
    func hiddenNodes(in chart: Flowchart) -> Set<String> {
        Set(chart.nodes.filter { !$0.isMission && data.mission(of: $0, in: chart).map(hasReached) != true }.map(\.id))
    }

    /// Open missions that can be started now, in story order.
    var nextMissions: [Mission] {
        storyFinished ? [] : data.missions.filter {
            $0.chapter >= chapter && !isDone($0.id) && profile.missionStages[$0.id]?.wait == nil && isReady($0)
        }
    }

    // MARK: - Side quests and deadlines

    /// Pool Day is recorded as a missable. Eddie's later invitation depends on it.
    func requiredInvitation(for item: Item) -> Missable? {
        guard let id = item.afterEvent, let event = data.missable(id), (event.quests ?? []).isEmpty else { return nil }
        return event
    }

    /// Older backups can be in the middle of the invited quest without a separate
    /// tick for the conversation. Resume it without adding that tick to the save.
    private func pendingInvitation(for item: Item) -> Missable? {
        guard let event = requiredInvitation(for: item), !isDone(event) else { return nil }
        if profile.activeMissionID == item.id && !profile.missed.contains(event.id) { return nil }
        return event
    }

    /// Open right now: unlocked by its mission (else by chapter), its chain has got this far, and not gone yet.
    func isAvailable(_ item: Item) -> Bool {
        guard profile.missionStages[item.id]?.wait == nil, isUnlocked(item) else { return false }
        return item.parts == nil || stage(for: item.id)?.blockedBy.isEmpty == true
    }

    /// An optional continuation can still expire while the player is waiting for a call.
    func isUnlocked(_ item: Item) -> Bool {
        if isDone(item.id) || isGone(item) { return false }
        if pendingInvitation(for: item) != nil { return false }
        // The Starlet Motel has no home console.
        if chapter == 2, data.category(ofItem: item.id)?.id == "videogames",
           item.points?.contains(where: { $0.hasPrefix("map-ogm-safehouse-") }) == true { return false }
        guard item.prerequisites.allSatisfy(isDone) else { return false }
        if item.character == "Jason & Lucia", hasPassed(data.mission("m67-making-gainz")),
           !hasPassed(data.mission("m82-vcia-takedown")) { return false }
        if let mission = data.mission(item.unlockedBy) { return isDone(mission.id) || mission.chapter < chapter }
        guard let opens = item.chapter else { return false }
        return opens <= chapter
    }

    func isReachable(_ item: Item) -> Bool {
        guard item.chapter == nil && item.unlockedBy == nil && item.afterEvent == nil else { return isAvailable(item) }
        // Most collectibles do not say when they open: those are there from the start.
        return !isDone(item.id) && !isGone(item) && item.prerequisites.allSatisfy(isDone)
    }

    /// Keep discoveries selectable, but do not assume an unverified store has appeared.
    func recommendable(_ item: Item) -> Bool {
        guard isReachable(item) else { return false }
        if item.requiresDiscovery == true && !storyFinished {
            return item.points?.contains(where: profile.savedPlaces.contains) == true
        }
        return true
    }

    /// The mission that ends this chance; without an exact one, the point of no return of its chapter.
    func lastChance(_ missable: Missable) -> Mission? {
        let options = ([missable.before].compactMap { $0 } + (missable.alsoBefore ?? [])).compactMap { data.mission($0) }
        return options.first(where: { isDone($0.id) }) ?? options.first(where: isReady) ?? options.first
            ?? missable.chapter.flatMap { data.missions(in: $0).first(where: endsChapter) }
    }

    /// The mission that ends this entry, stated by itself or by the missable that describes it.
    func lastChance(_ item: Item) -> Mission? { data.mission(item.availableUntil) ?? data.missable(quest: item.id).flatMap(lastChance) }

    func lastChance(_ deadline: Deadline) -> Mission? {
        switch deadline {
        case .missable(let missable): return lastChance(missable)
        case .quest(let quest): return lastChance(quest)
        }
    }

    /// What became of something that can be missed.
    enum Outcome: String { case open, done, missed }

    func outcome(_ item: Item) -> Outcome { isDone(item.id) ? .done : isGone(item) ? .missed : .open }
    func outcome(_ missable: Missable) -> Outcome { isDone(missable) ? .done : isGone(missable) ? .missed : .open }
    /// A hint in the text of a mission has no page and no deadline, only what the player says.
    func outcome(ofHint id: String) -> Outcome { isDone(id) ? .done : profile.missed.contains(id) ? .missed : .open }

    func outcome(_ deadline: Deadline) -> Outcome {
        switch deadline {
        case .missable(let missable): return outcome(missable)
        case .quest(let quest): return outcome(quest)
        }
    }

    /// Too late for it: the player says so, or the game has closed it.
    func isGone(_ item: Item) -> Bool { profile.missed.contains(item.id) || isClosed(item) }

    func isGone(_ missable: Missable) -> Bool {
        if isDone(missable) { return false }
        if isClosed(missable) { return true }
        let quests = quests(of: missable)
        return quests.isEmpty ? profile.missed.contains(missable.id) : quests.allSatisfy { outcome($0) != .open }
    }

    /// The story has moved past the mission that ends it.
    func isPast(_ item: Item) -> Bool { hasPassed(lastChance(item)) }
    /// The story ended it, or the part before it was missed.
    func isClosed(_ item: Item) -> Bool {
        isPast(item) || missedPart(before: item) != nil || pendingInvitation(for: item).map(isGone) == true
    }
    func isClosed(_ missable: Missable) -> Bool {
        let quests = quests(of: missable)
        return hasPassed(lastChance(missable)) || !quests.isEmpty && quests.allSatisfy(isClosed)
    }

    /// The part of its chain without which this one never opens.
    func missedPart(before item: Item) -> Item? {
        var pending = item.prerequisites, visited = Set<String>()
        while let id = pending.popLast() {
            guard visited.insert(id).inserted, !isDone(id), let part = data.item(id) else { continue }
            if profile.missed.contains(id) || isPast(part) { return part }
            pending.append(contentsOf: part.prerequisites)
        }
        return nil
    }

    func isMarkedMissed(_ deadline: Deadline) -> Bool {
        switch deadline {
        case .missable(let missable): return ([missable.id] + (missable.quests ?? [])).contains(where: profile.missed.contains)
        case .quest(let quest): return profile.missed.contains(quest.id)
        }
    }

    func isClosed(_ deadline: Deadline) -> Bool {
        switch deadline {
        case .missable(let missable): return isClosed(missable)
        case .quest(let quest): return isClosed(quest)
        }
    }

    /// Any side quest can slip away, through a choice or a text left unanswered. Other entries only if a mission ends them.
    func canBeMissed(_ item: Item) -> Bool { data.category(ofItem: item.id)?.id == "optional" || lastChance(item) != nil }

    /// Most missables are an entry of a list at the same time; those follow what is ticked or missed there.
    func quests(of missable: Missable) -> [Item] { (missable.quests ?? []).compactMap(data.item) }

    func isDone(_ missable: Missable) -> Bool {
        if let step = missable.resolvedBy, isDone(step) { return true }
        if let pickup = missable.missionPickup, isDone(pickup) { return true }
        if let quests = missable.quests, !quests.isEmpty { return quests.allSatisfy(isDone) }
        return isDone(missable.id)
    }

    func hasPassed(_ mission: Mission?) -> Bool {
        guard let mission else { return false }
        return isDone(mission.id) || mission.chapter < chapter
    }

    /// Side quests that can be started now and do not run out (those are in `deadlines`).
    var openSideQuests: [Item] {
        data.items(in: "optional").filter { $0.availableUntil == nil && data.missable(quest: $0.id) == nil && isAvailable($0) }
    }

    /// Something that will be lost: a missable or a side quest with an end.
    enum Deadline: Identifiable, Sendable {
        private var status: String? {
            switch self {
            case .missable(let warning): return warning.status
            case .quest(let quest): return quest.status
            }
        }

        /// When two tasks expire together, do not send the player on an unverified errand first.
        var priority: Int {
            switch status {
            case "unverified": return 2
            case "disputed": return 1
            default: return 0
            }
        }

        var priorityLabel: String {
            switch status {
            case "unverified": return ui("Optional tip")
            case "disputed": return ui("Check before starting")
            default: return ui("Do this first")
            }
        }

        var sourceNote: String? {
            switch status {
            case "unverified": return ui("Not confirmed yet.")
            case "disputed": return ui("Guides disagree about this one.")
            default: return nil
            }
        }

        func timingLabel(before mission: Mission) -> String {
            if let sourceNote { return ui("Before “%@”", mission.name) + " · " + sourceNote }
            return ui("You could miss this when you start “%@”.", mission.name)
        }

        var isDuringMission: Bool {
            if case .missable(let warning) = self { return warning.missionPickup != nil }
            return false
        }

        var title: String {
            switch self {
            case .missable(let m): return m.title
            case .quest(let q): return q.title
            }
        }

        case missable(Missable)
        case quest(Item)

        var id: String {
            switch self {
            case .missable(let m): return m.id
            case .quest(let q): return q.id
            }
        }
    }

    /// Missables that are side quests at the same time are listed as those.
    func isSideQuest(_ missable: Missable) -> Bool {
        (missable.quests ?? []).contains { data.category(ofItem: $0)?.id == "optional" }
    }

    /// Everything still open that the current chapter takes away, soonest first.
    var deadlines: [Deadline] {
        let missables = data.missables.filter {
            !isSideQuest($0) && !isDone($0) && !isGone($0) && $0.chapter == chapter
                && ($0.unlockedBy == nil || hasPassed(data.mission($0.unlockedBy)))
        }
        let quests = data.items(in: "optional").filter { ($0.availableUntil != nil || data.missable(quest: $0.id) != nil) && isUnlocked($0) }
        let all: [(Deadline, Int)] = missables.map { (.missable($0), lastChance($0)?.number ?? Int.max) }
            + quests.map { (.quest($0), lastChance($0)?.number ?? Int.max) }
        return all.sorted { ($0.1, $0.0.priority) < ($1.1, $1.0.priority) }.map(\.0)
    }

    /// Deadlines attached to the mission, including pickups inside it.
    func endings(with mission: Mission) -> [Deadline] {
        let missables = data.missables.filter {
            $0.before == mission.id || $0.alsoBefore?.contains(mission.id) == true
                || ($0.before == nil && lastChance($0)?.id == mission.id)
        }
        let items = data.itemsEnding(with: mission)
        // Some quests carry their deadline only in the missable that describes them.
        let others = missables.filter(isSideQuest).flatMap { $0.quests ?? [] }.compactMap(data.item).filter { quest in !items.contains { $0.id == quest.id } }
        let all = missables.filter { !isSideQuest($0) }.map(Deadline.missable)
            + (items.filter { data.missable(quest: $0.id).map(isSideQuest) != false } + others).map(Deadline.quest)
        return all.sorted { $0.priority < $1.priority }
    }

    /// What was not done in these chapters before the story took it away.
    func leftBehind(in chapters: ClosedRange<Int>) -> [Deadline] {
        let missables = data.missables.filter { $0.chapter.map(chapters.contains) == true && isGone($0) }
        let quests = data.items(in: "optional").filter { quest in
            data.missable(quest: quest.id) == nil && !isDone(quest.id) && isGone(quest) && lastChance(quest).map { chapters.contains($0.chapter) } == true
        }
        return missables.map(Deadline.missable) + quests.map(Deadline.quest)
    }

    /// What will be lost if the player goes through this mission without collecting it.
    func lost(byStarting mission: Mission) -> [Deadline] {
        endings(with: mission).filter { outcome($0) == .open }
    }

    /// A batch may both resolve a task and pass its deadline. Report only tasks still
    /// missed afterwards, once even if two alternative start points close them.
    func lost(byCompleting missions: [Mission]) -> [Deadline] {
        let after = projectedPosition(missions, starting: nil)
        var seen = Set<String>()
        return missions.filter { !isDone($0.id) }.flatMap { lost(byStarting: $0) }.filter {
            seen.insert($0.id).inserted && after.outcome($0) == .missed
        }
    }

    /// Only recommend a backup in which the activity was actually available to this profile.
    func missedSince(_ earlier: Profile) -> [Deadline] {
        guard earlier.id == profile.id else { return [] }
        let snapshot = Playthrough(data: data, profile: earlier)
        var matches = snapshot.deadlines.filter { outcome($0) == .missed }
        let known = Set(matches.map(\.id))
        for item in data.items(in: "optional") where !known.contains(item.id) && outcome(item) == .missed && snapshot.isAvailable(item) {
            matches.append(.quest(item))
        }
        return matches
    }

    func endsChapter(_ mission: Mission) -> Bool { data.chapter(mission.chapter)?.pointOfNoReturn == mission.name }

    /// Worth a separate save: it ends free roam or something can still be lost.
    func deservesBackupSave(_ mission: Mission) -> Bool {
        endsChapter(mission) || !lost(byStarting: mission).isEmpty || guideChecks(mission).contains { $0.outcome == .open }
    }

    // MARK: - Trophies

    /// Why a trophy is earned without a manual tick, or nil. Derived, never stored, so
    /// unticking the mission un-earns the trophy again.
    func autoReason(_ trophy: Trophy) -> String? {
        if trophy.comesWith100 == true && isFinished { return ui("100% completion") }
        guard let rule = trophy.autoEarn else { return nil }
        if let ids = rule.missions, !ids.isEmpty, ids.allSatisfy(isDone) {
            return ids.compactMap { data.mission($0)?.name }.map { ui("“%@” done", $0) }.joined(separator: ", ")
        }
        if let goal = counterGoal(of: trophy), goal.value >= goal.target { return ui("%@: %@ of %@", goal.category.name, goal.category.amountText(goal.target), goal.category.amountText(goal.target)) }
        if rule.rule == "100%" && isFinished { return ui("100% completion") }
        if rule.rule == "platinum", data.trophies.trophies.allSatisfy({ $0.autoEarn?.rule == "platinum" || isEarned($0) }) {
            return ui("All other trophies earned")
        }
        return nil
    }

    func isEarned(_ trophy: Trophy) -> Bool { isDone(trophy.id) || autoReason(trophy) != nil }
    var earnedTrophies: Int { data.trophies.trophies.filter(isEarned).count }

    /// A player can have dozens of victories without ever visiting the last venue.
    func missingGroups(for trophy: Trophy) -> [Item] {
        guard trophy.autoEarn?.distinctGroups != nil, let goal = counterGoal(of: trophy), goal.value < goal.target else { return [] }
        let items = data.items(in: goal.category.id)
        var seen = Set(items.filter { isDone($0.id) }.compactMap(\.group))
        let eligible = items.filter(recommendable) + items
        return eligible.filter { item in item.group.map { seen.insert($0).inserted } ?? false }
    }

    /// Live counter behind a trophy, e.g. 8 of 42 gold medals.
    func counterGoal(of trophy: Trophy) -> (category: ChecklistCategory, value: Int, target: Int)? {
        guard let rule = trophy.autoEarn, let category = data.category(rule.category), let target = rule.count else { return nil }
        if let groups = rule.distinctGroups {
            let distinct = Set(data.items(in: category.id).filter { isDone($0.id) }.compactMap(\.group))
            return (category, count(category) >= target ? groups : distinct.count, groups)
        }
        return (category, count(category), target)
    }

    // MARK: - Map

    func codeText(for marker: GameData.PlacedMarker) -> String {
        if let id = marker.point.id, let code = profile.safeCodes[id] { return ui("My code · %@", code) }
        if marker.layer.key == MapLayerInfo.safes { return marker.point.safeCodeSummary }
        if let code = marker.point.code { return ui("Door code · ") + code }
        return marker.layer.name
    }

    var personalPlaces: [GameData.PlacedMarker] {
        let saved = Set(profile.savedPlaces)
        let additional = profile.safeCodes.keys.filter { !saved.contains($0) }.sorted()
        return (profile.savedPlaces + additional).compactMap(data.marker)
    }

    var lastFind: GameData.PlacedMarker? {
        guard let id = profile.lastFindID, let pin = data.marker(id),
              isFound(pin.point) || data.items(at: pin.point).contains(where: { isDone($0.id) }) else { return nil }
        return pin
    }

    func isFound(_ point: MapPoint) -> Bool { data.isFound(point, checked: profile.checked) }
    /// Only a trip can narrow a venue to a single planned challenge.
    func outcome(at point: MapPoint, goals: [String: String]) -> Outcome {
        if let id = point.id, let item = goals[id].flatMap(data.item) { return outcome(item) }
        return outcome(at: point)
    }

    func outcome(at point: MapPoint) -> Outcome {
        if let id = point.id, let pickup = data.missionPickup(at: id) { return outcome(pickup) }
        if let id = point.id, let hint = data.hintByPin[id], !isDone(id) { return outcome(ofHint: hint) }
        return isFound(point) ? .done : data.item(of: point).map(isGone) == true ? .missed : .open
    }

    /// Open markers around a place that still count: nothing the checklist has enough of or that opens in a later chapter.
    func openSpots(near place: MapSpot, within metres: Double = 250) -> Int {
        guard canRoam else { return 0 }
        let wanted = Set(data.checklist.categories.filter { $0.group == "exploration" && !isComplete($0) && ($0.unlockChapter ?? 0) <= chapter }.map(\.id))
        let radius = metres / MapDistance.metres
        return (data.map?.layers ?? []).reduce(0) { sum, layer in
            guard let category = layer.category, wanted.contains(category), let points = data.points[layer.key] else { return sum }
            return sum + points.filter { hypot($0.x - place.x, $0.y - place.y) < radius && !isFound($0) && counts($0, in: layer) }.count
        }
    }

    /// A find that still moves a counter: for its entry, for one it hosts or for the set its layer is. A pool table without an opponent does not.
    private func counts(_ point: MapPoint, in layer: MapLayerInfo) -> Bool {
        if let item = data.item(of: point) { return item.amount != 0 && isReachable(item) }
        let hosted = data.items(at: point)
        return hosted.isEmpty ? layer.collectible && data.album(layer) != nil : hosted.contains { $0.amount != 0 && isReachable($0) }
    }
}
