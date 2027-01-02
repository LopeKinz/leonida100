import Foundation

extension Playthrough {
    var canRoam: Bool {
        guard chapter > 0 else { return false }
        for part in data.chapters {
            guard let resume = data.mission(part.freeRoamReturnsAfter), !isDone(resume.id), chapter <= resume.chapter,
                  let gate = data.missions(in: part.number).first(where: endsChapter) else { continue }
            if isDone(gate.id) || chapter > gate.chapter { return false }
        }
        return true
    }

    /// Triggered by calls, choices or time of day. The app cannot read a console clock.
    var timelyJobs: [Item] {
        guard canRoam else { return [] }
        return data.items(in: "optional").filter { $0.timing != nil && isAvailable($0) }
            .sorted { (lastChance($0)?.number ?? .max, $0.id) < (lastChance($1)?.number ?? .max, $1.id) }
    }

    /// Compare parallel story paths without advancing the player's save.
    var missionOptions: [ChapterPlan.Option] {
        nextMissions.map { mission in
            var future = profile
            future.checked.insert(mission.id)
            let after = Playthrough(data: data, profile: future)
            let opens = data.itemsUnlocked(by: mission).filter { item in
                guard let category = data.category(ofItem: item.id) else { return false }
                return !isComplete(category) && !recommendable(item) && after.recommendable(item)
            }
            let lost = lost(byStarting: mission).filter { !$0.isDuringMission }
            return ChapterPlan.Option(mission: mission, lost: lost.count, opens: opens.count)
        }.sorted { ($0.lost, -$0.opens, $0.mission.number) < ($1.lost, -$1.opens, $1.mission.number) }
    }

    enum NextStep {
        case guide
        case trip(ChapterTrip)
        case before(Deadline, Mission)
        case story(ChapterPlan.Option)
        case checklist(ChecklistCategory)
        case trophies
        case complete
    }

    /// Home and Ask follow the same order. A scheduled deadline alone does not mean
    /// the task is playable yet, especially in a chain of optional jobs.
    var nextStep: NextStep {
        if activeMission != nil || activeQuest != nil { return .guide }
        if canRoam, !profile.tripIDs.isEmpty {
            let trip = ChapterTrip(play: self)
            if !trip.remaining.isEmpty { return .trip(trip) }
        }
        if let option = missionOptions.first {
            if canRoam, option.lost > 0 {
                let closing = Set(lost(byStarting: option.mission).map(\.id))
                if let task = deadlines.first(where: { !$0.isDuringMission && closing.contains($0.id) }) {
                    return .before(task, option.mission)
                }
            }
            return .story(option)
        }
        if !isFinished {
            let open = openActivities + (openSideQuests.isEmpty ? [] : [data.category("optional")].compactMap { $0 })
            if let category = open.filter({ !isComplete($0) }).max(by: { fraction($0) < fraction($1) })
                ?? data.checklist.categories.first(where: { !isComplete($0) }) {
                return .checklist(category)
            }
        }
        return earnedTrophies < data.trophies.trophies.count ? .trophies : .complete
    }
}

/// A short circuit around one mission, open quest or chapter base. Distances are straight lines.
struct ChapterPlan {
    struct Option: Identifiable {
        let mission: Mission
        let lost: Int
        let opens: Int
        var id: String { mission.id }
        var explanation: String {
            switch (lost, opens) {
            case (0, 0): return ui("No open deadline is linked to this mission.")
            case (0, 1): return ui("Unlocks one more activity without closing any open tasks.")
            case (1, 0): return ui("Check one open task before starting.")
            case (0, let n): return ui("Opens %lld entries without closing any open tasks.", n)
            case (let n, 0): return ui("Check %lld open tasks before starting.", n)
            default: return ui("Check first · %lld. Newly available · %lld.", lost, opens)
            }
        }
    }

    enum Focus: String, CaseIterable {
        case mixed = "All stops"
        case checklist = "100% only"
        case codes = "Safe codes"
        case saved = "Saved places"
        case secrets = "Easter eggs"
    }

    struct Stop: Identifiable {
        let id: String
        let marker: GameData.PlacedMarker
        let item: Item?
        let deadline: Mission?
        var title: String { item?.title ?? marker.point.displayTitle ?? marker.layer.name }
    }

    let starts: [MapSpot]
    let start: MapSpot?
    let stops: [Stop]

    var distance: Double {
        guard let start else { return 0 }
        let positions = [start.point] + stops.map(\.marker.position)
        return zip(positions, positions.dropFirst()).reduce(0.0) { $0 + StoryRoute.distance($1.0, $1.1) } * MapDistance.metres
    }

    init(play: Playthrough, from chosen: MapSpot? = nil, focus: Focus = .mixed, radius: Double = 750, limit: Int = 12) {
        let data = play.data
        guard play.canRoam else { starts = []; start = nil; stops = []; return }
        var origins = play.nextMissions.compactMap(\.location)
        if let base = data.chapter(play.chapter)?.place { origins.append(base) }
        let personal = play.personalPlaces
        for marker in personal.prefix(50) {
            origins.append(MapSpot(x: marker.point.x, y: marker.point.y, label: marker.point.displayTitle ?? marker.layer.name))
        }
        let standard = focus == .mixed || focus == .checklist
        let saved = Set(play.profile.savedPlaces)
        var candidates: [Stop] = []
        var left: [String: Int] = [:]
        for category in data.checklist.categories where category.id != "story" && !play.isComplete(category)
            && (category.unlockChapter ?? 1) <= play.chapter {
            let quests = category.id == "optional"
            if !quests && !standard { continue }
            left[category.id] = category.required - play.count(category)
            let items = quests ? data.items(in: category.id).filter(play.isAvailable) : CategoryLister(play: play, category: category).candidates
            for item in items {
                for marker in data.markers(of: item) {
                    let p = marker.point
                    guard let id = p.id, !play.isFound(p) else { continue }
                    // One home console per chapter, none at the motel.
                    if marker.layer.key == "ogm_safehouses", !Self.isHome(id, chapter: play.chapter) { continue }
                    if quests { origins.append(MapSpot(x: p.x, y: p.y, label: item.title)) }
                    if standard {
                        candidates.append(Stop(id: id, marker: marker, item: item, deadline: play.lastChance(item)))
                    }
                }
            }
        }
        if standard, let cards = data.category("cards"), !play.isComplete(cards) {
            // A card is a step towards its album. Never mark the album as done by visiting a single card.
            for layer in data.map?.layers ?? [] where layer.category == "cards" && layer.collectible {
                guard let album = data.album(layer), play.recommendable(album) else { continue }
                for p in data.points[layer.key] ?? [] where !play.isFound(p) {
                    if let id = p.id { candidates.append(Stop(id: id, marker: .init(layer: layer, point: p), item: nil, deadline: nil)) }
                }
            }
        }
        if focus == .saved {
            for pin in personal {
                guard let id = pin.point.id, play.outcome(at: pin.point) == .open else { continue }
                let item = data.item(of: pin.point)
                if let item, !play.isReachable(item) { continue }
                candidates.append(Stop(id: id, marker: pin, item: item, deadline: item.flatMap(play.lastChance)))
            }
        }
        if focus == .secrets {
            for layer in data.map?.layers ?? [] where layer.group == "easter_eggs" {
                for p in data.points[layer.key] ?? [] where play.outcome(at: p) == .open {
                    if let id = p.id { candidates.append(Stop(id: id, marker: .init(layer: layer, point: p), item: nil, deadline: nil)) }
                }
            }
        }
        if focus == .mixed || focus == .codes, let layer = data.layer(MapLayerInfo.safes) {
            for p in data.points[layer.key] ?? [] where !play.isFound(p) && (focus == .mixed || p.code != nil || p.id.flatMap { play.profile.safeCodes[$0] } != nil) {
                guard let id = p.id else { continue }
                candidates.append(Stop(id: id, marker: .init(layer: layer, point: p), item: nil, deadline: nil))
            }
        }
        var seen = Set<MapSpot>()
        starts = origins.filter { seen.insert($0).inserted }
        let range = radius / MapDistance.metres
        func nearby(_ origin: MapSpot) -> [Stop] {
            candidates.filter { StoryRoute.distance(origin.point, $0.marker.position) <= range }
        }
        // Prefer the earliest closing errand. Otherwise compare how many different places each start covers.
        let urgent = candidates.filter { $0.deadline != nil }.min { ($0.deadline?.number ?? .max) < ($1.deadline?.number ?? .max) }
        let suggested = urgent.map { MapSpot(x: $0.marker.point.x, y: $0.marker.point.y, label: $0.title) }
        let current = play.activeMission?.location ?? play.activeQuest.flatMap { quest in
            origins.first { $0.label == quest.title }
        }
        func coverage(_ spot: MapSpot) -> Int { Set(nearby(spot).map(\.id)).count }
        let preferred = focus == .saved ? nil : current
        let counts = starts.map { ($0, coverage($0)) }
        var best = suggested ?? counts.max { $0.1 < $1.1 }?.0
        if best.map(coverage) ?? 0 == 0, let fallback = candidates.first {
            best = MapSpot(x: fallback.marker.point.x, y: fallback.marker.point.y, label: fallback.title)
        }
        let origin = chosen ?? preferred ?? best
        start = origin
        guard let origin else { stops = []; return }
        var open = nearby(origin), here = origin.point, trip: [Stop] = []
        while trip.count < min(12, limit), !open.isEmpty {
            func rank(_ stop: Stop) -> (Int, Double, String) {
                let deadline = stop.deadline?.number ?? .max
                // Small detours for a bookmarked place are worthwhile. A deadline still wins.
                let distance = StoryRoute.distance(here, stop.marker.position) * MapDistance.metres
                let preference = saved.contains(stop.id) ? 80.0 : 0
                return (deadline, max(0, distance - preference), stop.id)
            }
            guard let next = open.min(by: { rank($0) < rank($1) }) else { break }
            // A shared venue is one visit. A second copy of the same item adds nothing.
            open.removeAll { $0.id == next.id || (next.item != nil && $0.item?.id == next.item?.id) }
            if standard, let item = next.item, let category = data.category(ofItem: item.id) {
                guard left[category.id, default: 0] > 0 || next.deadline != nil else { continue }
                for id in [category.id] + (category.countsTowards ?? []) { left[id, default: 0] -= item.amount ?? 1 }
            }
            trip.append(next)
            here = next.marker.position
        }
        let order = Self.visitOrder(from: origin.point, points: trip.map { $0.marker.position },
                                    deadlines: trip.map { $0.deadline?.number ?? .max })
        stops = order.map { trip[$0] }
    }

    /// Select stops by relevance first. Among those stops, minimize the entire open path,
    /// not just the next leg. A later deadline must never jump ahead of an earlier one.
    static func visitOrder(from start: CGPoint, points: [CGPoint], deadlines: [Int]) -> [Int] {
        let n = points.count
        guard (2...12).contains(n), n == deadlines.count else { return Array(points.indices) }
        let all = (1 << n) - 1
        let origins = points + [start]
        let distance = origins.map { source in points.map { StoryRoute.distance(source, $0) } }
        let before = deadlines.map { deadline in
            points.indices.reduce(0) { mask, i in deadlines[i] < deadline ? mask | (1 << i) : mask }
        }
        // State is the current pin and the set of unvisited pins. No return leg.
        var costs = [Double](repeating: .infinity, count: (n + 1) * (all + 1))
        var next = [Int](repeating: -1, count: costs.count)
        func cost(_ here: Int, _ left: Int) -> Double {
            guard left != 0 else { return 0 }
            let key = (here << n) | left
            if next[key] >= 0 { return costs[key] }
            var candidates = left
            while candidates != 0 {
                let i = candidates.trailingZeroBitCount
                candidates &= candidates - 1
                guard before[i] & left == 0 else { continue }
                let length = distance[here][i] + cost(i, left ^ (1 << i))
                if length < costs[key] {
                    costs[key] = length
                    next[key] = i
                }
            }
            return costs[key]
        }
        var here = n, left = all, order: [Int] = []
        guard cost(here, left).isFinite else { return Array(points.indices) }
        while left != 0 {
            here = next[(here << n) | left]
            order.append(here)
            left ^= 1 << here
        }
        return order
    }

    private static func isHome(_ id: String, chapter: Int) -> Bool {
        [1: "map-ogm-safehouse-001", 3: "map-ogm-safehouse-002", 4: "map-ogm-safehouse-005", 5: "map-ogm-safehouse-006"][chapter] == id
    }
}

/// An itinerary belongs to one profile and chapter. Out-of-date pins are ignored until the map knows them again.
struct ChapterTrip {
    let ids: [String]
    let remaining: [String]

    init(play: Playthrough) {
        let data = play.data
        ids = play.profile.tripIDs.filter { data.marker($0) != nil }
        remaining = ids.filter { id in
            guard let marker = data.marker(id), play.outcome(at: marker.point) == .open else { return false }
            if let item = data.item(of: marker.point) { return play.isReachable(item) }
            let hosted = data.items(at: marker.point)
            return hosted.isEmpty || hosted.contains(where: play.isReachable)
        }
    }

    var progressText: String {
        if remaining.isEmpty { return ui("Trip complete") }
        return remaining.count == 1 ? ui("One stop left") : ui("%lld of %lld stops left", remaining.count, ids.count)
    }

    /// Keep a completed stop's number stable, including when reading the map aloud.
    func positionText(of id: String) -> String? {
        guard let index = ids.firstIndex(of: id) else { return nil }
        return ui("Stop %lld of %lld", index + 1, ids.count)
    }

    func next(after id: String?) -> String? {
        guard let id, let index = ids.firstIndex(of: id) else { return remaining.first }
        return (Array(ids.dropFirst(index + 1)) + ids.prefix(index)).first { remaining.contains($0) }
    }
}
