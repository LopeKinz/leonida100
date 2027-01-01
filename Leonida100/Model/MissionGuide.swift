import Foundation

struct MissionGuide {
    let name: String
    let codes: [String]
    let facts: [String]
    let linked: [GameData.PlacedMarker]
    let start: MapSpot?
    let nearby: [Group]

    struct Group: Identifiable {
        let id: String
        let markers: [GameData.PlacedMarker]
    }

    init?(_ play: Playthrough) {
        let data = play.data
        if let m = play.activeMission {
            name = m.name
            codes = m.guideCodes ?? []
            facts = m.trivia ?? []
            linked = (m.guidePoints ?? []).compactMap(data.marker)
            start = m.location
        } else if let quest = play.activeQuest {
            name = quest.title
            codes = quest.guideCodes ?? []
            facts = quest.trivia ?? []
            linked = (quest.guidePoints ?? []).compactMap(data.marker)
            start = data.markers(of: quest).first.map { MapSpot(x: $0.point.x, y: $0.point.y, label: quest.location ?? quest.title) }
        } else { return nil }

        // Proximity to the starting pin alone never makes something part of the mission.
        guard let origin = start, play.canRoam else { nearby = []; return }
        let explicit = Set(linked.compactMap { $0.point.id })
        var groups: [String: [GameData.PlacedMarker]] = [:]
        for layer in data.map?.layers ?? [] {
            let group: String
            if layer.key == MapLayerInfo.safes || layer.key == "keypad_doors" { group = "Safes & doors" }
            else if layer.group == "easter_eggs" { group = "Easter eggs" }
            else if layer.group == "exploration" || layer.key.hasPrefix("native_cards_") { group = "Loot & finds" }
            else { continue }
            for point in data.points[layer.key] ?? [] {
                guard hypot(point.x - origin.x, point.y - origin.y) * MapDistance.metres <= 300,
                      let id = point.id, !explicit.contains(id), play.outcome(at: point) == .open else { continue }
                if let item = data.item(of: point), !play.isReachable(item) { continue }
                groups[group, default: []].append(.init(layer: layer, point: point))
            }
        }
        nearby = ["Safes & doors", "Easter eggs", "Loot & finds"].compactMap { title in
            guard let pins = groups[title] else { return nil }
            return Group(id: title, markers: pins.sorted {
                StoryRoute.distance(origin.point, $0.position) < StoryRoute.distance(origin.point, $1.position)
            })
        }
    }
}
