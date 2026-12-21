import Foundation

/// User progress, keyed by the stable ids in data/. Persisted in UserDefaults.
/// `checked` holds ids of items, missions, missables and trophies the player ticked;
/// `counts` holds the per-category counter shown in the 100% checklist.
final class ProgressStore: ObservableObject {
    @Published var checked: Set<String> { didSet { save() } }
    @Published var counts: [String: Int] { didSet { save() } }
    @Published var currentChapter: Int { didSet { save() } }

    private let defaults = UserDefaults.standard

    init() {
        let stored = UserDefaults.standard
        checked = Set(stored.stringArray(forKey: "checked") ?? [])
        counts = (stored.dictionary(forKey: "counts") as? [String: Int]) ?? [:]
        currentChapter = stored.integer(forKey: "currentChapter")
    }

    private func save() {
        defaults.set(Array(checked), forKey: "checked")
        defaults.set(counts, forKey: "counts")
        defaults.set(currentChapter, forKey: "currentChapter")
    }

    func isChecked(_ id: String) -> Bool { checked.contains(id) }

    /// Ticks/unticks a plain id (missable, trophy) with no counter attached.
    func toggle(_ id: String) {
        if checked.contains(id) { checked.remove(id) } else { checked.insert(id) }
    }

    /// Ticks/unticks an item that counts towards a category (and e.g. a vault towards bank jobs).
    func toggle(_ id: String, category: ChecklistCategory) {
        let delta = checked.contains(id) ? -1 : 1
        toggle(id)
        for target in [category.id] + (category.countsTowards ?? []) {
            counts[target] = max(0, (counts[target] ?? 0) + delta)
        }
    }

    func count(_ category: ChecklistCategory) -> Int { counts[category.id] ?? 0 }

    func setCount(_ value: Int, for category: ChecklistCategory) {
        counts[category.id] = max(0, min(value, category.total ?? Int.max))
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
        checked = []
        counts = [:]
        currentChapter = 0
    }
}
