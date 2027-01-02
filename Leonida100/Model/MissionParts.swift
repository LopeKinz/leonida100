import Foundation

/// Only a player can confirm an in-game call or time change. Never use the phone's clock.
enum MissionPause: String, Codable, Sendable, CaseIterable {
    case event, call, text, time, marker, other

    var title: String {
        switch self {
        case .event: return ui("Waiting for the next part")
        case .call: return ui("Waiting for a call")
        case .text: return ui("Waiting for a message")
        case .time: return ui("Waiting for time to pass in the game")
        case .marker: return ui("Waiting for a map marker")
        case .other: return ui("Another mission comes first")
        }
    }

    var symbol: String {
        switch self {
        case .event: return "pause.circle"
        case .call: return "phone"
        case .text: return "message"
        case .time: return "clock"
        case .marker: return "mappin"
        case .other: return "flag"
        }
    }
}

/// A bookmark is separate from completed IDs. Completing a part cannot move counters,
/// open a later chapter, claim a collectible or close a deadline.
struct MissionStageSave: Codable, Equatable, Sendable {
    let index: Int
    let partID: String?
    var wait: MissionPause?
    let pathID: String?

    init(index: Int, partID: String? = nil, wait: MissionPause? = nil, pathID: String? = nil) {
        self.index = index
        self.partID = partID
        self.wait = wait
        self.pathID = pathID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let index = try c.decode(Int.self, forKey: .index)
        let partID = try c.decodeIfPresent(String.self, forKey: .partID)
        guard (0...98).contains(index), (partID?.utf8.count ?? 0) <= 120 else {
            throw DecodingError.dataCorruptedError(forKey: .index, in: c, debugDescription: "Invalid mission part")
        }
        let raw = try c.decodeIfPresent(String.self, forKey: .wait)
        let path = try? c.decode(String.self, forKey: .pathID)
        self.init(index: index, partID: partID, wait: raw.map { MissionPause(rawValue: $0) ?? .event },
                  pathID: (path?.utf8.count ?? 0) <= 120 ? path : nil)
    }
}

/// A malformed bookmark in an edited backup must not discard the rest of the save.
struct ImportedMissionStage: Decodable {
    let value: MissionStageSave?
    init(from decoder: Decoder) throws { value = try? MissionStageSave(from: decoder) }
}

struct MissionStage: Identifiable {
    let id: String
    let name: String
    let route: Route
    let parts: [MissionPart]
    let offset: Int
    let optionalCount: Int
    let index: Int
    let pause: MissionPause?
    let blockedBy: [Mission]
    let baseTrigger: String
    let baseWait: String?
    let pathID: String?

    var part: MissionPart? { parts.indices.contains(index) ? parts[index] : nil }
    var path: MissionPart.Path? { part?.paths?.first { $0.id == pathID } }
    var hasParts: Bool { !parts.isEmpty || index > 0 }
    var hasNext: Bool { index + 1 < parts.count }
    var number: Int { offset + index + 1 }
    var total: Int? { parts.isEmpty ? nil : offset + parts.count + optionalCount }
    var isWaiting: Bool { pause != nil || !blockedBy.isEmpty }
    var isOptional: Bool { offset > 0 }
    var usesMissionStart: Bool { !isWaiting && (part?.usesMissionStart ?? (index == 0 || !parts.isEmpty)) }
    var partLabel: String {
        if let total { return ui("Part %lld of %lld", number, total) }
        return ui("Part %lld", number)
    }
    var status: String {
        let label = isOptional ? partLabel + " · " + ui("Optional") : partLabel
        if isWaiting { return ui("Paused") + (hasParts ? " · " + label : "") }
        return label
    }
    var instruction: String {
        if let part { return path?.trigger ?? part.trigger }
        if index > 0 { return ui("Follow the next objective in the game's story list.") }
        return baseTrigger
    }
    var condition: String? {
        var lines: [String] = []
        if !blockedBy.isEmpty {
            lines.append(ui("Complete first · %@", blockedBy.map(\.name).joined(separator: ", ")))
        }
        if let pause, pause != .event { lines.append(pause.title) }
        let hint = path == nil ? part?.wait ?? (parts.isEmpty && index == 0 ? baseWait : nil) : path?.wait
        if let hint {
            lines.append(hint)
        } else if lines.isEmpty, let pause { lines.append(pause.title) }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
    var summary: String {
        [hasParts || isWaiting ? status : nil, part?.title, isWaiting ? condition : nil, instruction]
            .compactMap { $0 }.joined(separator: "\n")
    }

    func bookmark(at index: Int, pause: MissionPause?, pathID: String? = nil) -> MissionStageSave {
        MissionStageSave(index: index, partID: parts.indices.contains(index) ? parts[index].id : nil, wait: pause,
                         pathID: pathID ?? (index == self.index ? self.pathID : nil))
    }
}

extension Playthrough {
    func stage(for id: String) -> MissionStage? {
        let mission = data.mission(id)
        let job = mission == nil ? data.item(id) : nil
        guard mission != nil || job?.parts?.isEmpty == false else { return nil }
        let parent = job.flatMap { data.mission($0.unlockedBy) }
        let offset = parent?.continuation == id ? parent?.parts?.count ?? 0 : 0
        let optionalCount = mission?.continuation.flatMap(data.item)?.parts?.count ?? 0
        let parts = mission?.parts ?? job?.parts ?? []
        let saved = isDone(id) ? nil : profile.missionStages[id]
        let index: Int
        if parts.isEmpty { index = saved?.index ?? 0 }
        else if let key = saved?.partID { index = parts.firstIndex { $0.id == key } ?? 0 }
        else { index = min(saved?.index ?? 0, parts.count - 1) }
        let required: [Mission]
        if let mission {
            // Some preparation is playable before the requirements for the actual finale.
            // Older clients still see the full prerequisites on the parent mission.
            if index + 1 < parts.count, let early = parts[index].requires {
                required = early.compactMap(data.mission)
            } else {
                required = prerequisites(of: mission)
            }
        } else {
            required = (parts[index].requires ?? []).compactMap(data.mission)
        }
        let blocked = required.filter { requirement in
            if let mission { return !meets(requirement, for: mission) }
            return !hasPassed(requirement)
        }
        return MissionStage(id: id, name: mission?.name ?? job?.title ?? "", route: mission == nil ? .item(id) : .mission(id),
                            parts: parts, offset: offset, optionalCount: optionalCount, index: index, pause: saved?.wait,
                            blockedBy: blocked, baseTrigger: mission?.trigger ?? job?.trigger ?? "",
                            baseWait: mission?.wait ?? job?.timing, pathID: saved?.pathID)
    }

    var activeStage: MissionStage? {
        (activeMission?.id ?? activeQuest?.id).flatMap(stage(for:))
    }

    func whileWaiting(_ stage: MissionStage) -> Item? {
        guard stage.isWaiting, let id = stage.part?.waitingActivity, id != stage.id,
              !profile.later.contains(id), let job = data.item(id), isAvailable(job) else { return nil }
        return job
    }

    func hasTripDestination(_ mission: Mission) -> Bool {
        guard mission.location != nil else { return false }
        if mission.parts == nil && profile.missionStages[mission.id] == nil { return true }
        return stage(for: mission.id)?.usesMissionStart == true
    }

    /// The player may confirm a call, but cannot bypass another incomplete mission.
    func canStartPart(_ mission: Mission) -> Bool {
        guard !isDone(mission.id), mission.chapter >= chapter else { return false }
        if mission.parts == nil { return isReady(mission) }
        return stage(for: mission.id)?.blockedBy.isEmpty == true
    }

    func canResume(_ id: String) -> Bool {
        if let m = data.mission(id) { return canStartPart(m) }
        guard let job = data.item(id), job.parts != nil, isUnlocked(job) else { return false }
        return stage(for: id)?.blockedBy.isEmpty == true
    }

    var waitingMissions: [MissionStage] {
        profile.missionStages.keys.sorted().compactMap { id -> MissionStage? in
            guard !isDone(id), !profile.missed.contains(id), let stage = stage(for: id), stage.isWaiting else { return nil }
            if let m = data.mission(id) {
                guard m.chapter == chapter, canStartPart(m) || (stage.index > 0 && m.parts?.first?.requires != nil) else { return nil }
            } else if let item = data.item(id), !isUnlocked(item) { return nil }
            return stage
        }
    }

    /// Early preparation is an extra route, not a way to jump to the end of a chapter.
    var preparations: [Mission] {
        data.missions(in: chapter).filter {
            $0.parts?.first?.requires != nil && !isReady($0) && canStartPart($0)
                && profile.missionStages[$0.id]?.wait == nil && profile.activeMissionID != $0.id
        }
    }

    func pathToStart(_ mission: Mission, partIndex: Int? = nil) -> [Mission] {
        if let parts = mission.parts, let index = partIndex ?? stage(for: mission.id)?.index,
           parts.indices.contains(index), index + 1 < parts.count, let requires = parts[index].requires {
            let ids = Set(requires.compactMap(data.mission).flatMap { path(to: $0) }.map(\.id))
            return data.missions.filter { ids.contains($0.id) }
        }
        return path(to: mission).filter { $0.id != mission.id }
    }
}
