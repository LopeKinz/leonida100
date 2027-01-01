import Foundation
import Observation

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
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
    }
}

extension Playthrough {
    /// Old backups and updated prerequisites can leave a guide that no longer applies.
    var activeMission: Mission? {
        guard let mission = data.mission(profile.activeMissionID), !isDone(mission.id), isReady(mission) else { return nil }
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
    var version = Self.currentVersion
    var activeID: UUID
    var profiles: [Profile]

    init(activeID: UUID, profiles: [Profile]) {
        self.activeID = activeID
        self.profiles = profiles
    }

    static func read(_ body: Data) throws -> ProgressFile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(ProgressFile.self, from: body)
        guard file.version <= currentVersion, !file.profiles.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return file
    }

    func encoded(readable: Bool) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = readable ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
}

/// All profiles, persisted as a JSON file in the app's Documents folder (visible in the
/// Files app, so it survives as a backup and can be copied between devices).
@MainActor @Observable
final class ProgressStore {
    private(set) var profiles: [Profile]
    private(set) var activeID: UUID
    private(set) var saveError: String?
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

    nonisolated static var defaultURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("progress.json")
    }

    init(fileURL: URL = ProgressStore.defaultURL) {
        self.fileURL = fileURL
        if let body = try? Data(contentsOf: fileURL), let file = try? ProgressFile.read(body) {
            profiles = file.profiles
            activeID = file.profiles.contains { $0.id == file.activeID } ? file.activeID : file.profiles[0].id
            // First start of a version that makes backups: keep what the older one wrote.
            if !FileManager.default.fileExists(atPath: backupFolder.path) { backUp("before-update") }
        } else {
            let first = Profile(name: ui("Playthrough 1"))
            profiles = [first]
            activeID = first.id
            // A file that exists but cannot be read is kept aside instead of being overwritten.
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let name = fileURL.deletingPathExtension().lastPathComponent + ".unreadable-\(Int(Date().timeIntervalSince1970)).json"
                if (try? FileManager.default.moveItem(at: fileURL, to: fileURL.deletingLastPathComponent().appendingPathComponent(name))) != nil {
                    rescuedFile = name
                }
            }
            save()
        }
    }

    // MARK: - Active profile

    private var index: Int { profiles.firstIndex { $0.id == activeID } ?? 0 }
    var active: Profile { profiles[index] }

    var currentChapter: Int {
        get { active.currentChapter }
        set { if newValue != active.currentChapter { change { $0.currentChapter = newValue } } }
    }

    func startMission(_ mission: Mission, data: GameData) { startMission(id: mission.id, data: data) }
    func startMission(_ quest: Item, data: GameData) { startMission(id: quest.id, data: data) }

    private func startMission(id: String, data: GameData) {
        guard active.activeMissionID != id else { return }
        var candidate = active
        candidate.activeMissionID = id
        let play = Playthrough(data: data, profile: candidate)
        guard play.activeMission != nil || play.activeQuest != nil else { return }
        self.data = data
        change { $0.activeMissionID = id }
    }

    func stopMission() {
        guard active.activeMissionID != nil else { return }
        change { $0.activeMissionID = nil }
    }

    /// The chapter follows from the last tick, so that tick can still be undone (together with this).
    func moveOn(to chapter: Int) {
        profiles[index].currentChapter = chapter
        save()
    }

    /// Undo restores the whole playthrough, so any other change withdraws the offer.
    private func change(_ edit: (inout Profile) -> Void) {
        let i = index
        edit(&profiles[i])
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
    func toggle(_ id: String) {
        change { $0.checked.formSymmetricDifference([id]) }
    }

    /// Marks these as missed or takes that back. What is ticked stays done.
    func setMissed(_ ids: [String], _ isMissed: Bool) {
        change { if isMissed { $0.missed.formUnion(ids) } else { $0.missed.subtract(ids) } }
    }

    /// Ticks or unticks an entry that counts towards a category (and, say, a vault towards bank jobs).
    func toggle(_ id: String, in category: ChecklistCategory, amount: Int = 1) {
        change { profile in
            let step = profile.checked.contains(id) ? -amount : amount
            profile.checked.formSymmetricDifference([id])
            for target in [category.id] + (category.countsTowards ?? []) {
                profile.counts[target] = max(0, (profile.counts[target] ?? 0) + step)
            }
        }
    }

    /// A data update can turn a map marker into a checklist entry: what was ticked on the map before is then a find of
    /// that entry. One copy of a magazine is enough, a court with several hoops needs all of them.
    func adoptMarkerTicks(_ data: GameData) {
        self.data = data
        guard let updated = matchingMarkerTicks(in: profiles, data: data) else { return }
        backUp("before-new-map-data")
        profiles = updated
        undo = nil  // it would take the finds away again
        save()
    }

    /// Also used on a copy so a preview of an older backup reflects the current map.
    private func matchingMarkerTicks(in profiles: [Profile], data: GameData) -> [Profile]? {
        let finds = profiles.map { profile in
            Dictionary(profile.checked.compactMap(data.entry(ofMarker:)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values
                .filter { ($0.amount ?? 1) < 2 || ($0.points ?? []).allSatisfy(profile.checked.contains) }
        }
        guard finds.contains(where: { !$0.isEmpty }) else { return nil }
        var profiles = profiles
        for (i, items) in finds.enumerated() {
            for item in items {
                profiles[i].checked.subtract(item.points ?? [])
                profiles[i].checked.insert(item.id)
            }
            // These finds did not move a counter so far, but the player may have raised it by hand. So it is not added to,
            // it only has to reach what is ticked.
            for target in Set(items.flatMap { item in data.category(ofItem: item.id).map { [$0.id] + ($0.countsTowards ?? []) } ?? [] }) {
                profiles[i].counts[target] = max(profiles[i].counts[target] ?? 0, ticked(for: target, by: profiles[i], data: data))
            }
        }
        return profiles
    }

    /// What the ticked entries add up to for a category, with those of others that count for it as well.
    private func ticked(for target: String, by profile: Profile, data: GameData) -> Int {
        data.checklist.categories.filter { $0.id == target || $0.countsTowards?.contains(target) == true }
            .flatMap { data.items(in: $0.id) }.filter { profile.checked.contains($0.id) }.reduce(0) { $0 + ($1.amount ?? 1) }
    }

    func toggle(_ item: Item, data: GameData) {
        guard let category = data.category(ofItem: item.id) else { return toggle(item.id) }
        toggle(item.id, in: category, amount: item.amount ?? 1)
    }

    func toggle(_ mission: Mission, data: GameData) {
        change { profile in
            profile.checked.formSymmetricDifference([mission.id])
            countMissions(of: &profile, data: data)
        }
    }

    /// The story counter is nothing but its ticks, so a number that went astray corrects itself.
    private func countMissions(of profile: inout Profile, data: GameData) {
        if let story = data.category("story") { profile.counts[story.id] = data.missions.filter { profile.checked.contains($0.id) }.count }
    }

    /// Missables that are side quests at the same time tick those.
    func toggle(_ missable: Missable, data: GameData) {
        let quests = (missable.quests ?? []).compactMap(data.item)
        guard !quests.isEmpty else { return toggle(missable.id) }
        let target = !quests.allSatisfy { active.checked.contains($0.id) }
        for quest in quests where active.checked.contains(quest.id) != target { toggle(quest, data: data) }
    }

    /// A map marker shares the tick of the checklist entry it stands for. In a set (a card
    /// album) the entry follows once the last marker of its layer is found.
    func toggle(_ point: MapPoint, layer: MapLayerInfo, data: GameData) {
        if let item = data.item(of: point) { return toggle(item, data: data) }
        // One that stands for several entries has no tick of its own.
        guard let id = point.id, data.items(at: point).isEmpty else { return }
        guard layer.collectible, let set = data.album(layer) else { return toggle(id) }
        let members = (data.points[layer.key] ?? []).compactMap(\.id)
        // Only the last marker moves the entry: one ticked as a whole stays ticked.
        let wasComplete = members.allSatisfy(active.checked.contains)
        toggle(id)
        let isComplete = members.allSatisfy(active.checked.contains)
        if isComplete != wasComplete, active.checked.contains(set.id) == wasComplete { toggle(set, data: data) }
    }

    func setCount(_ value: Int, for category: ChecklistCategory) {
        let old = active.counts[category.id] ?? 0
        // Ticks can lead past the total (107 known shops, 91 count), so stepping down starts from there.
        let value = max(0, min(value, max(old, category.total ?? .max)))
        if value != old { change { $0.counts[category.id] = value } }
    }

    /// "I am here": ticks the given missions that are still open and moves to their chapter, or to
    /// the next one if that is finished with them.
    func catchUp(_ missions: [Mission], data: GameData) {
        guard let chapter = missions.map(\.chapter).max() else { return }
        backUp("before-catch-up")
        change { profile in
            profile.activeMissionID = nil
            profile.checked.formUnion(missions.map(\.id))
            countMissions(of: &profile, data: data)
            let isFinished = data.missions(in: chapter).allSatisfy { profile.checked.contains($0.id) }
            profile.currentChapter = max(profile.currentChapter, isFinished && data.chapter(chapter + 1) != nil ? chapter + 1 : chapter)
        }
    }

    func reset() {
        backUp("before-reset")
        change { profile in
            profile.activeMissionID = nil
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
        undo = Undo(message: message, before: before)
    }

    func undoLast() {
        guard let last = undo, let i = profiles.firstIndex(where: { $0.id == last.before.id }) else { return }
        profiles[i] = last.before
        undo = nil
        save()
    }

    func dismissUndo(_ id: UUID) {
        if undo?.id == id { undo = nil }
    }

    // MARK: - Profiles

    func select(_ id: UUID) {
        guard id != activeID, profiles.contains(where: { $0.id == id }) else { return }
        undo = nil
        activeID = id
        save()
    }

    func addProfile(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = Profile(name: name.isEmpty ? ui("Playthrough %lld", profiles.count + 1) : String(name.prefix(40)))
        undo = nil
        profiles.append(profile)
        activeID = profile.id
        save()
    }

    func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let i = profiles.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        undo = nil
        profiles[i].name = String(name.prefix(40))
        save()
    }

    func delete(_ id: UUID) {
        guard profiles.count > 1 else { return }
        backUp("before-delete")
        undo = nil
        profiles.removeAll { $0.id == id }
        if activeID == id { activeID = profiles[0].id }
        save()
    }

    // MARK: - Persistence

    private var file: ProgressFile { ProgressFile(activeID: activeID, profiles: profiles) }

    private func save() {
        guard !isWriting else { isDirty = true; return }
        isWriting = true
        let file = file, url = fileURL
        disk.async { [weak self] in
            var message: String?
            do { try file.encoded(readable: false).write(to: url, options: .atomic) } catch { message = ui("Could not save your progress: %@", error.localizedDescription) }
            Task { @MainActor [weak self, message] in self?.didWrite(error: message) }
        }
    }

    private func didWrite(error: String?) {
        isWriting = false
        if saveError != error { saveError = error }
        if isDirty { isDirty = false; save() }
    }

    /// Everything is on disk when this returns (the app is about to be suspended).
    func flush() {
        let file = file, url = fileURL
        disk.sync { try? file.encoded(readable: false).write(to: url, options: .atomic) }
        isDirty = false
    }

    // MARK: - Backups

    struct Backup: Identifiable {
        var id: URL { url }
        let url: URL
        let date: Date
        let reason: String
    }

    private var backupFolder: URL { fileURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true) }

    /// Copy of everything before something that cannot be undone; the newest eight are kept.
    private func backUp(_ reason: String) {
        let file = file, folder = backupFolder
        disk.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = "\(Int(Date().timeIntervalSince1970 * 1000))-\(reason).json"
            try? file.encoded(readable: true).write(to: folder.appendingPathComponent(name), options: .atomic)
            let all = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent > $1.lastPathComponent }
            for old in all.dropFirst(8) { try? fm.removeItem(at: old) }
        }
    }

    func backups() -> [Backup] {
        disk.sync {}
        let all = (try? FileManager.default.contentsOfDirectory(at: backupFolder, includingPropertiesForKeys: nil)) ?? []
        return all.compactMap { url in
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-", maxSplits: 1)
            guard parts.count == 2, let stamp = Double(parts[0]) else { return nil }
            return Backup(url: url, date: Date(timeIntervalSince1970: stamp / 1000), reason: parts[1].replacingOccurrences(of: "-", with: " "))
        }
        .sorted { $0.date > $1.date }
    }

    /// Writes a dated copy for the share sheet.
    func exportFile() throws -> URL {
        let stamp = ISO8601DateFormatter().string(from: Date()).prefix(10)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Leonida100-progress-\(stamp).json")
        try file.encoded(readable: true).write(to: url, options: .atomic)
        return url
    }

    struct ImportPreview {
        fileprivate let file: ProgressFile
        let active: Profile
        let changes: [(name: String, previousName: String?, added: Int, removed: Int)]
    }

    /// Keep the decoded file through confirmation. A provider URL might no longer be readable by then.
    func previewImport(_ url: URL) throws -> ImportPreview {
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #endif
        let body = try Data(contentsOf: url, options: .mappedIfSafe)
        guard body.count <= 5_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let incoming = try ProgressFile.read(body)
        guard Set(incoming.profiles.map(\.id)).count == incoming.profiles.count else { throw CocoaError(.fileReadCorruptFile) }
        let updated = data.flatMap { matchingMarkerTicks(in: incoming.profiles, data: $0) } ?? incoming.profiles
        let selected = updated.first { $0.id == incoming.activeID } ?? profiles.first { $0.id == incoming.activeID }
            ?? updated.first { $0.id == activeID } ?? active
        let changes = updated.map { profile in
            let previous = profiles.first { $0.id == profile.id }
            let old = previous?.checked ?? []
            return (profile.name, previous?.name, profile.checked.subtracting(old).count, old.subtracting(profile.checked).count)
        }
        return ImportPreview(file: incoming, active: selected, changes: changes)
    }

    @discardableResult
    func importFile(_ url: URL) throws -> Int { importFile(try previewImport(url)) }

    /// Profiles with the same id are replaced, new ones are added.
    @discardableResult
    func importFile(_ preview: ImportPreview) -> Int {
        let incoming = preview.file
        backUp("before-import")
        undo = nil
        for profile in incoming.profiles {
            if let i = profiles.firstIndex(where: { $0.id == profile.id }) { profiles[i] = profile } else { profiles.append(profile) }
        }
        if profiles.contains(where: { $0.id == incoming.activeID }) { activeID = incoming.activeID }
        save()
        if let data { adoptMarkerTicks(data) }
        return incoming.profiles.count
    }
}
