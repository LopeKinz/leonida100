import Foundation

enum CategoryFilter: Hashable { case open, done, missed, all }

/// One line of a category's list: a checklist entry, or a mission in the story category.
struct CategoryEntry: Identifiable {
    enum Kind {
        case item(Item)
        case mission(Mission)
    }

    let kind: Kind
    let group: String

    var id: String {
        switch kind {
        case .item(let item): return item.id
        case .mission(let mission): return mission.id
        }
    }

    func matches(_ query: String) -> Bool {
        let texts: [String?]
        switch kind {
        case .item(let item): texts = [item.title, item.region, item.location, item.group, item.kind]
        case .mission(let mission): texts = [mission.name, mission.region, mission.area, mission.giver]
        }
        return texts.contains { $0?.localizedStandardContains(query) == true }
    }
}

struct CategoryEntryGroup: Identifiable {
    let name: String?
    let entries: [CategoryEntry]
    var id: String { name ?? "" }
}

/// Which entries of a category are shown, in which order.
struct CategoryLister {
    let play: Playthrough
    let category: ChecklistCategory

    private var data: GameData { play.data }

    /// A search looks through everything, whatever the filter says.
    func groups(filter: CategoryFilter, query: String) -> [CategoryEntryGroup] {
        let all = category.id == "story"
            ? data.missions.map { CategoryEntry(kind: .mission($0), group: data.chapter($0.chapter)?.label ?? ui("Elsewhere")) }
            : data.items(in: category.id).map { CategoryEntry(kind: .item($0), group: $0.group ?? area($0) ?? ui("Elsewhere")) }
        let shown = all.filter { query.isEmpty ? filter == .all || self.filter(of: $0) == filter : $0.matches(query) }
        var names: [String] = []
        for entry in shown where !names.contains(entry.group) { names.append(entry.group) }
        let byName = Dictionary(grouping: shown, by: \.group)
        return names.map { CategoryEntryGroup(name: names.count > 1 ? $0 : nil, entries: byName[$0] ?? []) }
    }

    /// The filter besides "All" that shows an entry.
    private func filter(of entry: CategoryEntry) -> CategoryFilter {
        switch entry.kind {
        case .mission(let mission): return play.isDone(mission.id) ? .done : .open
        case .item(let item): return filter(of: item)
        }
    }

    func filter(of item: Item) -> CategoryFilter {
        switch play.outcome(item) {
        case .open: return .open
        case .done: return .done
        case .missed: return .missed
        }
    }

    /// Only as many open entries as the checklist still needs: what is reachable now by the shortest
    /// way from one to the next, then what opens later.
    func fastest(from here: CGPoint?) -> [CategoryEntryGroup] {
        var missing = category.required - play.count(category)
        guard missing > 0 else { return [] }
        let open = needed.filter { play.outcome($0) == .open }
        let ready = canVisit ? open.filter(play.recommendable) : []
        func take(_ items: [Item]) -> [CategoryEntry] {
            var entries = [CategoryEntry]()
            for item in items.filter({ $0.amount == 0 }) + items.filter({ $0.amount != 0 }) {
                guard missing > 0 else { break }
                missing -= item.amount ?? 1
                entries.append(CategoryEntry(kind: .item(item), group: ""))
            }
            return entries
        }
        let now = take(route(ready, from: here))
        var groups = now.isEmpty ? [] : [CategoryEntryGroup(name: nil, entries: now)]
        if missing > 0, ready.count < open.count {
            let ids = Set(ready.map(\.id))
            let later = open.filter { !ids.contains($0.id) }.sorted { ($0.chapter ?? 0) < ($1.chapter ?? 0) }
            groups.append(CategoryEntryGroup(name: ui("Unlock or check first"), entries: take(later)))
        }
        return groups
    }

    /// Open entries with a marker that can be done now, in list order.
    var candidates: [Item] {
        guard canVisit else { return [] }
        return nextEntries.filter { play.recommendable($0) && !spots($0).isEmpty }
    }

    /// Entries that count 0 matter only where nothing is spare: there they are steps that come before
    /// the one that counts (three posters before the fourth). Elsewhere they are extras.
    var needed: [Item] {
        let items = data.items(in: category.id)
        guard category.spare == 0 else { return items.filter { $0.amount != 0 } }
        guard items.contains(where: { $0.amount == 0 }) else { return items }
        // A player can import the counted poster without having ticked the first three.
        let complete = Set(items.filter { $0.amount != 0 && play.isDone($0.id) }.compactMap(\.group))
        return items.filter { $0.amount != 0 || !complete.contains($0.group ?? "") }
    }

    /// An unfinished poster series never prevents the other radio playlist from being available.
    var nextEntries: [Item] {
        let items = needed
        guard category.spare == 0 else { return items }
        let pending = Set(items.filter { $0.amount == 0 && !play.isDone($0.id) }.compactMap(\.group))
        guard !pending.isEmpty else { return items }
        return items.filter { $0.amount == 0 || !pending.contains($0.group ?? "") }
    }

    private var canVisit: Bool {
        play.canRoam && (category.unlockChapter ?? 1) <= play.chapter && play.categoryGate(category) == nil
    }

    /// A normal tick keeps its row in place. A new prerequisite or a saved shop can change the order.
    var pendingIDs: Set<String> {
        let visit = canVisit
        return Set(needed.lazy.filter { !play.isDone($0.id) && (!visit || !play.recommendable($0)) }.map(\.id))
    }

    var canAdvance: Bool { !play.isComplete(category) && blocker == nil }

    /// What to do when the chapter alone would make this category look ready.
    var blocker: (text: String, route: Route?)? {
        guard category.id != "story", !play.isComplete(category) else { return nil }
        guard play.canRoam else {
            return (ui("Finish this story sequence to get back to free roam."), play.nextMissions.first.map { .mission($0.id) })
        }
        if let n = category.unlockChapter, n > play.chapter, let part = data.chapter(n) {
            return (ui("Opens in %@", part.shortLabel), nil)
        }
        if let gate = play.categoryGate(category) { return unlock(gate) }
        let entries = needed
        guard !entries.isEmpty, !entries.contains(where: play.recommendable) else { return nil }
        if let next = entries.first(where: { play.outcome($0) == .open }) {
            return requirement(next) ?? (category.unlockNote, nil)
        }
        // The last eight bank jobs can come from the vault list.
        if let feeder = data.checklist.categories.first(where: { $0.countsTowards?.contains(category.id) == true && !play.isComplete($0) }) {
            if data.items(in: feeder.id).contains(where: play.recommendable) { return nil }
            return (ui("Continue with “%@”.", feeder.name), .category(feeder.id))
        }
        return (ui("Compare your total with the in-game counter."), nil)
    }

    private func unlock(_ gate: Mission) -> (String, Route?) {
        (ui("Opens after mission %lld", gate.number) + " · " + gate.name, .mission(gate.id))
    }

    private func requirement(_ item: Item) -> (text: String, route: Route?)? {
        if let gate = data.mission(item.unlockedBy), gate.chapter >= play.chapter, !play.isDone(gate.id) {
            return unlock(gate)
        }
        if let number = item.chapter, number > play.chapter, let chapter = data.chapter(number) {
            return (ui("Opens in %@", chapter.shortLabel), nil)
        }
        if let event = play.requiredInvitation(for: item), !play.isDone(event) {
            return (ui("Complete first · %@", event.title), .missable(event.id))
        }
        if let part = item.prerequisites.compactMap(data.item).first(where: { !play.isDone($0.id) }) {
            return (ui("Complete first · %@", part.title), .item(part.id))
        }
        if !play.recommendable(item) {
            return (item.requiresDiscovery == true ? ui("Check this place in the game first.") : item.chapterNote ?? ui("Not open yet"), nil)
        }
        return nil
    }

    /// The candidate closest to where the last one was found, its closest marker and the way there in metres; without a last one the first.
    func nearest(of items: [Item], to here: CGPoint?) -> (item: Item, marker: GameData.PlacedMarker?, metres: Double?)? {
        guard let here else { return items.first.map { ($0, play.chapterMarkers(of: $0).first, nil) } }
        var best: (item: Item, marker: GameData.PlacedMarker?, metres: Double?)?, shortest = Double.infinity
        for item in items {
            for marker in play.chapterMarkers(of: item) {
                let way = distance(marker.position, here)
                if way < shortest { shortest = way; best = (item, marker, way * MapDistance.metres) }
            }
        }
        return best
    }

    /// What a small map shows of an entry: all of a few places, of many the one closest to the last find.
    func preview(_ item: Item, from here: CGPoint?) -> [CGPoint] {
        let all = spots(item)
        guard all.count > 4, let here, let best = all.min(by: { distance($0, here) < distance($1, here) }) else { return all }
        return [best]
    }

    func spots(_ item: Item) -> [CGPoint] { play.chapterMarkers(of: item).map(\.position) }

    private func route(_ items: [Item], from start: CGPoint?) -> [Item] {
        let all = items.map { (item: $0, spots: spots($0)) }
        var open = all.filter { !$0.spots.isEmpty }
        var here = start ?? open.first?.spots.first ?? .zero
        var result: [Item] = []
        while !open.isEmpty {
            var best = (index: 0, spot: here, way: Double.infinity)
            for (i, stop) in open.enumerated() {
                for spot in stop.spots {
                    let way = distance(spot, here)
                    if way < best.way { best = (i, spot, way) }
                }
            }
            result.append(open.remove(at: best.index).item)
            here = best.spot
        }
        return result + all.filter(\.spots.isEmpty).map(\.item)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(Double(a.x - b.x), Double(a.y - b.y)) }

    /// "Featherstone Islands, Lummox County" belongs to Lummox County.
    private func area(_ item: Item) -> String? { item.region?.components(separatedBy: ", ").last }

    /// Second line of a row when the place alone does not say enough.
    func detail(_ item: Item) -> String? {
        if !play.isDone(item.id) {
            if play.isPast(item), let mission = play.lastChance(item) { return ui("Gone after “%@”", mission.name) }
            if let part = play.missedPart(before: item) { return ui("“%@” was missed", part.title) }
            if play.isGone(item) { return ui("Missed") }
            if let step = requirement(item) {
                return [item.region, step.text].compactMap { $0 }.joined(separator: " · ")
            }
        }
        return item.region == nil ? item.kind ?? item.goal ?? item.location : nil
    }
}
