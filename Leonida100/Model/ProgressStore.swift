import Foundation
import Observation

enum GlitchMark: String, Codable, CaseIterable, Sendable {
    case saved, worked, failed

    var title: String {
        switch self {
        case .saved: return ui("Saved")
        case .worked: return ui("Worked for me")
        case .failed: return ui("Did not work for me")
        }
    }

    var symbol: String {
        switch self {
        case .saved: return "bookmark.fill"
        case .worked: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }
}

/// A new status in one entry must not make the rest of the backup unreadable.
private struct ImportedGlitchMark: Decodable {
    let value: GlitchMark?
    init(from decoder: Decoder) { value = try? GlitchMark(from: decoder) }
}

/// One playthrough: ticks (entries, missions, missables, trophies, map markers), category
/// counters and the chapter the player is in. Keyed by the stable ids in the data.
struct Profile: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var checked: Set<String> = []
    /// What the player says was missed. A tick wins over it, so nothing is in both.
    var missed: Set<String> = []
    var counts: [String: Int] = [:]
    var currentChapter = 0
    var activeMissionID: String?
    /// One bookmark per thread, even while the player follows a different guide.
    var missionStages: [String: MissionStageSave] = [:]
    var playGoal: PlayGoal = .story
    /// Optional suggestions put aside for this chapter. Deadlines still apply.
    var later: Set<String> = []
    /// Only a pin the player actually checked. Never inferred from a counter or the phone's GPS.
    var lastFindID: String?
    /// Personal combinations from this game only. Keep leading zeroes, including in backups.
    var safeCodes: [String: String] = [:]
    /// Personal test results stay separate from the game's completion counters.
    var glitchMarks: [String: GlitchMark] = [:]
    var savedPlaces: [String] = []
    /// A started trip keeps its order. It is not replaced when a recommendation changes.
    var tripIDs: [String] = []
    var tripMissionID: String?
    /// At a venue with many challenges only the one the player chose is part of the trip.
    var tripGoals: [String: String] = [:]
    var created = Date()

    init(name: String) { self.name = name }

    /// Every field but the name may be missing, so files from older and newer builds stay readable.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        checked = try c.decodeIfPresent(Set<String>.self, forKey: .checked) ?? []
        missed = (try c.decodeIfPresent(Set<String>.self, forKey: .missed) ?? []).subtracting(checked)
        // Files can be edited by hand: absurd numbers would overflow in the arithmetic later.
        counts = (try c.decodeIfPresent([String: Int].self, forKey: .counts) ?? [:]).mapValues { min(max($0, 0), 1_000_000_000) }
        currentChapter = max(0, try c.decodeIfPresent(Int.self, forKey: .currentChapter) ?? 0)
        activeMissionID = try c.decodeIfPresent(String.self, forKey: .activeMissionID)
        let stages = (try? c.decode([String: ImportedMissionStage].self, forKey: .missionStages)) ?? [:]
        missionStages = stages.compactMapValues(\.value)
        cleanStages()
        playGoal = try c.decodeIfPresent(String.self, forKey: .playGoal).flatMap(PlayGoal.init(rawValue:)) ?? .story
        later = try c.decodeIfPresent(Set<String>.self, forKey: .later) ?? []
        lastFindID = try c.decodeIfPresent(String.self, forKey: .lastFindID)
        safeCodes = (try c.decodeIfPresent([String: String].self, forKey: .safeCodes) ?? [:])
            .filter { $0.key.hasPrefix("map-") && Self.validCode($0.value) }
        let marks = (try? c.decode([String: ImportedGlitchMark].self, forKey: .glitchMarks)) ?? [:]
        glitchMarks = marks.filter { $0.key.hasPrefix("glitch-") }.compactMapValues(\.value)
        var seen = Set<String>()
        savedPlaces = (try c.decodeIfPresent([String].self, forKey: .savedPlaces) ?? [])
            .filter { $0.hasPrefix("map-") && seen.insert($0).inserted }
        seen = []
        let stops = try c.decodeIfPresent([String].self, forKey: .tripIDs) ?? []
        for id in stops where id.hasPrefix("map-") && seen.insert(id).inserted {
            tripIDs.append(id)
            if tripIDs.count == 12 { break }
        }
        if !tripIDs.isEmpty {
            tripMissionID = try c.decodeIfPresent(String.self, forKey: .tripMissionID)
            tripGoals = (try c.decodeIfPresent([String: String].self, forKey: .tripGoals) ?? [:])
                .filter { seen.contains($0.key) }
        }
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
    }

    mutating func cleanStages() {
        guard !missionStages.isEmpty else { return }
        missionStages = missionStages.filter { id, _ in
            guard id.utf8.count < 180, !checked.contains(id), !missed.contains(id) else { return false }
            if id.hasPrefix("optional-") { return id.count > 9 }
            let prefix = id.utf8.prefix(4)
            return prefix.count == 4 && prefix.first == 109 && prefix.last == 45 && prefix.dropFirst().prefix(2).allSatisfy { (48...57).contains($0) }
        }
    }

    mutating func resume(_ id: String, at part: MissionStageSave? = nil) {
        activeMissionID = id
        if let part { missionStages[id] = part }
        missionStages[id]?.wait = nil
        if let saved = missionStages[id], saved.index == 0 && saved.pathID == nil && saved.partID == nil { missionStages[id] = nil }
    }

    mutating func clearTrip() {
        tripIDs = []
        tripGoals = [:]
        tripMissionID = nil
    }

    mutating func leaveChapter() {
        clearTrip()
        later = []
        lastFindID = nil
    }

    mutating func recordFind(at pin: String?, isFound: Bool) {
        guard let pin else { return }
        if isFound { lastFindID = pin }
        else if lastFindID == pin { lastFindID = nil }
    }

    /// Only the generated name follows the interface language. The saved name is never rewritten.
    var displayName: String {
        guard let last = name.split(separator: " ").last, let n = Int(last),
              ["Playthrough \(n)", "Spieldurchlauf \(n)", "Spielstand \(n)"].contains(name) else { return name }
        return ui("Playthrough %lld", n)
    }

    static func validCode(_ code: String) -> Bool {
        (4...6).contains(code.utf8.count) && code.utf8.allSatisfy { (48...57).contains($0) }
    }
}

extension Playthrough {
    /// Preview and write use the same path. Never mark the current mission or parallel strands as complete.
    func projectedPosition(_ missions: [Mission], starting current: Mission?, part: MissionStageSave? = nil,
                           startingQuest: Item? = nil) -> Playthrough {
        guard let position = current?.chapter ?? startingQuest?.chapter ?? missions.map(\.chapter).max() else { return self }
        var copy = profile
        if let current { copy.resume(current.id, at: part) }
        else if let startingQuest, startingQuest.parts != nil { copy.resume(startingQuest.id, at: part) }
        copy.checked.formUnion(missions.lazy.map(\.id).filter { $0 != current?.id })
        // Starting Mia's parallel job proves only the visit, never both BuckMe payments.
        for gate in (missions + [current].compactMap { $0 }).compactMap(\.afterPart) {
            guard !copy.checked.contains(gate.mission), let parts = data.mission(gate.mission)?.parts,
                  let previous = parts.firstIndex(where: { $0.id == gate.part }), parts.indices.contains(previous + 1) else { continue }
            if let existing = copy.missionStages[gate.mission]?.partID, let index = parts.firstIndex(where: { $0.id == existing }),
               index > previous { continue }
            copy.missionStages[gate.mission] = MissionStageSave(index: previous + 1, partID: parts[previous + 1].id, wait: .event)
        }
        copy.cleanStages()
        copy.counts["story"] = data.missions.filter { copy.checked.contains($0.id) }.count
        let finished = Playthrough(data: data, profile: copy).isChapterDone(position)
        let advance = finished && data.chapter(position + 1) != nil
        copy.currentChapter = max(copy.currentChapter, advance ? position + 1 : position)
        if copy.currentChapter != chapter { copy.leaveChapter() }
        if let destination = copy.tripMissionID, copy.checked.contains(destination) { copy.tripMissionID = nil }
        if copy.activeMissionID != nil {
            let result = Playthrough(data: data, profile: copy)
            if result.activeMission == nil && result.activeQuest == nil { copy.activeMissionID = nil }
        }
        return Playthrough(data: data, profile: copy)
    }

    /// Old backups and updated prerequisites can leave a guide that no longer applies.
    var activeMission: Mission? {
        guard let mission = data.mission(profile.activeMissionID), profile.missionStages[mission.id]?.wait == nil,
              canStartPart(mission) else { return nil }
        return mission
    }

    var activeQuest: Item? {
        guard let id = profile.activeMissionID, data.category(ofItem: id)?.id == "optional",
              let quest = data.item(id), isAvailable(quest) else { return nil }
        return quest
    }
}

/// Everything the user owns, as written to Documents/progress.json and used for export/import.
struct ProgressFile: Codable, Sendable {
    static let currentVersion = 1
    // Several playthroughs with many saved map pins can exceed 5 MB. Apply the same
    // bounded size to startup, backups, exports and the result of a merge.
    static let byteLimit = 16_000_000
    var version = Self.currentVersion
    var activeID: UUID
    var profiles: [Profile]

    init(activeID: UUID, profiles: [Profile]) {
        self.activeID = activeID
        self.profiles = profiles
    }

    static func read(_ body: Data) throws -> ProgressFile {
        guard body.count <= byteLimit else { throw CocoaError(.fileReadTooLarge) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var file = try decoder.decode(ProgressFile.self, from: body)
        let ids = Set(file.profiles.map(\.id))
        guard (1...currentVersion).contains(file.version), let first = file.profiles.first,
              ids.count == file.profiles.count else { throw CocoaError(.fileReadCorruptFile) }
        if !ids.contains(file.activeID) { file.activeID = first.id }
        return file
    }

    func encoded(readable: Bool) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = readable ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let body = try encoder.encode(self)
        if body.count <= Self.byteLimit { return body }
        // Whitespace alone must never make a valid save impossible to back up.
        if readable { return try encoded(readable: false) }
        throw CocoaError(.fileReadTooLarge)
    }
}

/// All profiles, persisted as a JSON file in the app's Documents folder (visible in the
/// Files app, so it survives as a backup and can be copied between devices).
@MainActor @Observable
final class ProgressStore {
    private(set) var profiles: [Profile]
    private(set) var activeID: UUID
    /// Also changes for an in-place restore or reset, even when the profile's saved ID stays the same.
    private(set) var navigationID = UUID()
    private(set) var saveError: String?
    private(set) var backupError: String?
    /// Only a mission tick can complete a chapter. Importing or switching a profile cannot.
    private(set) var completedChapter: Int?
    /// Name of the copy when the progress file could not be read at launch.
    private(set) var rescuedFile: String?
    /// The state before the last tick, offered as "Undo" for a while.
    private(set) var undo: Undo?

    struct Undo: Identifiable {
        let id = UUID()
        let message: String
        fileprivate let before: Profile
    }

    @ObservationIgnored private let fileURL: URL
    /// The data that ticks were last matched with, for profiles that are imported later.
    @ObservationIgnored private var data: GameData?
    /// Encoding and writing happen here, in order, so a tick never waits for the disk.
    @ObservationIgnored private let disk = DispatchQueue(label: "progress.save", qos: .userInitiated)
    /// A write is on its way; changes made meanwhile go out together afterwards.
    @ObservationIgnored private var isWriting = false
    @ObservationIgnored private var isDirty = false
    @ObservationIgnored private var writeNumber = 0
    @ObservationIgnored private var keepOriginal = false

    nonisolated static var defaultURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("progress.json")
    }

    init(fileURL: URL = ProgressStore.defaultURL) {
        self.fileURL = fileURL
        do {
            let file = try Self.readBackup(fileURL)
            profiles = file.profiles
            activeID = file.activeID
            // First start of a version that makes backups: keep what the older one wrote.
            if !FileManager.default.fileExists(atPath: backupFolder.path) { backUp("before-update") }
        } catch {
            let first = Profile(name: ui("Playthrough 1"))
            profiles = [first]
            activeID = first.id
            // An oversized or temporarily inaccessible file may be a valid save. Never
            // move it aside, export an empty replacement or overwrite it on backgrounding.
            let code = (error as? CocoaError)?.code
            if code == .fileReadTooLarge || (FileManager.default.fileExists(atPath: fileURL.path) &&
                !(error is DecodingError) && code != .fileReadCorruptFile) {
                keepOriginal = true
                saveError = ui("The original save is protected. Check storage and reopen the app before continuing.")
                return
            }
            // A file that exists but cannot be read is kept aside instead of being overwritten.
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let name = fileURL.deletingPathExtension().lastPathComponent + ".unreadable-\(UUID().uuidString).json"
                do {
                    try FileManager.default.moveItem(at: fileURL, to: fileURL.deletingLastPathComponent().appendingPathComponent(name))
                    rescuedFile = name
                } catch {
                    // This includes temporarily inaccessible files. Never overwrite the original on flush.
                    keepOriginal = true
                    saveError = ui("The original save is protected. Check storage and reopen the app before continuing.")
                }
            }
            save()
        }
    }

    // MARK: - Active profile

    private var index: Int { profiles.firstIndex { $0.id == activeID } ?? 0 }
    var active: Profile { profiles[index] }

    /// Two phones can both have a "Playthrough 1". Keep the original file and IDs
    /// intact, distinguishing identical names in the UI and in the restore preview.
    private static func labels(_ profiles: [Profile]) -> [UUID: String] {
        let names = profiles.map { ($0.id, $0.displayName) }
        let groups = Dictionary(grouping: names, by: { $0.1.lowercased() })
        var result: [UUID: String] = [:]
        for group in groups.values {
            for (n, entry) in group.enumerated() {
                result[entry.0] = group.count == 1 ? entry.1 : "\(entry.1) · \(n + 1)/\(group.count)"
            }
        }
        return result
    }

    func displayName(for profile: Profile) -> String {
        guard profiles.count > 1 else { return profile.displayName }
        return Self.labels(profiles)[profile.id] ?? profile.displayName
    }

    var activeName: String { displayName(for: active) }

    var currentChapter: Int {
        get { active.currentChapter }
        set { if newValue >= 0, newValue != active.currentChapter { change { $0.currentChapter = newValue } } }
    }

    func setGoal(_ goal: PlayGoal) {
        guard active.playGoal != goal else { return }
        change { $0.playGoal = goal }
    }

    func suggestLater(_ id: String) {
        change { $0.later.insert(id) }
    }

    func restoreSuggestions() {
        change { $0.later.removeAll() }
    }

    func startTrip(_ ids: [String], data: GameData, missionID: String? = nil, goals: [String: String] = [:]) {
        let play = Playthrough(data: data, profile: active)
        guard play.canRoam else { return }
        var seen = Set<String>()
        let stops = Array(ids.filter { data.marker($0) != nil && seen.insert($0).inserted }.prefix(12))
        guard !stops.isEmpty else { return }
        let destination = missionID.flatMap { id in play.nextMissions.first { $0.id == id && play.hasTripDestination($0) } }
        change { profile in
            profile.tripIDs = stops
            profile.tripMissionID = destination?.id
            profile.tripGoals = goals.filter { id, goal in
                guard stops.contains(id), let pin = data.marker(id) else { return false }
                return data.items(at: pin.point).contains { $0.id == goal }
            }
        }
    }

    /// Skipping is not finding. The place remains available for another trip.
    func skipStop(_ id: String) {
        guard active.tripIDs.contains(id) else { return }
        change { profile in
            profile.tripIDs.removeAll { $0 == id }
            profile.tripGoals[id] = nil
            if profile.tripIDs.isEmpty { profile.clearTrip() }
        }
    }

    func endTrip() {
        guard !active.tripIDs.isEmpty else { return }
        change { $0.clearTrip() }
    }

    func toggleSavedPlace(_ markerID: String) {
        guard markerID.hasPrefix("map-") else { return }
        change { profile in
            if let i = profile.savedPlaces.firstIndex(of: markerID) { profile.savedPlaces.remove(at: i) }
            else { profile.savedPlaces.append(markerID) }
        }
    }

    func setSafeCode(_ code: String?, for id: String, data: GameData) {
        guard data.marker(id)?.layer.key == MapLayerInfo.safes,
              code.map(Profile.validCode) ?? true, active.safeCodes[id] != code else { return }
        change { $0.safeCodes[id] = code }
    }

    func setGlitchMark(_ mark: GlitchMark?, for id: String, data: GameData) {
        guard data.glitch(id) != nil, active.glitchMarks[id] != mark else { return }
        let message = mark == nil ? ui("Glitch mark removed") : mark == .saved ? ui("Glitch saved") : ui("Result saved")
        undoable(message) { change { $0.glitchMarks[id] = mark } }
    }

    func startMission(_ mission: Mission, data: GameData) { startMission(id: mission.id, data: data) }
    func startMission(_ quest: Item, data: GameData) {
        // Check before assigning the active ID. Old, already active quests can lack an invitation tick.
        guard Playthrough(data: data, profile: active).isUnlocked(quest) else { return }
        startMission(id: quest.id, data: data)
    }

    private func startMission(id: String, data: GameData) {
        guard active.activeMissionID != id || active.missionStages[id]?.wait != nil else { return }
        var candidate = active
        candidate.resume(id)
        let play = Playthrough(data: data, profile: candidate)
        guard play.activeMission != nil || play.activeQuest != nil else { return }
        self.data = data
        change { $0 = candidate }
    }

    /// Advance exactly one visible part. Duplicate taps from a stale screen are harmless.
    func advancePart(_ stage: MissionStage, data: GameData, pathID: String? = nil) {
        let play = Playthrough(data: data, profile: active)
        guard let current = play.activeStage, current.id == stage.id, current.index == stage.index, current.hasNext else { return }
        let next = current.index + 1
        let nextPart = current.parts[next]
        let path = nextPart.paths?.first { $0.id == pathID }
        guard pathID == nil || path != nil else { return }
        let wait = path == nil ? nextPart.wait : path?.wait
        saveStage(current, at: next, pause: wait == nil ? nil : .event, data: data, pathID: pathID)
    }

    /// Also works for an older save which already has the story tick but no record of the choice.
    func setPartPath(_ stage: MissionStage, pathID: String, data: GameData) {
        let play = Playthrough(data: data, profile: active)
        guard let current = play.stage(for: stage.id), current.index == stage.index, current.pathID != pathID,
              current.pathID == stage.pathID, play.canResume(stage.id),
              let path = current.part?.paths?.first(where: { $0.id == pathID }) else { return }
        let pause: MissionPause? = path.wait == nil ? nil : .event
        if active.activeMissionID == stage.id {
            saveStage(current, at: stage.index, pause: pause, data: data, pathID: pathID)
            return
        }
        undoable(ui("Part saved")) {
            change { $0.missionStages[stage.id] = current.bookmark(at: stage.index, pause: pause, pathID: pathID) }
        }
    }

    /// For an unlisted break the user can count a part without inventing a total.
    func pausePart(_ stage: MissionStage, afterPart: Bool, for reason: MissionPause, data: GameData) {
        let play = Playthrough(data: data, profile: active)
        guard let current = play.activeStage, current.id == stage.id, current.index == stage.index,
              !afterPart || (current.parts.isEmpty && current.index < 98) else { return }
        saveStage(current, at: current.index + (afterPart ? 1 : 0), pause: reason, data: data)
    }

    func selectPart(_ stage: MissionStage, index: Int, data: GameData) {
        let play = Playthrough(data: data, profile: active)
        guard let current = play.activeStage, current.id == stage.id, current.index == stage.index,
              current.parts.isEmpty ? (0...current.index).contains(index) : current.parts.indices.contains(index) else { return }
        var candidate = active
        candidate.resume(stage.id, at: current.bookmark(at: index, pause: nil))
        guard Playthrough(data: data, profile: candidate).canResume(stage.id) else { return }
        saveStage(current, at: index, pause: nil, data: data)
    }

    private func saveStage(_ stage: MissionStage, at index: Int, pause: MissionPause?, data: GameData, pathID: String? = nil) {
        self.data = data
        var candidate = active
        candidate.resume(stage.id, at: stage.bookmark(at: index, pause: nil, pathID: pathID))
        let blocked = !Playthrough(data: data, profile: candidate).canResume(stage.id)
        if pause != nil || blocked {
            candidate.missionStages[stage.id] = stage.bookmark(at: index, pause: pause, pathID: pathID)
            candidate.activeMissionID = nil
        }
        undoable(candidate.activeMissionID == nil ? ui("Mission paused") : ui("Part saved")) {
            change { $0 = candidate }
        }
    }

    func stopMission() {
        guard active.activeMissionID != nil else { return }
        change { $0.activeMissionID = nil }
    }

    func dismissChapterNotice() { completedChapter = nil }

    /// Undo restores the whole playthrough, so any other change withdraws the offer.
    private func change(_ edit: (inout Profile) -> Void) {
        completedChapter = nil
        let i = index
        let previousChapter = profiles[i].currentChapter
        edit(&profiles[i])
        profiles[i].cleanStages()
        if profiles[i].currentChapter != previousChapter { profiles[i].leaveChapter() }
        if let destination = profiles[i].tripMissionID, profiles[i].checked.contains(destination) {
            profiles[i].tripMissionID = nil
        }
        if !profiles[i].missed.isDisjoint(with: profiles[i].checked) { profiles[i].missed.subtract(profiles[i].checked) }
        if let id = profiles[i].activeMissionID {
            if profiles[i].checked.contains(id) || profiles[i].missed.contains(id) {
                profiles[i].activeMissionID = nil
            } else if let data {
                let play = Playthrough(data: data, profile: profiles[i])
                if play.activeMission == nil && play.activeQuest == nil { profiles[i].activeMissionID = nil }
            }
        }
        if undo != nil { undo = nil }
        save()
    }

    /// Ticks or unticks a plain id (missable, trophy, map marker) that has no counter.
    func toggle(_ id: String, pin: String? = nil) {
        change {
            $0.checked.formSymmetricDifference([id])
            $0.recordFind(at: pin, isFound: $0.checked.contains(id))
        }
    }

    /// Marks these as missed or takes that back. What is ticked stays done.
    func setMissed(_ ids: [String], _ isMissed: Bool) {
        change { if isMissed { $0.missed.formUnion(ids) } else { $0.missed.subtract(ids) } }
    }

    /// Ticks or unticks an entry that counts towards a category (and, say, a vault towards bank jobs).
    func toggle(_ id: String, in category: ChecklistCategory, amount: Int = 1, pin: String? = nil) {
        change { profile in
            let step = profile.checked.contains(id) ? -amount : amount
            profile.checked.formSymmetricDifference([id])
            profile.recordFind(at: pin, isFound: profile.checked.contains(id))
            if profile.checked.contains(id) { profile.later.remove(id) }
            for target in [category.id] + (category.countsTowards ?? []) {
                profile.counts[target] = max(0, (profile.counts[target] ?? 0) + step)
            }
        }
    }

    /// A data update can turn a map marker into a checklist entry: what was ticked on the map before is then a find of
    /// that entry. One copy of a magazine is enough, a court with several hoops needs all of them.
    func adoptMarkerTicks(_ data: GameData) {
        self.data = data
        let updated = reconciled(profiles, data: data)
        guard updated != profiles, backUp("before-new-map-data") else { return }
        profiles = updated
        undo = nil  // it would take the finds away again
        save()
    }

    /// Used for startup, data updates and the import preview. Never erase unknown IDs on a map update.
    private func reconciled(_ profiles: [Profile], data: GameData) -> [Profile] {
        let finds = profiles.map { profile in
            Dictionary(profile.checked.compactMap(data.entry(ofMarker:)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values
                .filter { ($0.amount ?? 1) < 2 || ($0.points ?? []).allSatisfy(profile.checked.contains) }
        }
        let lastChapter = data.chapters.map(\.number).max() ?? 0
        var profiles = profiles
        for (i, items) in finds.enumerated() {
            for (pin, hint) in data.hintByPin where profiles[i].checked.remove(pin) != nil {
                profiles[i].checked.insert(hint)
            }
            for (category, removed) in data.movedMarkers {
                let retired = removed.filter { profiles[i].checked.contains($0.id) }
                guard !retired.isEmpty else { continue }
                let actual = ticked(for: category, by: profiles[i], data: data)
                // A manual in-game counter can include unlisted locations. Preserve it.
                if profiles[i].counts[category] == actual + retired.count { profiles[i].counts[category] = actual }
                for old in retired {
                    profiles[i].checked.remove(old.id)
                    profiles[i].checked.insert(old.marker)
                }
            }
            for item in items {
                profiles[i].checked.subtract(item.points ?? [])
                profiles[i].checked.insert(item.id)
            }
            // These finds did not move a counter so far, but the player may have raised it by hand. So it is not added to,
            // it only has to reach what is ticked.
            profiles[i].missed.subtract(profiles[i].checked)
            profiles[i].cleanStages()
            profiles[i].currentChapter = min(lastChapter, profiles[i].currentChapter)
            let play = Playthrough(data: data, profile: profiles[i])
            if profiles[i].activeMissionID != nil, play.activeMission == nil, play.activeQuest == nil {
                profiles[i].activeMissionID = nil
            }
            if let story = data.category("story"), play.storyDone != play.count(story) { countMissions(of: &profiles[i], data: data) }
            let moved = Set(items.flatMap { item in data.category(ofItem: item.id).map { [$0.id] + ($0.countsTowards ?? []) } ?? [] })
            for category in data.checklist.categories where category.id != "story" &&
                (moved.contains(category.id) || profiles[i].counts[category.id] == nil) {
                let total = ticked(for: category.id, by: profiles[i], data: data)
                if total > play.count(category) { profiles[i].counts[category.id] = total }
            }
        }
        return profiles
    }

    /// What the ticked entries add up to for a category, with those of others that count for it as well.
    private func ticked(for target: String, by profile: Profile, data: GameData) -> Int {
        data.checklist.categories.filter { $0.id == target || $0.countsTowards?.contains(target) == true }
            .flatMap { data.items(in: $0.id) }.filter { profile.checked.contains($0.id) }.reduce(0) { $0 + ($1.amount ?? 1) }
    }

    func toggle(_ item: Item, at spot: CGPoint? = nil, data: GameData) {
        guard let category = data.category(ofItem: item.id) else { return toggle(item.id) }
        let pin = spot.flatMap { location in data.markers(of: item).first { $0.position == location }?.point.id }
        toggle(item.id, in: category, amount: item.amount ?? 1, pin: pin)
    }

    func toggle(_ mission: Mission, data: GameData, pathID: String? = nil) {
        let play = Playthrough(data: data, profile: active)
        let completing = !play.isDone(mission.id)
        if completing, play.deservesBackupSave(mission), !backUp("before-mission") { return }
        let finished = completing && mission.chapter >= currentChapter && play.finishesChapter(mission)
        change { profile in
            profile.checked.formSymmetricDifference([mission.id])
            if let id = mission.continuation, let quest = data.item(id), let first = quest.parts?.first,
               first.wait != nil, !profile.checked.contains(id), !profile.missed.contains(id) {
                if completing && profile.missionStages[id] == nil && !play.isPast(quest) {
                    let path = first.paths?.first { $0.id == pathID }
                    let wait = path == nil ? first.wait : path?.wait
                    profile.missionStages[id] = MissionStageSave(index: 0, partID: first.id, wait: wait == nil ? nil : .event, pathID: path?.id)
                    if wait == nil && (profile.activeMissionID == nil || profile.activeMissionID == mission.id) {
                        profile.activeMissionID = id
                    }
                } else if !completing && profile.missionStages[id]?.index == 0 {
                    profile.missionStages[id] = nil
                }
            }
            countMissions(of: &profile, data: data)
            if finished, let next = data.chapter(mission.chapter + 1) { profile.currentChapter = next.number }
        }
        if finished { completedChapter = mission.chapter }
    }

    /// The story counter is nothing but its ticks, so a number that went astray corrects itself.
    private func countMissions(of profile: inout Profile, data: GameData) {
        if let story = data.category("story") { profile.counts[story.id] = data.missions.filter { profile.checked.contains($0.id) }.count }
    }

    /// Missables that are side quests at the same time tick those.
    func toggle(_ missable: Missable, data: GameData) {
        if let pin = missable.missionPickup {
            // Older profiles can contain either tick. Clear both when reopening the pickup.
            change { profile in
                let keys = [missable.id, pin]
                if profile.checked.isDisjoint(with: keys) { profile.checked.formUnion(keys) }
                else { profile.checked.subtract(keys) }
                profile.recordFind(at: pin, isFound: profile.checked.contains(pin))
            }
            return
        }
        let quests = (missable.quests ?? []).compactMap(data.item)
        guard !quests.isEmpty else { return toggle(missable.id) }
        let target = !quests.allSatisfy { active.checked.contains($0.id) }
        for quest in quests where active.checked.contains(quest.id) != target { toggle(quest, data: data) }
    }

    /// A map marker shares the tick of the checklist entry it stands for. In a set (a card
    /// album) the entry follows once the last marker of its layer is found.
    func toggle(_ point: MapPoint, layer: MapLayerInfo, data: GameData) {
        if let id = point.id, let pickup = data.missionPickup(at: id) { return toggle(pickup, data: data) }
        if let id = point.id, let hint = data.hintByPin[id] { return toggle(hint, pin: id) }
        if let item = data.item(of: point) { return toggle(item, at: CGPoint(x: point.x, y: point.y), data: data) }
        // One that stands for several entries has no tick of its own.
        guard let id = point.id, data.items(at: point).isEmpty else { return }
        guard layer.collectible, let set = data.album(layer) else { return toggle(id, pin: id) }
        let members = (data.points[layer.key] ?? []).compactMap(\.id)
        // Only the last marker moves the entry: one ticked as a whole stays ticked.
        let wasComplete = members.allSatisfy(active.checked.contains)
        toggle(id, pin: id)
        let isComplete = members.allSatisfy(active.checked.contains)
        if isComplete != wasComplete, active.checked.contains(set.id) == wasComplete { toggle(set, data: data) }
    }

    func setCount(_ value: Int, for category: ChecklistCategory) {
        let old = active.counts[category.id] ?? 0
        // An imported total can exceed the current list. Stepping down starts from that value.
        let value = max(0, min(value, max(old, category.total ?? .max)))
        if value != old { change { $0.counts[category.id] = value } }
    }

    /// "I am here": ticks the given missions that are still open and moves to their chapter, or to
    /// the next one if that is finished with them.
    func catchUp(_ missions: [Mission], data: GameData, starting current: Mission? = nil, part: MissionStageSave? = nil,
                 startingQuest: Item? = nil) {
        let projected = Playthrough(data: data, profile: active).projectedPosition(missions, starting: current, part: part, startingQuest: startingQuest)
        if let current, projected.activeMission?.id != current.id { return }
        if let startingQuest, projected.activeQuest?.id != startingQuest.id { return }
        guard projected.profile != active, backUp("before-catch-up") else { return }
        self.data = data
        change { $0 = projected.profile }
    }

    func reset() {
        guard backUp("before-reset") else { return }
        navigationID = UUID()
        change { profile in
            profile.activeMissionID = nil
            profile.missionStages = [:]
            profile.safeCodes = [:]
            profile.glitchMarks = [:]
            profile.savedPlaces = []
            profile.playGoal = .story
            profile.leaveChapter()
            profile.checked = []
            profile.missed = []
            profile.counts = [:]
            profile.currentChapter = 0
        }
    }

    // MARK: - Undo

    /// Runs a change and offers to take it back.
    func undoable(_ message: String, _ action: () -> Void) {
        let before = active
        action()
        if before != active { undo = Undo(message: message, before: before) }
    }

    func undoLast() {
        guard let last = undo, let i = profiles.firstIndex(where: { $0.id == last.before.id }) else { return }
        profiles[i] = last.before
        undo = nil
        completedChapter = nil
        save()
    }

    func dismissUndo(_ id: UUID) {
        if undo?.id == id { undo = nil }
    }

    // MARK: - Profiles

    func select(_ id: UUID) {
        guard id != activeID, profiles.contains(where: { $0.id == id }) else { return }
        undo = nil
        completedChapter = nil
        activeID = id
        navigationID = UUID()
        save()
    }

    func addProfile(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = Profile(name: name.isEmpty ? nextName() : String(name.prefix(40)))
        undo = nil
        completedChapter = nil
        profiles.append(profile)
        activeID = profile.id
        navigationID = UUID()
        save()
    }

    /// Deleting a profile can leave a gap. Generated names must stay distinguishable
    /// across the old German, current German and English default names.
    private func nextName(copyOf original: String? = nil) -> String {
        let used = Set(profiles.map { $0.displayName.lowercased() })
        let base = original.map { String(ui("Copy of %@", String($0.prefix(30))).prefix(40)) }
        var index = 1
        while true {
            let candidate: String
            if let base {
                let suffix = index == 1 ? "" : " (\(index))"
                candidate = String(base.prefix(40 - suffix.count)) + suffix
            } else {
                candidate = ui("Playthrough %lld", index)
            }
            if !used.contains(candidate.lowercased()) { return candidate }
            index += 1
        }
    }

    func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let i = profiles.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        undo = nil
        profiles[i].name = String(name.prefix(40))
        save()
    }

    func delete(_ id: UUID) {
        guard profiles.count > 1, profiles.contains(where: { $0.id == id }), backUp("before-delete") else { return }
        undo = nil
        completedChapter = nil
        profiles.removeAll { $0.id == id }
        if activeID == id {
            activeID = profiles[0].id
            navigationID = UUID()
        }
        save()
    }

    // MARK: - Persistence

    private var file: ProgressFile { ProgressFile(activeID: activeID, profiles: profiles) }

    nonisolated private static func write(_ file: ProgressFile, to url: URL) -> String? {
        do {
            try file.encoded(readable: false).write(to: url, options: .atomic)
            return nil
        } catch { return ui("Could not save your progress: %@", error.localizedDescription) }
    }

    private func save() {
        guard !keepOriginal else { return }
        guard !isWriting else { isDirty = true; return }
        isWriting = true
        writeNumber += 1
        let file = file, url = fileURL, number = writeNumber
        disk.async { [weak self] in
            let message = Self.write(file, to: url)
            Task { @MainActor [weak self] in self?.didWrite(number, error: message) }
        }
    }

    private func didWrite(_ number: Int, error: String?) {
        guard number == writeNumber else { return }
        isWriting = false
        if saveError != error { saveError = error }
        if isDirty { isDirty = false; save() }
    }

    /// The last synchronous write supersedes any queued completion message.
    func flush() {
        guard !keepOriginal else { return }
        writeNumber += 1
        let file = file, url = fileURL
        saveError = disk.sync { Self.write(file, to: url) }
        isWriting = false
        isDirty = false
    }

    // MARK: - Backups

    struct Backup: Identifiable, Sendable {
        var id: URL { url }
        let url: URL
        let date: Date
        let reason: String

        /// The Files app exposes this folder. Never rotate someone else's files or subfolders.
        nonisolated static func list(_ folder: URL) -> [Backup] {
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
            let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
            let reasons = ["before-update", "before-reset", "before-delete", "before-import", "before-catch-up",
                           "before-new-map-data", "before-mission", "manual"]
            return all.compactMap { url -> Backup? in
                let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-", maxSplits: 1)
                guard url.pathExtension == "json", parts.count == 2, parts[0].count == 13,
                      let stamp = Int64(parts[0]), reasons.contains(String(parts[1])),
                      let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                      values.isSymbolicLink != true else { return nil }
                return Backup(url: url, date: Date(timeIntervalSince1970: Double(stamp) / 1000),
                              reason: parts[1].replacingOccurrences(of: "-", with: " "))
            }.sorted { $0.date > $1.date }
        }
    }

    private var backupFolder: URL { fileURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true) }

    /// Rare changes that rely on a recovery copy wait for that copy to succeed.
    @discardableResult
    private func backUp(_ reason: String) -> Bool {
        guard !keepOriginal else { backupError = saveError; return false }
        let file = file, folder = backupFolder
        do {
            try disk.sync {
                let fm = FileManager.default
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                let previous = Backup.list(folder)
                let now = Int64(Date().timeIntervalSince1970 * 1000)
                let latest = previous.first.map { Int64(($0.date.timeIntervalSince1970 * 1000).rounded()) } ?? 0
                var stamp = max(now, latest + 1)
                while fm.fileExists(atPath: folder.appendingPathComponent("\(stamp)-\(reason).json").path) { stamp += 1 }
                let url = folder.appendingPathComponent("\(stamp)-\(reason).json")
                try file.encoded(readable: true).write(to: url, options: .atomic)
                for old in previous.dropFirst(7) { try? fm.removeItem(at: old.url) }
            }
            backupError = nil
            return true
        } catch {
            backupError = ui("Could not create a backup. Your progress was left unchanged. Check available storage and try again.")
            return false
        }
    }

    func checkpoint() -> Bool { backUp("manual") }
    func clearBackupError() { backupError = nil }
    func backups() -> [Backup] { Backup.list(backupFolder) }

    /// Writes a dated copy for the share sheet.
    func exportFile() throws -> URL {
        guard !keepOriginal else { throw CocoaError(.fileReadNoPermission) }
        let stamp = ISO8601DateFormatter().string(from: Date()).prefix(10)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Leonida100-progress-\(stamp).json")
        try file.encoded(readable: true).write(to: url, options: .atomic)
        return url
    }

    struct ImportPreview: Identifiable {
        let id = UUID()
        let profiles: [Profile]
        let active: Profile
        let changes: [Change]

        struct Change: Identifiable {
            let profile: Profile
            let previous: Profile?
            var id: UUID { profile.id }
            let name: String
            let previousName: String?
            var added: Int { profile.checked.subtracting(previous?.checked ?? []).count }
            var removed: Int { (previous?.checked ?? []).subtracting(profile.checked).count }

            var codeChanges: (replaced: Int, removed: Int) {
                differences(previous?.safeCodes, profile.safeCodes)
            }

            var glitchChanges: (replaced: Int, removed: Int) {
                differences(previous?.glitchMarks, profile.glitchMarks)
            }

            var partChanges: (replaced: Int, removed: Int) {
                differences(previous?.missionStages, profile.missionStages)
            }

            /// Equal totals can hide changes to different codes or personal test results.
            private func differences<Value: Equatable>(_ old: [String: Value]?, _ new: [String: Value]) -> (Int, Int) {
                var replaced = 0, removed = 0
                for (id, value) in old ?? [:] {
                    if let incoming = new[id] {
                        if incoming != value { replaced += 1 }
                    } else { removed += 1 }
                }
                return (replaced, removed)
            }

            var removedPlaces: Int { Set(previous?.savedPlaces ?? []).subtracting(profile.savedPlaces).count }

            var changesTrip: Bool {
                guard let previous, !previous.tripIDs.isEmpty else { return false }
                return previous.tripIDs != profile.tripIDs || previous.tripMissionID != profile.tripMissionID
                    || previous.tripGoals != profile.tripGoals
            }
        }
    }

    /// Each opportunity is listed only on the latest matching backup. A corrupt file does
    /// not hide readable copies. The same analysis is also used for imported files.
    nonisolated static func recoveryOptions(in backups: [Backup], for profile: Profile, data: GameData) async -> [URL: [String]] {
        let current = Playthrough(data: data, profile: profile)
        var result: [URL: [String]] = [:], seen = Set<String>()
        for backup in backups.sorted(by: { $0.date > $1.date }).prefix(8) {
            if Task.isCancelled { break }
            guard let file = try? readBackup(backup.url), let old = file.profiles.first(where: { $0.id == profile.id }) else { continue }
            let names = current.missedSince(old).filter { seen.insert($0.id).inserted }.map(\.title)
            if !names.isEmpty { result[backup.url] = names }
        }
        return result
    }

    nonisolated private static func readBackup(_ url: URL) throws -> ProgressFile {
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #endif
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > ProgressFile.byteLimit {
            throw CocoaError(.fileReadTooLarge)
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var body = Data()
        while body.count <= ProgressFile.byteLimit {
            let size = min(256 * 1024, ProgressFile.byteLimit + 1 - body.count)
            guard let part = try handle.read(upToCount: size), !part.isEmpty else { break }
            body.append(part)
        }
        return try ProgressFile.read(body)
    }

    /// Keep the decoded profiles through confirmation. A provider URL might no longer be readable by then.
    func previewImport(_ url: URL) throws -> ImportPreview {
        let incoming = try Self.readBackup(url)
        let updated = data.map { reconciled(incoming.profiles, data: $0) } ?? incoming.profiles
        let selected = updated.first { $0.id == incoming.activeID } ?? updated[0]
        let previous = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })
        let oldNames = Self.labels(profiles), newNames = Self.labels(merged(with: updated))
        let changes = updated.map { ImportPreview.Change(profile: $0, previous: previous[$0.id],
                                                         name: newNames[$0.id] ?? $0.displayName, previousName: oldNames[$0.id]) }
        return ImportPreview(profiles: updated, active: selected, changes: changes)
    }

    private func merged(with incoming: [Profile]) -> [Profile] {
        var result = profiles
        let indices = Dictionary(uniqueKeysWithValues: result.indices.map { (result[$0].id, $0) })
        for profile in incoming {
            if let i = indices[profile.id] { result[i] = profile } else { result.append(profile) }
        }
        return result
    }

    @discardableResult
    func importFile(_ url: URL) throws -> Int { importFile(try previewImport(url)) }

    /// The player may keep just one playthrough as a separate copy or restore the complete file.
    @discardableResult
    func importFile(_ preview: ImportPreview, copying id: UUID? = nil) -> Int {
        let chosen: [Profile]
        let selected: UUID
        if let id {
            guard var copy = preview.profiles.first(where: { $0.id == id }) else { return 0 }
            copy.id = UUID()
            copy.name = nextName(copyOf: copy.displayName)
            copy.created = Date()
            chosen = [copy]
            selected = copy.id
        } else {
            chosen = preview.profiles
            selected = preview.active.id
        }
        let result = merged(with: chosen)
        // Two readable files can produce a merged save that cannot be reopened.
        guard (try? ProgressFile(activeID: selected, profiles: result).encoded(readable: false)) != nil else {
            backupError = ui("The file is too large to be a backup from this app.")
            return 0
        }
        guard backUp("before-import") else { return 0 }
        undo = nil
        completedChapter = nil
        profiles = result
        activeID = selected
        navigationID = UUID()
        save()
        return chosen.count
    }
}
