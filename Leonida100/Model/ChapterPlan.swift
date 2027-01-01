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
            return ChapterPlan.Option(mission: mission, lost: lost(byStarting: mission).count, opens: opens.count)
        }.sorted { ($0.lost, -$0.opens, $0.mission.number) < ($1.lost, -$1.opens, $1.mission.number) }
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
            case (0, let n): return ui("Opens %lld entries without closing any open tasks.", n)
            case (let n, 0): return ui("Check %lld open tasks before starting.", n)
            default: return ui("Check %lld open tasks first. Unlocks %lld entries.", lost, opens)
            }
        }
    }

    enum Focus: String, CaseIterable {
        case mixed = "All stops"
        case checklist = "100% only"
        case codes = "Safe codes"
    }

    struct Stop: Identifiable {
        let id: String
        let marker: GameData.PlacedMarker
        let item: Item?
        let deadline: Mission?
        var title: String { item?.title ?? marker.point.title ?? marker.layer.name }
    }

    let starts: [MapSpot]
    let start: MapSpot?
    let stops: [Stop]

    init(play: Playthrough, from chosen: MapSpot? = nil, focus: Focus = .mixed, radius: Double = 750) {
        let data = play.data
        guard play.canRoam else { starts = []; start = nil; stops = []; return }
        var origins = play.nextMissions.compactMap(\.location)
        if let base = data.chapter(play.chapter)?.place { origins.append(base) }
        var candidates: [Stop] = []
        var left: [String: Int] = [:]
        for category in data.checklist.categories where category.id != "story" && !play.isComplete(category)
            && (category.unlockChapter ?? 1) <= play.chapter {
            let quests = category.id == "optional"
            if !quests && focus == .codes { continue }
            left[category.id] = category.required - play.count(category)
            let items = quests ? data.items(in: category.id).filter(play.isAvailable) : CategoryLister(play: play, category: category).candidates
            for item in items {
                for marker in data.markers(of: item) {
                    let p = marker.point
                    guard let id = p.id, !play.isFound(p) else { continue }
                    // One home console per chapter, none at the motel.
                    if marker.layer.key == "ogm_safehouses", !Self.isHome(id, chapter: play.chapter) { continue }
                    if quests { origins.append(MapSpot(x: p.x, y: p.y, label: item.title)) }
                    if focus != .codes {
                        candidates.append(Stop(id: id, marker: marker, item: item, deadline: play.lastChance(item)))
                    }
                }
            }
        }
        if focus != .checklist, let layer = data.layer(MapLayerInfo.safes) {
            for p in data.points[layer.key] ?? [] where !play.isFound(p) && (focus == .mixed || p.code != nil) {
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
        let origin = chosen ?? current ?? suggested ?? starts.map { ($0, Set(nearby($0).map(\.id)).count) }.max { $0.1 < $1.1 }?.0
        start = origin
        guard let origin else { stops = []; return }
        var open = nearby(origin), here = origin.point, trip: [Stop] = []
        while trip.count < 12, !open.isEmpty {
            func rank(_ stop: Stop) -> (Int, Double) {
                (stop.deadline?.number ?? .max, StoryRoute.distance(here, stop.marker.position))
            }
            guard let next = open.min(by: { rank($0) < rank($1) }) else { break }
            // A shared venue is one visit. A second copy of the same item adds nothing.
            open.removeAll { $0.id == next.id || (next.item != nil && $0.item?.id == next.item?.id) }
            if let item = next.item, let category = data.category(ofItem: item.id) {
                guard left[category.id, default: 0] > 0 || next.deadline != nil else { continue }
                for id in [category.id] + (category.countsTowards ?? []) { left[id, default: 0] -= item.amount ?? 1 }
            }
            trip.append(next)
            here = next.marker.position
        }
        stops = trip
    }

    private static func isHome(_ id: String, chapter: Int) -> Bool {
        [1: "map-ogm-safehouse-001", 3: "map-ogm-safehouse-002", 4: "map-ogm-safehouse-005", 5: "map-ogm-safehouse-006"][chapter] == id
    }
}
