import Foundation

/// One playthrough: ticks (items, missions, missables, trophies, map markers), category
/// counters and the chapter the player is in. Keyed by the stable ids in the data.
struct Profile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var checked: Set<String> = []
    var counts: [String: Int] = [:]
    var currentChapter = 0
    var created = Date()
}

/// Everything the user owns, as written to Documents/progress.json and used for export/import.
struct ProgressFile: Codable {
    var version = 1
    var activeID: UUID
    var profiles: [Profile]
}

/// All profiles, persisted as a JSON file in the app's Documents folder (visible in the
/// Files app, so it survives as a backup and can be copied between devices).
final class ProgressStore: ObservableObject {
    @Published private(set) var profiles: [Profile]
    @Published private(set) var activeID: UUID
    @Published private(set) var saveError: String?

    static let fileURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("progress.json")

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init() {
        // A file that exists but cannot be read is kept aside instead of being overwritten.
        if let body = try? Data(contentsOf: Self.fileURL),
           let file = try? Self.decoder.decode(ProgressFile.self, from: body), !file.profiles.isEmpty {
            profiles = file.profiles
            activeID = file.profiles.contains { $0.id == file.activeID } ? file.activeID : file.profiles[0].id
        } else {
            if FileManager.default.fileExists(atPath: Self.fileURL.path) {
                let aside = Self.fileURL.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: Self.fileURL, to: aside)
            }
            // First launch, or upgrade from the single-profile build that used UserDefaults.
            let old = UserDefaults.standard
            let first = Profile(name: "Playthrough 1",
                                checked: Set(old.stringArray(forKey: "checked") ?? []),
                                counts: (old.dictionary(forKey: "counts") as? [String: Int]) ?? [:],
                                currentChapter: old.integer(forKey: "currentChapter"))
            profiles = [first]
            activeID = first.id
            save()
        }
    }

    // MARK: - Active profile

    private var index: Int { profiles.firstIndex { $0.id == activeID } ?? 0 }
    var active: Profile { profiles[index] }

    private func mutate(_ change: (inout Profile) -> Void) {
        change(&profiles[index])
        save()
    }

    var checked: Set<String> { active.checked }

    var currentChapter: Int {
        get { active.currentChapter }
        set { mutate { $0.currentChapter = newValue } }
    }

    func isChecked(_ id: String) -> Bool { active.checked.contains(id) }

    /// Ticks/unticks a plain id (missable, trophy, map marker) with no counter attached.
    func toggle(_ id: String) {
        mutate { p in
            if p.checked.contains(id) { p.checked.remove(id) } else { p.checked.insert(id) }
        }
    }

    /// Ticks/unticks an item that counts towards a category (and e.g. a vault towards bank jobs).
    func toggle(_ id: String, category: ChecklistCategory) {
        mutate { p in
            let delta = p.checked.contains(id) ? -1 : 1
            if delta > 0 { p.checked.insert(id) } else { p.checked.remove(id) }
            for target in [category.id] + (category.countsTowards ?? []) {
                p.counts[target] = max(0, (p.counts[target] ?? 0) + delta)
            }
        }
    }

    func count(_ category: ChecklistCategory) -> Int { active.counts[category.id] ?? 0 }

    func setCount(_ value: Int, for category: ChecklistCategory) {
        mutate { $0.counts[category.id] = max(0, min(value, category.total ?? Int.max)) }
    }

    func fraction(_ category: ChecklistCategory) -> Double {
        min(1, Double(count(category)) / Double(max(category.required, 1)))
    }

    func isComplete(_ category: ChecklistCategory) -> Bool { count(category) >= category.required }

    /// Overall 100% progress in percent; category weights sum to 100.
    func overall(_ data: GameData) -> Double {
        data.checklist.categories.reduce(0) { $0 + Double($1.weight) * fraction($1) }
    }

    func groupFraction(_ group: String, _ data: GameData) -> Double {
        let cats = data.checklist.categories.filter { $0.group == group }
        let weight = cats.reduce(0) { $0 + $1.weight }
        guard weight > 0 else { return 0 }
        return cats.reduce(0) { $0 + Double($1.weight) * fraction($1) } / Double(weight)
    }

    func remainingHours(_ data: GameData) -> Double {
        data.checklist.categories.reduce(0) { $0 + $1.hours * (1 - fraction($1)) }
    }

    func reset() {
        mutate { p in
            p.checked = []
            p.counts = [:]
            p.currentChapter = 0
        }
    }

    // MARK: - Profiles

    func select(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        activeID = id
        save()
    }

    func addProfile(named name: String) {
        let profile = Profile(name: name.isEmpty ? "Playthrough \(profiles.count + 1)" : name)
        profiles.append(profile)
        activeID = profile.id
        save()
    }

    func rename(_ id: UUID, to name: String) {
        guard let i = profiles.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        profiles[i].name = name
        save()
    }

    func delete(_ id: UUID) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == id }
        if activeID == id { activeID = profiles[0].id }
        save()
    }

    // MARK: - Persistence, export, import

    private var file: ProgressFile { ProgressFile(activeID: activeID, profiles: profiles) }

    private func save() {
        do {
            try encoded().write(to: Self.fileURL, options: .atomic)
            saveError = nil
        } catch {
            saveError = "Could not save progress: \(error.localizedDescription)"
        }
    }

    private func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(file)
    }

    /// Writes a dated copy for the share sheet.
    func exportFile() throws -> URL {
        let stamp = ISO8601DateFormatter().string(from: Date()).prefix(10)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Leonida100-progress-\(stamp).json")
        try encoded().write(to: url, options: .atomic)
        return url
    }

    /// Imports a backup: profiles with the same id are replaced, new ones are added.
    /// Returns the number of imported profiles.
    @discardableResult
    func importFile(_ url: URL) throws -> Int {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let incoming = try Self.decoder.decode(ProgressFile.self, from: Data(contentsOf: url))
        for profile in incoming.profiles {
            if let i = profiles.firstIndex(where: { $0.id == profile.id }) {
                profiles[i] = profile
            } else {
                profiles.append(profile)
            }
        }
        if profiles.contains(where: { $0.id == incoming.activeID }) { activeID = incoming.activeID }
        save()
        return incoming.profiles.count
    }
}
