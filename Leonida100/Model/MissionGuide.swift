import Foundation

struct MissionGuide {
    let name: String
    let codes: [String]
    let facts: [String]
    let linked: [GameData.PlacedMarker]
    let openLinked: [GameData.PlacedMarker]
    let openHints: [String]
    let checks: [Check]
    let start: MapSpot?
    let nearby: [Group]

    struct Check: Identifiable {
        let id: String
        let text: String
        let pin: String?
        let pickup: Missable?
        let outcome: Playthrough.Outcome
    }

    var pickup: Missable? {
        checks.first { $0.outcome == .open && $0.pickup != nil }?.pickup
    }

    /// Keep the guide's own order among one-shot pickups. Other links may be optional.
    var focus: GameData.PlacedMarker? {
        openLinked.first { pin in checks.contains { $0.pin == pin.point.id } } ?? openLinked.first
    }

    struct Group: Identifiable {
        let id: String
        let markers: [GameData.PlacedMarker]
    }

    init?(_ play: Playthrough) {
        let data = play.data
        let stage = play.activeStage
        let partPins = stage?.part?.guidePoints ?? []
        if let m = play.activeMission {
            name = m.name
            codes = m.guideCodes ?? []
            facts = stage?.part?.trivia ?? m.trivia ?? []
            let shared = stage?.usesMissionStart == false ? [] : m.guidePoints ?? []
            linked = (partPins + shared.filter { !partPins.contains($0) }).compactMap(data.marker)
            checks = play.guideChecks(m)
            openHints = (m.missables ?? []).filter { play.outcome(ofHint: m.hintID($0)) == .open }.map { data.text($0) }
            start = stage?.usesMissionStart == false ? nil : m.location
        } else if let quest = play.activeQuest {
            name = quest.title
            codes = quest.guideCodes ?? []
            facts = stage?.part?.trivia ?? quest.trivia ?? []
            linked = (partPins + (quest.guidePoints ?? []).filter { !partPins.contains($0) }).compactMap(data.marker)
            checks = []
            openHints = []
            start = data.markers(of: quest).first.map { MapSpot(x: $0.point.x, y: $0.point.y, label: quest.location ?? quest.title) }
        } else { return nil }
        openLinked = linked.filter { marker in
            if let item = data.item(of: marker.point),
               marker.layer.group == "exploration" || data.category(ofItem: item.id)?.id == "optional" {
                return play.isReachable(item) && play.outcome(at: marker.point) == .open
            }
            // The player can have finished a robbery or a venue's challenges before
            // a quest sends them there. That does not complete this visit.
            return !play.canCheckGuidePin(marker) || play.outcome(at: marker.point) == .open
        }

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
                      let id = point.id, !explicit.contains(id), play.outcome(at: point) == .open,
                      data.missionPickup(at: id) == nil, data.hintByPin[id] == nil else { continue }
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

extension Playthrough {
    func isGuideLocationOnly(_ point: MapPoint, focus: MapFocus?) -> Bool {
        guard case .guide = focus, let id = point.id, let pin = data.marker(id) else { return false }
        return !canCheckGuidePin(pin)
    }

    /// Buying something at a quest location must never count as robbing the store.
    func canCheckGuidePin(_ marker: GameData.PlacedMarker) -> Bool {
        let point = marker.point
        guard data.items(at: point).isEmpty else { return false }
        guard let item = data.item(of: point) else { return true }
        return marker.layer.group == "exploration" && (isDone(item.id) || isReachable(item))
    }

    func guideChecks(_ mission: Mission) -> [MissionGuide.Check] {
        var checks: [MissionGuide.Check] = []
        for task in endings(with: mission) where task.isDuringMission {
            guard case .missable(let warning) = task else { continue }
            checks.append(.init(id: task.id, text: warning.trigger ?? warning.title, pin: warning.missionPickup,
                                pickup: warning, outcome: outcome(task)))
        }
        for reminder in mission.finishReminders ?? [] where mission.missables?.contains(reminder.hint) == true {
            let id = mission.hintID(reminder.hint)
            let pin = reminder.pin.flatMap { data.hintByPin[$0] == id ? $0 : nil }
            checks.append(.init(id: id, text: data.text(reminder.hint), pin: pin, pickup: nil, outcome: outcome(ofHint: id)))
        }
        let links = mission.guidePoints ?? []
        func order(_ check: MissionGuide.Check) -> Int { check.pin.flatMap { links.firstIndex(of: $0) } ?? .max }
        return checks.sorted { order($0) < order($1) }
    }
}
