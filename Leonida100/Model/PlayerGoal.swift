import Foundation

enum PlayGoal: String, Codable, CaseIterable {
    case story, chapter, completion

    var title: String {
        switch self {
        case .story: return ui("Follow the story")
        case .chapter: return ui("Make the most of this chapter")
        case .completion: return ui("Reach 100%")
        }
    }

    var shortLabel: String {
        switch self {
        case .story: return ui("Story")
        case .chapter: return ui("Chapter")
        case .completion: return ui("100%")
        }
    }
}

struct ActivitySuggestion {
    let category: ChecklistCategory
    let item: Item?
    let reason: String
    let mapFocus: MapFocus?

    var id: String { item?.id ?? category.id }
    var title: String { item?.title ?? category.name }
    var route: Route { item.map { .item($0.id) } ?? .category(category.id) }
    var laterID: String { category.id == "optional" ? id : category.id }
}

extension Playthrough {
    /// Only the home console for this chapter is usable. A bookmark at a future home
    /// must not make it the closest or preferred place for a challenge.
    func chapterMarkers(of item: Item) -> [GameData.PlacedMarker] {
        data.markers(of: item).filter {
            $0.layer.key != "ogm_safehouses" || ChapterPlan.isHome($0.point.id ?? "", chapter: chapter)
        }
    }

    /// Hiding the last remaining suggestion would immediately offer the same list again.
    func canPostpone(_ target: ActivitySuggestion) -> Bool {
        if !storyFinished && !nextMissions.isEmpty { return true }
        var future = profile
        future.later.insert(target.laterID)
        return Playthrough(data: data, profile: future).suggestedActivity != nil
    }

    /// An actual deadline or an explicitly started journey takes priority over this preference.
    var suggestedActivity: ActivitySuggestion? {
        guard canRoam, !isFinished else { return nil }
        if profile.playGoal == .story {
            guard !profile.missionStages.isEmpty, nextMissions.isEmpty, !waitingMissions.isEmpty else { return nil }
            return chapterJob ?? checklistGoal
        }
        if profile.playGoal == .chapter, let job = chapterJob { return job }
        return checklistGoal
    }

    private func suggestion(_ category: ChecklistCategory, _ item: Item?, _ reason: String) -> ActivitySuggestion {
        let map: MapFocus?
        if let item, !chapterMarkers(of: item).isEmpty || (item.layers ?? []).contains(where: { data.layer($0) != nil }) {
            map = .item(item.id)
        } else { map = nil }
        return ActivitySuggestion(category: category, item: item, reason: reason, mapFocus: map)
    }

    /// Check what the player can start, including the first playable part of a timed chain.
    private var chapterJob: ActivitySuggestion? {
        guard let category = data.category("optional") else { return nil }
        let jobs = data.items(in: category.id)
        let available = jobs.filter { !profile.later.contains($0.id) && isAvailable($0) }
        guard !available.isEmpty else { return nil }
        var ends: [String: Mission] = [:]
        for job in jobs where outcome(job) == .open {
            guard let gate = lastChance(job), gate.chapter == chapter else { continue }
            var stack = [job], seen = Set<String>()
            while let part = stack.popLast() {
                guard seen.insert(part.id).inserted, !isDone(part.id) else { continue }
                if gate.number < ends[part.id]?.number ?? .max { ends[part.id] = gate }
                stack += part.prerequisites.compactMap(data.item)
            }
        }

        let saved = Set(profile.savedPlaces)
        let followUps = Set(jobs.filter { outcome($0) == .open && ($0.chapter ?? chapter) <= chapter }.flatMap(\.prerequisites))
        func rank(_ job: Item) -> (Int, Int, Int, Int, Int) {
            let priority = Deadline.quest(job).priority
            let time = job.timing != nil ? 0 : (ends[job.id] != nil ? 1 : 2)
            let bookmarked = (job.points ?? []).contains(where: saved.contains)
            return (priority, time, ends[job.id]?.number ?? .max, bookmarked ? 0 : 1, followUps.contains(job.id) ? 0 : 1)
        }
        guard let job = available.min(by: { rank($0) < rank($1) }) else { return nil }
        var notes: [String] = []
        if let confidence = Deadline.quest(job).sourceNote { notes.append(confidence) }
        if let timing = job.timing { notes.append(timing) }
        else if let end = ends[job.id] {
            notes.append(lastChance(job) == nil ? ui("A later step in this chain can expire before “%@”.", end.name) : ui("Before “%@”", end.name))
        }
        if notes.isEmpty {
            var future = profile
            future.checked.insert(job.id)
            let after = Playthrough(data: data, profile: future)
            let more = data.checklist.categories.filter { $0.id != "story" && !isComplete($0) }.flatMap { data.items(in: $0.id) }
                .filter { $0.prerequisites.contains(job.id) && after.recommendable($0) }
            if more.count == 1 { notes.append(ui("Next in this chain · %@", more[0].title)) }
            else if !more.isEmpty { notes.append(ui("Meets the last requirement for %lld more entries.", more.count)) }
            else { notes.append(job.goal ?? job.trigger ?? category.name) }
        }
        return suggestion(category, job, notes.joined(separator: " "))
    }

    /// Prefer a final tick, credit in two categories or something close to the last actual find.
    private var checklistGoal: ActivitySuggestion? {
        let saved = Set(profile.savedPlaces)
        let origin = lastFind?.position
        typealias Score = (tier: Int, distance: Double, rate: Double, progress: Double)
        var best: (rank: Score, category: ChecklistCategory, item: Item?, extra: ChecklistCategory?)?
        for category in data.checklist.categories where category.id != "story" && !isComplete(category)
            && !profile.later.contains(category.id) && (category.unlockChapter ?? 1) <= chapter && categoryGate(category) == nil {
            let list = CategoryLister(play: self, category: category)
            let entries = list.needed
            let remaining = category.required - count(category)
            let extra = (category.countsTowards ?? []).compactMap { data.category($0) }.first { !isComplete($0) }
            let rate = Double(category.weight) / max(0.1, category.hours)
            let progress = fraction(category)
            func consider(_ item: Item?) {
                let places = item.map(chapterMarkers) ?? []
                let marked = places.contains { saved.contains($0.point.id ?? "") }
                let closes = item.map { ($0.amount ?? 1) >= remaining } ?? false
                var distance = Double.infinity
                if let origin {
                    for marker in places {
                        distance = min(distance, StoryRoute.distance(marker.position, origin) * MapDistance.metres)
                    }
                }
                let tier: Int
                if closes { tier = 0 }
                else if extra != nil { tier = 1 }
                else if marked { tier = 2 }
                else if distance <= 300 { tier = 3 }
                else if profile.playGoal == .chapter && !storyFinished { return }
                else { tier = item == nil && count(category) == 0 ? 5 : 4 }
                let rank: Score = (tier, distance <= 300 ? distance : .infinity, -rate, -progress)
                if best == nil || rank < best!.rank { best = (rank, category, item, extra) }
            }
            if entries.isEmpty { consider(nil); continue }
            let ready = list.nextEntries.filter { item in
                !profile.later.contains(item.id) && item.status != "unverified" && item.status != "disputed"
                    && recommendable(item)
            }
            for item in ready { consider(item) }
            if ready.isEmpty && category.id != "optional", let job = firstPrerequisite(for: entries),
               let jobs = data.category("optional") {
                let rank: Score = (extra != nil ? 1 : 4, .infinity, -rate, -progress)
                if best == nil || rank < best!.rank { best = (rank, jobs, job, category) }
            }
        }
        guard let best else { return nil }
        if best.category.id == "optional", let target = best.extra {
            return suggestion(best.category, best.item, ui("First step towards “%@”.", target.name))
        }
        let reason: String
        switch best.rank.tier {
        case 0: reason = ui("This completes “%@” for 100%%.", best.category.name)
        case 1: reason = ui("Also counts towards “%@”.", best.extra?.name ?? "")
        case 2: reason = ui("This saved place still counts towards “%@”.", best.category.name)
        case 3: reason = ui("%@ from your last find, straight line.", MapDistance.text(metres: best.rank.distance))
        default: reason = ui("Quick progress · %@ left for “%@”.", best.category.amountText(best.category.required - count(best.category)), best.category.name)
        }
        return suggestion(best.category, best.item, reason)
    }

    /// A required side job can still unlock entries after its own checklist quota was met.
    private func firstPrerequisite(for entries: [Item]) -> Item? {
        var seen = Set<String>()
        func first(_ item: Item) -> Item? {
            guard seen.insert(item.id).inserted, outcome(item) == .open,
                  item.status != "unverified" && item.status != "disputed",
                  !profile.later.contains(item.id), (item.chapter ?? 0) <= chapter else { return nil }
            if let mission = data.mission(item.unlockedBy), !hasPassed(mission) { return nil }
            if data.category(ofItem: item.id)?.id == "optional", isAvailable(item) { return item }
            for previous in item.prerequisites.compactMap(data.item) {
                if let job = first(previous) { return job }
            }
            return nil
        }
        for item in entries where !item.prerequisites.isEmpty {
            if let job = first(item) { return job }
        }
        return nil
    }
}

extension Playthrough {
    /// Show the very same action in a goal or backup preview, without changing the active save.
    var nextTitle: String {
        switch nextStep {
        case .waiting(let stage): return stage.name + " · " + stage.status
        case .guide: return activeMission?.name ?? activeQuest?.title ?? ui("Continue guide")
        case .trip(let trip):
            if let id = trip.remaining.first, let pin = data.marker(id) {
                return trip.goals[id].flatMap(data.item)?.title ?? data.item(of: pin.point)?.title ?? pin.point.displayTitle ?? pin.layer.name
            }
            return trip.progressText
        case .before(let task, _): return task.title
        case .story(let option): return option.mission.name
        case .activity(let target): return target.title
        case .checklist(let category): return category.name
        case .trophies: return ui("The way to platinum")
        case .complete: return ui("Everything on the list is done.")
        }
    }
}
