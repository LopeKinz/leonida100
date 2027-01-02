import SwiftUI

// Ticking from a screen: animated, and undoable for a few seconds.
extension ProgressStore {
    func play(_ data: GameData) -> Playthrough { Playthrough(data: data, profile: active) }

    func tick(_ mission: Mission, data: GameData, pathID: String? = nil) {
        ticking(mission.name, isDone: active.checked.contains(mission.id), word: ui("done") + missed(by: [mission], data: data)) { toggle(mission, data: data, pathID: pathID) }
    }

    /// What these missions close counts as missed from now on, so the notice says so.
    func missed(by missions: [Mission], data: GameData) -> String {
        let lost = play(data).lost(byCompleting: missions)
        return lost.isEmpty ? "" : lost.count == 1 ? ui(", “%@” missed", lost[0].title) : ui(", %lld side tasks missed", lost.count)
    }

    /// `spot`: the marker it was ticked at, for an entry with several.
    func tick(_ item: Item, at spot: CGPoint? = nil, data: GameData) {
        leaveTrail(item, at: spot, data: data)
        ticking(item.title, isDone: active.checked.contains(item.id), isClosed: play(data).isClosed(item),
                word: data.category(ofItem: item.id)?.isCollected == true ? ui("found") : ui("done")) { toggle(item, at: spot, data: data) }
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
        ticking(point.displayTitle ?? layer.name, isDone: play(data).isFound(point), word: ui("found")) { toggle(point, layer: layer, data: data) }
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

extension ChecklistCategory {
    /// Things you find or see are "Found"; quests, jobs, races and games are "Done".
    var isCollected: Bool {
        ["flamingos", "cards", "waink-loc", "underwater", "mags", "playlists", "styles", "kenton", "vehicles", "weapons", "animals"].contains(id)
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
