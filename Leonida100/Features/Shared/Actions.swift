import SwiftUI

// Ticking from a screen: animated, and undoable for a few seconds.
extension ProgressStore {
    func play(_ data: GameData) -> Playthrough { Playthrough(data: data, profile: active) }

    func tick(_ mission: Mission, data: GameData) {
        ticking(mission.name, isDone: active.checked.contains(mission.id), word: ui("done") + missed(by: [mission], data: data)) { toggle(mission, data: data) }
    }

    /// What these missions close counts as missed from now on, so the notice says so.
    func missed(by missions: [Mission], data: GameData) -> String {
        let play = play(data), lost = missions.filter { !play.isDone($0.id) }.flatMap { play.lost(byStarting: $0) }
        return lost.isEmpty ? "" : lost.count == 1 ? ui(", “%@” missed", lost[0].title) : ui(", %lld side tasks missed", lost.count)
    }

    /// `spot`: the marker it was ticked at, for an entry with several.
    func tick(_ item: Item, at spot: CGPoint? = nil, data: GameData) {
        leaveTrail(item, at: spot, data: data)
        ticking(item.title, isDone: active.checked.contains(item.id), isClosed: play(data).isClosed(item),
                word: data.category(ofItem: item.id)?.isCollected == true ? ui("found") : ui("done")) { toggle(item, data: data) }
    }

    func tick(_ missable: Missable, data: GameData) {
        ticking(missable.title, isDone: play(data).isDone(missable), isClosed: play(data).isClosed(missable)) { toggle(missable, data: data) }
    }

    // What can be missed has two buttons. `miss` marks it. `press` does what `Outcome.next` says.

    func miss(_ item: Item) { mark(item.title, [item.id], isMissed: true) }
    func press(_ item: Item, data: GameData) {
        let play = play(data)
        if play.outcome(item) == .missed && !play.isClosed(item) { mark(item.title, [item.id], isMissed: false) } else { tick(item, data: data) }
    }

    func miss(_ missable: Missable, data: GameData) { mark(missable.title, ids(missable, data), isMissed: true) }
    func press(_ missable: Missable, data: GameData) {
        let play = play(data)
        if play.outcome(missable) == .missed && !play.isClosed(missable) { mark(missable.title, ids(missable, data), isMissed: false) } else { tick(missable, data: data) }
    }

    func miss(_ deadline: Playthrough.Deadline, data: GameData) {
        switch deadline {
        case .missable(let missable): miss(missable, data: data)
        case .quest(let quest): miss(quest)
        }
    }

    func press(_ deadline: Playthrough.Deadline, data: GameData) {
        switch deadline {
        case .missable(let missable): press(missable, data: data)
        case .quest(let quest): press(quest, data: data)
        }
    }

    /// A step from the text of a mission, known only by its id.
    func miss(hint id: String) { mark(ui("Step"), [id], isMissed: true) }
    func press(hint id: String) {
        if active.missed.contains(id) { mark(ui("Step"), [id], isMissed: false) } else { ticking(ui("Step"), isDone: active.checked.contains(id)) { toggle(id) } }
    }

    private func ids(_ missable: Missable, _ data: GameData) -> [String] {
        let quests = play(data).quests(of: missable)
        return quests.isEmpty ? [missable.id] : quests.map(\.id)
    }

    private func mark(_ name: String, _ ids: [String], isMissed: Bool) {
        withAnimation(.snappy(duration: 0.35)) {
            undoable(isMissed ? ui("%@ marked as missed", name) : ui("%@ is open again", name)) { setMissed(ids, isMissed) }
        }
    }

    func tick(_ trophy: Trophy, data: GameData) {
        ticking(trophy.name, isDone: active.checked.contains(trophy.id)) { toggle(trophy.id) }
    }

    func tick(_ point: MapPoint, layer: MapLayerInfo, data: GameData) {
        if let item = data.item(of: point) { return tick(item, at: CGPoint(x: point.x, y: point.y), data: data) }
        ticking(point.title ?? layer.name, isDone: play(data).isFound(point), word: ui("found")) { toggle(point, layer: layer, data: data) }
    }

    /// Wherever it is ticked, on the map or in a list, the next one is looked for from here.
    private func leaveTrail(_ item: Item, at spot: CGPoint?, data: GameData) {
        if let category = data.category(ofItem: item.id) { CategoryTrail.shared.add(item.id, at: spot, in: category.id, player: activeID) }
    }

    /// `isClosed`: the game offers it no more, so without its tick it is missed.
    private func ticking(_ name: String, isDone: Bool, isClosed: Bool = false, word: String = ui("done"), _ action: () -> Void) {
        withAnimation(.snappy(duration: 0.35)) {
            undoable(!isDone ? "\(name) \(word)" : isClosed ? ui("%@ counts as missed", name) : ui("%@ is open again", name), action)
        }
    }
}

extension GameData {
    /// Where the map shows a mission: its start, else the named place around it.
    func mapFocus(_ mission: Mission) -> MapFocus? {
        guard map != nil else { return nil }
        return mission.location == nil ? area(of: mission).map(MapFocus.place) : .mission(mission.id)
    }

    /// The town or district of a mission as the map calls it. A whole city would be no help.
    private func area(of mission: Mission) -> String? {
        let names = mapPlaces.filter { $0.kind != "city" }.map(\.name)
        if let area = mission.area, names.contains(area) { return area }
        return names.filter(mission.region.contains).max { $0.count < $1.count }
    }
}

extension ChecklistCategory {
    /// Things you find or see are "Found"; quests, jobs, races and games are "Done".
    var isCollected: Bool {
        ["flamingos", "cards", "waink-loc", "underwater", "mags", "playlists", "styles", "kenton", "vehicles", "weapons", "animals"].contains(id)
    }
}

extension Playthrough.Deadline {
    var title: String {
        switch self {
        case .missable(let m): return m.title
        case .quest(let q): return q.title
        }
    }

    var route: Route {
        switch self {
        case .missable(let m): return .missable(m.id)
        case .quest(let q): return .item(q.id)
        }
    }
}

/// Pages on GitHub where players report mistakes and suggest features.
enum Feedback {
    static let appRepo = "https://github.com/LopeKinz/leonida100"
    static let dataRepo = "https://github.com/LopeKinz/leonida100-data"
    static let feature = URL(string: appRepo + "/issues/new?template=feature_request.yml")!
    static let missingData = URL(string: dataRepo + "/issues/new?template=missing_data.yml")!
    static let privacy = URL(string: appRepo + "/blob/main/PRIVACY.md")!

    /// Form for a mistake in one entry, already filled in with what it is about.
    static func wrongData(_ name: String, id: String) -> URL {
        var parts = URLComponents(string: dataRepo + "/issues/new")!
        parts.queryItems = [URLQueryItem(name: "template", value: "wrong_data.yml"), URLQueryItem(name: "title", value: ui("Wrong data: %@", name)),
                            URLQueryItem(name: "entry", value: "\(name) (\(id))")]
        return parts.url ?? URL(string: dataRepo)!
    }
}
