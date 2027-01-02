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
            // Some goals, such as selling marked bills, have only a counter.
            let counters = data.checklist.categories.filter {
                $0.unlockedBy == mission.id && !isComplete($0) && data.items(in: $0.id).isEmpty
            }
            let lost = lost(byStarting: mission).filter { !$0.isDuringMission }
            let examples = Array((counters.map(\.name) + opens.prefix(2).map(\.title)).prefix(2))
            return ChapterPlan.Option(mission: mission, lost: lost.count, opens: opens.count + counters.count, examples: examples)
        }.sorted { ($0.lost, -$0.opens, $0.mission.number) < ($1.lost, -$1.opens, $1.mission.number) }
    }

    enum NextStep {
        case guide
        case waiting(MissionStage)
        case trip(ChapterTrip)
        case before(Deadline, Mission)
        case story(ChapterPlan.Option)
        case activity(ActivitySuggestion)
        case checklist(ChecklistCategory)
        case trophies
        case complete
    }

    /// Home and Ask follow the same order. A scheduled deadline alone does not mean
    /// the task is playable yet, especially in a chain of optional jobs.
    var nextStep: NextStep {
        if activeMission != nil || activeQuest != nil { return .guide }
        var destination: String?
        if canRoam, !profile.tripIDs.isEmpty {
            let trip = ChapterTrip(play: self)
            if !trip.remaining.isEmpty { return .trip(trip) }
            destination = trip.destination?.id
        }
        let options = missionOptions
        let chosen = destination.flatMap { id in options.first { $0.id == id } }
        if let option = chosen ?? options.first {
            if canRoam, option.lost > 0 {
                let closing = Set(lost(byStarting: option.mission).map(\.id))
                if let task = deadlines.first(where: { !$0.isDuringMission && closing.contains($0.id) }) {
                    if let wait = waitingMissions.first(where: { $0.id == task.id }) { return .waiting(wait) }
                    return .before(task, option.mission)
                }
            }
            if chosen == nil, let target = suggestedActivity { return .activity(target) }
            return .story(option)
        }
        if let target = suggestedActivity { return .activity(target) }
        if let pending = waitingMissions.first { return .waiting(pending) }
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

/// A trip around a starting place or on the way to an available mission. Distances are straight lines.
struct ChapterPlan {
    struct Option: Identifiable {
        let mission: Mission
        let lost: Int
        let opens: Int
        let examples: [String]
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
    let destinations: [Mission]
    let destination: Mission?
    let stops: [Stop]
    /// Only shared pins need an explicit goal. A shooting range can host several challenges.
    let goals: [String: String]

    var distance: Double {
        guard let start else { return 0 }
        var positions = [start.point] + stops.map(\.marker.position)
        if let end = destination?.location { positions.append(end.point) }
        return zip(positions, positions.dropFirst()).reduce(0.0) { $0 + StoryRoute.distance($1.0, $1.1) } * MapDistance.metres
    }

    var detour: Double? {
        guard let start, let end = destination?.location else { return nil }
        return max(0, distance - StoryRoute.distance(start.point, end.point) * MapDistance.metres)
    }

    /// With a destination the radius setting caps the extra length of the entire itinerary.
    init(play: Playthrough, from chosen: MapSpot? = nil, focus: Focus = .mixed,
         radius: Double = 750, limit: Int = 12, missionID: String? = nil) {
        let data = play.data
        guard play.canRoam else { starts = []; start = nil; destinations = []; destination = nil; stops = []; goals = [:]; return }
        destinations = play.nextMissions.filter(play.hasTripDestination)
        let mission = destinations.first { $0.id == missionID }
        destination = mission
        let end = mission?.location?.point, base = data.chapter(play.chapter)?.place
        let recent = play.lastFind.map { pin in
            MapSpot(x: pin.point.x, y: pin.point.y, label: ui("Last find · %@", pin.point.displayTitle ?? pin.layer.name))
        }
        var origins = destinations.compactMap(\.location)
        if let recent { origins.insert(recent, at: 0) }
        if let base { origins.append(base) }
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
                    // Some hunting spots and race tracks also occur in another checklist.
                    // A marker with its own item must always tick that same item.
                    if let owner = data.item(of: p), owner.id != item.id { continue }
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
        func addPin(_ pin: GameData.PlacedMarker) {
            guard let id = pin.point.id, play.outcome(at: pin.point) == .open,
                  data.missionPickup(at: id) == nil, data.hintByPin[id] == nil else { return }
            if pin.layer.key == "ogm_safehouses", !Self.isHome(id, chapter: play.chapter) { return }
            if pin.layer.category == "cards", let set = data.album(pin.layer), !play.isReachable(set) { return }
            let hosted = data.items(at: pin.point)
            let goals = data.item(of: pin.point).map { [$0] } ?? hosted
            if goals.isEmpty {
                candidates.append(Stop(id: id, marker: pin, item: nil, deadline: nil))
            }
            for item in goals where play.isReachable(item) {
                guard (data.category(ofItem: item.id)?.unlockChapter ?? 1) <= play.chapter else { continue }
                candidates.append(Stop(id: id, marker: pin, item: item, deadline: play.lastChance(item)))
            }
        }
        if focus == .saved { personal.forEach(addPin) }
        if focus == .secrets {
            for layer in data.map?.layers ?? [] where layer.group == "easter_eggs" {
                for p in data.points[layer.key] ?? [] { addPin(.init(layer: layer, point: p)) }
            }
        }
        if focus == .mixed || focus == .codes, let layer = data.layer(MapLayerInfo.safes) {
            for p in data.points[layer.key] ?? [] where focus == .mixed || p.code != nil || p.id.flatMap({ play.profile.safeCodes[$0] }) != nil {
                addPin(.init(layer: layer, point: p))
            }
        }
        var seen = Set<MapSpot>()
        starts = origins.filter { seen.insert($0).inserted }
        let range = max(0, radius) / MapDistance.metres
        func priority(_ stop: Stop) -> (Int, Int) {
            guard let deadline = stop.deadline else { return (.max, 0) }
            let number = deadline.id == mission?.id ? 0 : deadline.number
            return (number, stop.item.map { Playthrough.Deadline.quest($0).priority } ?? 0)
        }
        let current = play.activeMission.flatMap { play.hasTripDestination($0) ? $0.location : nil } ?? play.activeQuest.flatMap { quest in
            origins.first { $0.label == quest.title }
        }
        func nearby(_ origin: MapSpot) -> [Stop] {
            if let end {
                let maximum = StoryRoute.distance(origin.point, end) + range
                return candidates.filter {
                    StoryRoute.distance(origin.point, $0.marker.position) + StoryRoute.distance($0.marker.position, end) <= maximum
                }
            }
            return candidates.filter { StoryRoute.distance(origin.point, $0.marker.position) <= range }
        }
        let origin: MapSpot?
        if let chosen { origin = chosen }
        else if let end {
            // Some bases are also mission starts. Use a nearby named place in that case.
            func distinct(_ spot: MapSpot) -> Bool { StoryRoute.distance(spot.point, end) * MapDistance.metres >= 50 }
            let districts = data.mapPlaces.filter { $0.kind == "district" || $0.kind == "town" }
                .map { MapSpot(x: $0.x, y: $0.y, label: $0.name) }
            origin = [recent, current, base].compactMap { $0 }.first(where: distinct)
                ?? districts.filter(distinct).min { StoryRoute.distance($0.point, end) < StoryRoute.distance($1.point, end) }
                ?? starts.filter(distinct).min { StoryRoute.distance($0.point, end) < StoryRoute.distance($1.point, end) }
        } else if let current, focus != .saved { origin = current }
        else if let urgent = candidates.filter({ $0.deadline != nil }).min(by: { priority($0) < priority($1) }) {
            origin = MapSpot(x: urgent.marker.point.x, y: urgent.marker.point.y, label: urgent.title)
        } else {
            // Do not copy every full stop and its item/mission record for every candidate start.
            let sites = candidates.map { ($0.id, $0.marker.position) }
            let counts = starts.map { spot in
                var ids = Set<String>()
                for (id, point) in sites where StoryRoute.distance(spot.point, point) <= range { ids.insert(id) }
                return (spot, ids.count)
            }
            let best = counts.max { $0.1 < $1.1 }
            if best?.1 ?? 0 == 0, let fallback = candidates.first {
                origin = MapSpot(x: fallback.marker.point.x, y: fallback.marker.point.y, label: fallback.title)
            } else { origin = best?.0 }
        }
        start = origin
        guard let origin else { stops = []; goals = [:]; return }
        var open = nearby(origin)
        var trip: [Stop] = [], albums = Set<String>(), budget = range
        while trip.count < min(12, limit), !open.isEmpty {
            // All candidates for this insertion share the same route.
            let positions = [origin.point] + trip.map(\.marker.position) + [end].compactMap { $0 }
            let deadlines = trip.map(priority)
            let legs = zip(positions, positions.dropFirst()).map { StoryRoute.distance($0.0, $0.1) }
            var best: (stop: Stop, slot: Int, extra: Double, rank: (Int, Int, Double, String))?
            for stop in open {
                if standard, stop.deadline == nil, let item = stop.item, let category = data.category(ofItem: item.id),
                   left[category.id, default: 0] <= 0 { continue }
                if standard, stop.marker.layer.category == "cards", !albums.contains(stop.marker.layer.key),
                   albums.count >= left["cards", default: 0] { continue }
                let point = stop.marker.position, due = priority(stop)
                var slot = trip.count, extra = StoryRoute.distance(trip.last?.marker.position ?? origin.point, point)
                if end != nil {
                    // Insert anywhere between equal deadlines. A stop along the way may add almost
                    // no distance even if it is far from both the start and the last chosen stop.
                    extra = .infinity
                    for index in 0...trip.count {
                        if index > 0 && deadlines[index - 1] > due { continue }
                        if index < trip.count && deadlines[index] < due { continue }
                        let a = positions[index]
                        let b = positions[index + 1]
                        let cost = StoryRoute.distance(a, point) + StoryRoute.distance(point, b) - legs[index]
                        if cost < extra { extra = max(0, cost); slot = index }
                    }
                    guard extra <= budget else { continue }
                }
                let preference = saved.contains(stop.id) ? 80.0 : 0
                let rank = (due.0, due.1, max(0, extra * MapDistance.metres - preference), stop.id)
                if best == nil || rank < best!.rank { best = (stop, slot, extra, rank) }
            }
            guard let best else { break }
            let next = best.stop
            // A shared venue is one visit. A second copy of the same item adds nothing.
            open.removeAll { $0.id == next.id || (next.item != nil && $0.item?.id == next.item?.id) }
            if standard, let item = next.item, let category = data.category(ofItem: item.id) {
                for id in [category.id] + (category.countsTowards ?? []) { left[id, default: 0] -= item.amount ?? 1 }
            }
            if next.marker.layer.category == "cards" { albums.insert(next.marker.layer.key) }
            trip.insert(next, at: best.slot)
            budget -= best.extra
        }
        let priorities = trip.map(priority)
        let deadlines = priorities.map { value in priorities.filter { $0 < value }.count }
        let order = Self.visitOrder(from: origin.point, points: trip.map { $0.marker.position },
                                    deadlines: deadlines, destination: end)
        stops = order.map { trip[$0] }
        goals = Dictionary(uniqueKeysWithValues: trip.compactMap { stop in
            guard let item = stop.item, !data.items(at: stop.marker.point).isEmpty else { return nil }
            return (stop.id, item.id)
        })
    }

    /// Minimize the path through the selected stops, including the final leg when present.
    static func visitOrder(from start: CGPoint, points: [CGPoint], deadlines: [Int], destination: CGPoint? = nil) -> [Int] {
        let n = points.count
        guard (2...12).contains(n), n == deadlines.count else { return Array(points.indices) }
        let all = (1 << n) - 1
        let origins = points + [start]
        let distance = origins.map { source in points.map { StoryRoute.distance(source, $0) } }
        let before = deadlines.map { deadline in
            points.indices.reduce(0) { mask, i in deadlines[i] < deadline ? mask | (1 << i) : mask }
        }
        // State is the current pin and the set of unvisited pins.
        var costs = [Double](repeating: .infinity, count: (n + 1) * (all + 1))
        var next = [Int](repeating: -1, count: costs.count)
        func cost(_ here: Int, _ left: Int) -> Double {
            guard left != 0 else { return destination.map { StoryRoute.distance(origins[here], $0) } ?? 0 }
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

    static func isHome(_ id: String, chapter: Int) -> Bool {
        [1: "map-ogm-safehouse-001", 3: "map-ogm-safehouse-002", 4: "map-ogm-safehouse-005", 5: "map-ogm-safehouse-006"][chapter] == id
    }
}

/// An itinerary belongs to one profile and chapter. Out-of-date pins are ignored until the map knows them again.
struct ChapterTrip {
    let ids: [String]
    let remaining: [String]
    let destination: Mission?
    let goals: [String: String]

    init(play: Playthrough) {
        let data = play.data
        let pins = play.profile.tripIDs.filter { data.marker($0) != nil }
        ids = pins
        if let id = play.profile.tripMissionID, !pins.isEmpty, play.canRoam {
            destination = play.nextMissions.first { $0.id == id && play.hasTripDestination($0) }
        } else { destination = nil }
        let targets = play.profile.tripGoals.filter { id, goal in
            guard pins.contains(id), let marker = data.marker(id) else { return false }
            return data.items(at: marker.point).contains { $0.id == goal }
        }
        goals = targets
        remaining = pins.filter { id in
            guard let marker = data.marker(id), play.outcome(at: marker.point) == .open else { return false }
            if let goal = targets[id].flatMap(data.item) { return play.isReachable(goal) }
            if let item = data.item(of: marker.point) { return play.isReachable(item) }
            if marker.layer.category == "cards", let album = data.album(marker.layer) { return play.isReachable(album) }
            let hosted = data.items(at: marker.point)
            return hosted.isEmpty || hosted.contains(where: play.isReachable)
        }
    }

    func matches(_ ids: [String], missionID: String?, goals: [String: String]) -> Bool {
        remaining == ids && destination?.id == missionID && ids.allSatisfy { self.goals[$0] == goals[$0] }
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
