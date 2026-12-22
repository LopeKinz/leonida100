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
            ? data.missions.map { CategoryEntry(kind: .mission($0), group: data.chapter($0.chapter)?.label ?? "Elsewhere") }
            : data.items(in: category.id).map { CategoryEntry(kind: .item($0), group: $0.group ?? area($0) ?? "Elsewhere") }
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
        let open = needed.filter { !play.isDone($0.id) && !play.isGone($0) }
        let later = open.filter { !isReachable($0) }.enumerated()
            .sorted { ($0.element.chapter ?? 0, $0.offset) < ($1.element.chapter ?? 0, $1.offset) }.map(\.element)
        var missing = category.required - play.count(category)
        var entries: [CategoryEntry] = []
        let ordered = route(open.filter(isReachable), from: here) + later
        for item in ordered.filter({ $0.amount == 0 }) + ordered.filter({ $0.amount != 0 }) {
            guard missing > 0 else { break }
            missing -= item.amount ?? 1
            entries.append(CategoryEntry(kind: .item(item), group: ""))
        }
        return entries.isEmpty ? [] : [CategoryEntryGroup(name: nil, entries: entries)]
    }

    /// Open entries with a marker that can be done now, in list order.
    var candidates: [Item] {
        let ready = needed.filter { isReachable($0) && !spots($0).isEmpty }, steps = ready.filter { $0.amount == 0 }
        return steps.isEmpty ? ready : steps
    }

    /// Entries that count 0 matter only where nothing is spare: there they are steps that come before
    /// the one that counts (three posters before the fourth). Elsewhere they are extras.
    private var needed: [Item] {
        data.items(in: category.id).filter { category.spare == 0 || $0.amount != 0 }
    }

    /// The candidate closest to where the last one was found, its closest marker and the way there in metres; without a last one the first.
    func nearest(of items: [Item], to here: CGPoint?) -> (item: Item, marker: GameData.PlacedMarker?, metres: Double?)? {
        guard let here else { return items.first.map { ($0, data.markers(of: $0).first, nil) } }
        var best: (item: Item, marker: GameData.PlacedMarker?, metres: Double?)?, shortest = Double.infinity
        for item in items {
            for marker in data.markers(of: item) {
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

    func spots(_ item: Item) -> [CGPoint] { data.markers(of: item).map(\.position) }

    private func isReachable(_ item: Item) -> Bool {
        guard item.chapter == nil && item.unlockedBy == nil else { return play.isAvailable(item) }
        // Most collectibles do not say when they open: those are there from the start.
        return !play.isDone(item.id) && !play.isGone(item) && (item.after.map(play.isDone) ?? true)
    }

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
            if play.isPast(item), let mission = play.lastChance(item) { return "Gone after “\(mission.name)”" }
            if let part = play.missedPart(before: item) { return "“\(part.title)” was missed" }
            if play.isGone(item) { return "Missed" }
            if let number = item.chapter, number > play.chapter, let chapter = data.chapter(number) {
                return [item.region, "Opens in \(chapter.shortLabel)"].compactMap { $0 }.joined(separator: ". ")
            }
        }
        return item.region == nil ? item.kind ?? item.goal ?? item.location : nil
    }
}
