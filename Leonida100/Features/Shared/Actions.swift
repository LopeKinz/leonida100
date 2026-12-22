import SwiftUI

// Ticking from a screen: animated, and undoable for a few seconds.
extension ProgressStore {
    func play(_ data: GameData) -> Playthrough { Playthrough(data: data, profile: active) }

    func tick(_ mission: Mission, data: GameData) {
        ticking(mission.name, isDone: active.checked.contains(mission.id)) { toggle(mission, data: data) }
    }

    /// `spot`: the marker it was ticked at, for an entry with several.
    func tick(_ item: Item, at spot: CGPoint? = nil, data: GameData) {
        leaveTrail(item, at: spot, data: data)
        ticking(item.title, isDone: active.checked.contains(item.id), word: data.category(ofItem: item.id)?.isCollected == true ? "found" : "done") { toggle(item, data: data) }
    }

    func tick(_ missable: Missable, data: GameData) {
        ticking(missable.title, isDone: play(data).isDone(missable)) { toggle(missable, data: data) }
    }

    func tick(_ trophy: Trophy, data: GameData) {
        ticking(trophy.name, isDone: active.checked.contains(trophy.id)) { toggle(trophy.id) }
    }

    func tick(_ point: MapPoint, layer: MapLayerInfo, data: GameData) {
        if let item = data.item(of: point) { leaveTrail(item, at: CGPoint(x: point.x, y: point.y), data: data) }
        ticking(data.item(of: point)?.title ?? point.title ?? layer.name, isDone: play(data).isFound(point), word: "found") { toggle(point, layer: layer, data: data) }
    }

    /// Wherever it is ticked, on the map or in a list, the next one is looked for from here.
    private func leaveTrail(_ item: Item, at spot: CGPoint?, data: GameData) {
        if let category = data.category(ofItem: item.id) { CategoryTrail.shared.add(item.id, at: spot, in: category.id, player: activeID) }
    }

    private func ticking(_ name: String, isDone: Bool, word: String = "done", _ action: () -> Void) {
        withAnimation(.snappy(duration: 0.35)) {
            undoable(isDone ? "\(name) is open again" : "\(name) \(word)", action)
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
        parts.queryItems = [URLQueryItem(name: "template", value: "wrong_data.yml"), URLQueryItem(name: "title", value: "Wrong data: \(name)"),
                            URLQueryItem(name: "entry", value: "\(name) (\(id))")]
        return parts.url ?? URL(string: dataRepo)!
    }
}
