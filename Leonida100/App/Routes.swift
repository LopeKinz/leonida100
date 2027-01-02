import Foundation

enum AppTab: String, Codable, CaseIterable { case now, map, progress, story, search }

enum ChapterList: String, Codable {
    case deadlines, missions, activities
}

/// Every screen that can be pushed. Ids only, so a path survives data updates and relaunches.
enum Route: Hashable, Codable {
    case mission(String)
    case category(String)
    case item(String)
    case missable(String)
    case trophy(String)
    /// The way to the platinum trophy, step by step.
    case roadmap
    case chapterPlan
    case chapterList(ChapterList)
    case planFrom(String)
    case missionGuide
    case codeBook(String)
    case glitches
    case glitch(String)
    case flowchart(chapter: Int)
}

/// What the Map tab shows instead of the player's own layers.
enum MapFocus: Hashable, Codable {
    case category(String)
    case item(String)
    case mission(String)
    case missable(String)
    /// A name on the map; the player's own layers stay.
    case place(String)
    /// Exact pins from the guide or search, independent of the player's saved tour.
    case stops([String], selected: String?)
    case guide([String], selected: String?)
    case trip([String], selected: String?)
    case tripPreview([String], selected: String?, missionID: String? = nil, goals: [String: String] = [:])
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

extension Playthrough.Deadline {
    func mapFocus(_ data: GameData) -> MapFocus? {
        switch self {
        case .missable(let warning):
            if warning.location != nil { return .missable(warning.id) }
            if let pin = warning.missionPickup, data.marker(pin) != nil { return .stops([pin], selected: pin) }
            return nil
        case .quest(let quest): return data.markers(of: quest).isEmpty ? nil : .item(quest.id)
        }
    }

    var route: Route {
        switch self {
        case .missable(let m): return .missable(m.id)
        case .quest(let q): return .item(q.id)
        }
    }
}

extension Playthrough {
    enum Destination: Equatable {
        case map(MapFocus)
        case details(Route)
    }

    /// One tap from the free map. Do not invent a location if only written instructions exist.
    var nextDestination: Destination {
        switch nextStep {
        case .waiting(let stage): return .details(stage.route)
        case .guide:
            if let guide = MissionGuide(self) {
                if let pin = guide.focus?.point.id {
                    return .map(.guide(guide.openLinked.compactMap(\.point.id), selected: pin))
                }
                if !guide.linked.isEmpty { return .details(.missionGuide) }
            }
            if activeStage?.usesMissionStart == false { return .details(.missionGuide) }
            if let mission = activeMission, let focus = data.mapFocus(mission) { return .map(focus) }
            if let quest = activeQuest, !data.markers(of: quest).isEmpty { return .map(.item(quest.id)) }
            return .details(.missionGuide)
        case .trip(let trip):
            return .map(.trip(trip.ids, selected: trip.remaining.first))
        case .before(let task, _):
            return task.mapFocus(data).map(Destination.map) ?? .details(task.route)
        case .story(let option):
            if stage(for: option.id)?.usesMissionStart == false { return .details(.mission(option.id)) }
            return data.mapFocus(option.mission).map(Destination.map) ?? .details(.mission(option.id))
        case .activity(let target):
            return target.mapFocus.map(Destination.map) ?? .details(target.route)
        case .checklist(let category):
            let placed = data.items(in: category.id).contains { $0.points?.isEmpty == false }
                || data.map?.layers.contains { $0.category == category.id } == true
            return placed ? .map(.category(category.id)) : .details(.category(category.id))
        case .trophies, .complete: return .details(.roadmap)
        }
    }
}
