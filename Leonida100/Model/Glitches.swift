import Foundation

struct GlitchesFile: Decodable {
    let glitches: [GameGlitch]
}

/// Reports are reference material. Reading one cannot change the story, a counter or a pin.
struct GameGlitch: Decodable, Identifiable, Equatable, Sendable {
    enum Kind: String, Decodable, Sendable {
        case trick, bug, oddity
        var title: String {
            switch self {
            case .trick: return ui("Trick")
            case .bug: return ui("Bug")
            case .oddity: return ui("Special case")
            }
        }
    }

    enum Status: String, Decodable, Sendable {
        case reported, documented, patched, disputed
        var title: String {
            switch self {
            case .reported: return ui("Reported")
            case .documented: return ui("Documented")
            case .patched: return ui("Patched")
            case .disputed: return ui("Conflicting reports")
            }
        }
    }

    enum Risk: String, Decodable, Sendable {
        case low, progress, loss, missable
        var title: String {
            switch self {
            case .low: return ui("Low known risk")
            case .progress: return ui("Progress can stall")
            case .loss: return ui("You could lose items or money")
            case .missable: return ui("This opportunity can be missed")
            }
        }
    }

    private struct Copy: Decodable, Equatable, Sendable {
        let title, summary: String
        let steps, remedy: String?
    }
    let id: String
    let kind: Kind
    let status: Status
    let risk: Risk
    let chapter: Int?
    let targets, pins, sources: [String]
    let sourceIDs: [String]?
    let topics: [String]?
    let reportedOn, version, origin, afterMission: String?
    private let en, de: Copy
    private var german: Bool = false
    private enum CodingKeys: String, CodingKey {
        case id, kind, status, risk, chapter, targets, pins, sources, sourceIDs, topics, reportedOn, version, origin, afterMission, en, de
    }

    func localized(_ language: AppLanguage) -> Self {
        var note = self
        note.german = language == .de
        return note
    }

    private var copy: Copy { german ? de : en }
    var title: String { copy.title }
    var summary: String { copy.summary }
    var steps: String? { copy.steps }
    var remedy: String? { copy.remedy }

    var label: String {
        let build = version == "1.003.001" ? "PS5 1.003.001" : version
        return [kind.title, status.title, build].compactMap { $0 }.joined(separator: " · ")
    }

    var datedLabel: String {
        guard let formattedDate else { return label }
        return label + " · " + formattedDate
    }

    var isActionableTrick: Bool {
        kind == .trick && (status == .reported || status == .documented) && steps?.isEmpty == false
    }

    /// Explicit subjects distinguish the reward from the place. A card in a bank
    /// belongs with collectibles, while an ATM trick is about marked bills.
    private func hasTopic(_ topic: String, matching categories: Set<Substring>) -> Bool {
        if let topics { return topics.contains(topic) }
        return targets.contains { id in categories.contains(id.prefix(while: { $0 != "-" })) }
    }

    var isLootTrick: Bool { isActionableTrick && hasTopic("loot", matching: ["fence", "bankjobs", "vaults"]) }
    var isVehicleTrick: Bool { isActionableTrick && hasTopic("vehicles", matching: ["vehicles", "races", "racegold"]) }
    var isEquipmentTrick: Bool { isActionableTrick && hasTopic("equipment", matching: ["weapons"]) }

    var isWarning: Bool { risk != .low && status != .patched }
    /// Do not propose trying a disputed trick. A warning about a possibly missable
    /// pickup is different: taking it now is the conservative action.
    var isDisputedTrick: Bool { status == .disputed && kind == .trick }
    var urgency: Int {
        if status == .patched { return 5 }
        if isDisputedTrick { return 4 }
        switch risk {
        case .loss: return 0
        case .missable: return 1
        case .progress: return 2
        case .low: return 3
        }
    }
    var formattedDate: String? {
        guard let reportedOn else { return nil }
        return german ? reportedOn.split(separator: "-").reversed().joined(separator: ".") : reportedOn
    }
    var symbol: String {
        if status == .patched { return "checkmark.seal.fill" }
        if isWarning { return "exclamationmark.triangle.fill" }
        switch kind {
        case .trick: return "lightbulb.fill"
        case .bug: return "ladybug.fill"
        case .oddity: return "sparkles"
        }
    }

    /// The original guide title stays searchable in either interface language.
    var searchText: String {
        [en.title, de.title, en.summary, de.summary, en.steps, de.steps, en.remedy, de.remedy]
            .compactMap { $0 }.joined(separator: " ")
    }

    func keywords(in data: GameData) -> String {
        var terms = ["glitches", label, en.title, de.title]
        switch kind {
        case .trick: terms.append("tricks exploits")
        case .bug: terms.append("bugs fehler probleme problems")
        case .oddity: terms.append("special cases besonderheiten")
        }
        if status == .patched { terms.append("fixed fixes patches behoben gepatcht") }
        if isLootTrick { terms.append("money geld geldglitch cash beute loot") }
        if isVehicleTrick { terms.append("vehicles cars fahrzeuge autos") }
        if isEquipmentTrick { terms.append("equipment weapons guns ausrüstung waffen") }
        if let chapter { terms.append("chapter \(chapter) kapitel \(chapter)") }
        if let gate = data.mission(afterMission) {
            terms.append("mission \(gate.number) " + gate.name)
            if let alias = data.text.alias(gate.name) { terms.append(alias) }
        }
        for id in targets {
            if let mission = data.mission(id) { terms.append("mission \(mission.number)") }
            if let name = data.glitchTargetName(id) {
                terms.append(name)
                if let alias = data.text.alias(name) { terms.append(alias) }
            }
        }
        for pin in pins {
            if let point = data.marker(pin)?.point {
                if let name = point.displayTitle { terms.append(name) }
                if let area = data.nearestName(to: point) { terms.append(area) }
            }
        }
        return terms.joined(separator: " ")
    }
}

extension GameData {
    /// Language switches do not constitute a news update.
    func changedGlitches(since previous: GameData) -> Set<String> {
        Set(glitches.compactMap { note in
            previous.glitch(note.id)?.localized(language) == note ? nil : note.id
        })
    }

    func glitchTargetName(_ id: String) -> String? {
        if let mission = mission(id) { return mission.name }
        if let item = item(id) { return item.title }
        if let name = category(id)?.name { return name }
        if let trophy = trophy(id) { return trophy.name }
        if let warning = missable(id) { return warning.title }
        return checklist.fences.first { $0.id == id }.map { text($0.title) }
    }
}

extension Playthrough {
    /// Apply the same gate to Ask, search, map callouts and deep links after changing saves.
    func covers(_ note: GameGlitch) -> Bool {
        if let start = note.chapter, chapter < start { return true }
        if let gate = data.mission(note.afterMission), !hasPassed(gate) { return true }
        for id in note.targets {
            if let mission = data.mission(id), !hasReached(mission) { return true }
            if let trophy = data.trophy(id), state(of: trophy).isSpoiler { return true }
            if let quest = data.item(id), data.category(ofItem: id)?.id == "optional",
               !isDone(id), !isGone(quest), activeQuest?.id != id {
                if let gate = data.mission(quest.unlockedBy), !hasPassed(gate) { return true }
                if (quest.chapter ?? 0) > chapter || !quest.prerequisites.allSatisfy(isDone) { return true }
            }
        }
        return false
    }

    var rankedGlitches: [GameGlitch] { glitchSuggestions.map(\.note) }
    var relevantGlitches: [GameGlitch] { glitchSuggestions.filter(\.relevant).map(\.note) }

    struct GlitchSuggestion: Identifiable {
        let note: GameGlitch
        let reason: String?
        let covered: Bool
        var id: String { note.id }
        var relevant: Bool { reason != nil && !covered }
    }

    /// Score once per snapshot. Only exact links count. An unrelated report across the
    /// street must never change a mission recommendation or inherit its spoiler state.
    var glitchSuggestions: [GlitchSuggestion] {
        let active = activeMission?.id ?? activeQuest?.id
        let guidePins = Set((activeMission?.guidePoints ?? activeQuest?.guidePoints ?? []) + (activeStage?.part?.guidePoints ?? []))
        let trip = ChapterTrip(play: self)
        let stops = canRoam ? Set(trip.remaining) : []
        let goals = Set(stops.compactMap { trip.goals[$0] ?? data.entry(ofMarker: $0)?.id })
        let ready = Set(nextMissions.map(\.id))
        let saved = Set(profile.savedPlaces.filter { pin in
            guard let marker = data.marker(pin) else { return false }
            return outcome(at: marker.point) == .open
        })
        func match(_ note: GameGlitch) -> (Int, String?) {
            let mark = profile.glitchMarks[note.id]
            if note.isDisputedTrick && mark != .saved { return (5, nil) }
            if mark == .failed && note.kind == .trick { return (5, nil) }
            if let active, note.targets.contains(active) || !guidePins.isDisjoint(with: note.pins) {
                return (0, ui("Current mission"))
            }
            if !stops.isDisjoint(with: note.pins) || !goals.isDisjoint(with: note.targets)
                || trip.destination.map({ note.targets.contains($0.id) }) == true {
                return (1, ui("On your trip"))
            }
            if !ready.isDisjoint(with: note.targets) { return (2, ui("Available mission")) }
            if mark == .saved { return (3, ui("Saved by you")) }
            if mark == .failed { return (5, nil) }
            if canRoam && !saved.isDisjoint(with: note.pins) { return (3, ui("Saved place")) }
            if canRoam, note.status != .patched, let gate = data.mission(note.afterMission),
               max(gate.chapter, note.chapter ?? 0) == chapter, hasPassed(gate),
               !note.targets.compactMap(data.trophy).contains(where: isEarned) {
                return (4, ui("Unlocked this chapter"))
            }
            if canRoam && note.targets.contains(where: { id in
                guard let quest = data.item(id), data.category(ofItem: id)?.id == "optional" else { return false }
                return recommendable(quest)
            }) { return (4, ui("Available side quest")) }
            return (5, nil)
        }
        let scored = data.glitches.map { note -> (Int, Int, GlitchSuggestion) in
            let hidden = covers(note)
            let (rank, reason) = hidden ? (6, nil) : match(note)
            let row = GlitchSuggestion(note: note, reason: reason, covered: hidden)
            return (rank, note.urgency, row)
        }
        return scored.sorted { a, b in
            if (a.0, a.1) != (b.0, b.1) { return (a.0, a.1) < (b.0, b.1) }
            return (a.2.note.reportedOn ?? "") > (b.2.note.reportedOn ?? "")
        }.map(\.2)
    }

    /// Only a live, explicit threat to progress earns space on Now.
    func firstGlitchWarning(for id: String) -> GameGlitch? {
        data.glitches(for: id).filter(shouldWarn).min { $0.urgency < $1.urgency }
    }

    func shouldWarn(_ note: GameGlitch) -> Bool {
        note.isWarning && !note.isDisputedTrick && !covers(note)
            && !(note.kind == .trick && profile.glitchMarks[note.id] == .failed)
    }

    func completedGlitchTarget(_ id: String) -> Bool {
        if let category = data.category(id) { return isComplete(category) }
        if let trophy = data.trophy(id) { return isEarned(trophy) }
        if let missable = data.missable(id) { return isDone(missable) }
        return isDone(id)
    }
}

enum GlitchScope: String, CaseIterable {
    case all = "All reports"
    case current = "For this playthrough"
    case latest = "Latest tricks"
    case marked = "My reports"
    case tricks = "Tricks"
    case loot = "Money & loot"
    case vehicles = "Vehicles"
    case equipment = "Weapons & gear"
    case bugs = "Bugs"
    case risks = "Risk of losing progress"
    case oddities = "Special cases"
    case disputed = "Conflicting reports"
    case patched = "Patched"

    func accepts(_ row: Playthrough.GlitchSuggestion, mark: GlitchMark?) -> Bool {
        switch self {
        case .all: return true
        case .current: return row.relevant
        case .marked: return mark != nil
        case .tricks: return mark != .failed && row.note.isActionableTrick
        case .latest: return mark != .failed && row.note.isActionableTrick && row.note.reportedOn != nil
        case .loot: return mark != .failed && row.note.isLootTrick
        case .vehicles: return mark != .failed && row.note.isVehicleTrick
        case .equipment: return mark != .failed && row.note.isEquipmentTrick
        case .bugs: return row.note.kind == .bug && row.note.status != .patched
        case .risks: return row.note.isWarning
        case .oddities: return row.note.kind == .oddity && row.note.status != .patched
        case .disputed: return row.note.status == .disputed
        case .patched: return row.note.status == .patched
        }
    }

    /// Within the same date the current mission and open stops still win.
    func ordered(_ rows: [Playthrough.GlitchSuggestion]) -> [Playthrough.GlitchSuggestion] {
        switch self {
        case .latest, .loot, .vehicles, .equipment, .patched:
            return rows.sorted { ($0.note.reportedOn ?? "") > ($1.note.reportedOn ?? "") }
        default: return rows
        }
    }
}

/// Only public text is indexed. Personal marks and spoiler gates are applied at display time.
struct GlitchIndex: Sendable {
    private let words: [String: String]

    init(_ data: GameData) {
        words = Dictionary(data.glitches.map { note in
            let text = note.keywords(in: data) + " " + note.searchText
            return (note.id, SearchIndex.plain(text) + " ")
        }, uniquingKeysWith: { first, _ in first })
    }

    func matches(_ query: String) -> Set<String>? {
        let tokens = SearchIndex.plain(query).split(separator: " ").map(String.init)
        guard !tokens.isEmpty else { return nil }
        return Set(words.compactMap { id, text in
            tokens.allSatisfy { token in
                if Int(token) != nil { return text.contains(" \(token) ") }
                return text.contains(token)
            } ? id : nil
        })
    }
}
