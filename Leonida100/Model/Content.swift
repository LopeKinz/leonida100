import Foundation

// Mirrors data/*.json. Unknown keys are ignored by Decodable, so new fields in the
// GitHub data never break older app builds; only renamed/removed required keys do.

struct Manifest: Codable, Sendable {
    let schemaVersion: Int
    let updated: String
    let files: [String]
    /// Optional for data published before selective updates were supported.
    let sha256: [String: String]?

    func shouldDownload(over current: Manifest?) -> Bool {
        guard let current else { return true }
        if updated != current.updated { return updated > current.updated }
        return files != current.files || (sha256 != nil && sha256 != current.sha256)
    }

    var hasConsistentFiles: Bool {
        let names = Set(files)
        guard !names.isEmpty, names.count == files.count, names.count <= 400, !names.contains("manifest.json") else { return false }
        guard let sha256 else { return true }
        return Set(sha256.keys) == names && sha256.values.allSatisfy {
            $0.utf8.count == 64 && $0.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
    }
}

// MARK: - Checklist

struct ChecklistFile: Decodable, Sendable {
    let groups: [CategoryGroup]
    let quickTips: [String]
    let categories: [ChecklistCategory]
    let fences: [Fence]
    let fencingHowItWorks: String
}

struct CategoryGroup: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
}

struct ChecklistCategory: Decodable, Identifiable, Sendable {
    let id: String
    let group: String
    let name: String
    /// One line that says exactly what counts.
    let summary: String?
    let icon: String?
    let required: Int
    /// How many exist in the game, if known.
    let total: Int?
    let unit: String
    /// Share of the 100 % in percent; all weights add up to 100.
    let weight: Int
    let mandatory: Bool
    let hours: Double
    let unlockChapter: Int?
    let unlockedBy: String?
    let unlockNote: String
    let trigger: String?
    let beforeContinuing: String?
    let howItWorks: String?
    let tools: String?
    let tracking: String?
    let tip: String
    let video: String?
    let notes: String?
    let sources: [String]
    /// Other categories a tick here also counts for (a bank vault is also a bank job).
    let countsTowards: [String]?

    var isMoney: Bool { unit == "usd" }
    /// 18,000 as "$18,000" or "18000" as "18,000".
    func amountText(_ value: Int) -> String { (isMoney ? "$" : "") + value.formatted(.number.locale(AppLanguage.current.locale)) }
    /// How many entries may be skipped; nil when the total is unknown.
    var spare: Int? { total.map { max(0, $0 - required) } }
}

struct Fence: Decodable, Identifiable, Sendable {
    let id: String
    let title: String
    let region: String?
    let location: String?
    let chapter: Int?
    let tip: String
    let sources: [String]
}

struct ItemFile: Decodable, Sendable {
    let category: String
    let items: [Item]
    let movedMarkers: [MovedMarker]?
}

struct MovedMarker: Decodable, Sendable {
    let id: String
    let marker: String
}

/// One entry of a checklist category: a collectible, shop, race, side quest, animal ...
struct Item: Decodable, Identifiable, Sendable {
    let id: String
    let title: String
    let parts: [MissionPart]?
    /// What the list is grouped by (gang, vehicle class, contact); nil = grouped by area.
    let group: String?
    /// What it is, e.g. "Pawn shop" or "Rare".
    let kind: String?
    let region: String?
    let location: String?
    let chapter: Int?
    let chapterNote: String?
    let trigger: String?
    let goal: String?
    let reward: String?
    let price: String?
    let tip: String?
    let character: String?
    let status: String?
    let video: String?
    let sources: [String]
    /// How many this entry counts for (three hoops on one roof = 3).
    let amount: Int?
    /// Story mission after which this entry becomes available.
    let unlockedBy: String?
    /// Story mission that makes this entry disappear.
    let availableUntil: String?
    /// Previous part of the same side-quest chain; this one opens once that is done.
    let after: String?
    let alsoAfter: [String]?
    /// A separately tracked event, such as a conversation that leads to an invitation.
    let afterEvent: String?
    var prerequisites: [String] { (after.map { [$0] } ?? []) + (alsoAfter ?? []) }
    let timing: String?
    let requiresDiscovery: Bool?
    /// Map points showing this entry, and whole map layers for sets, species and models.
    let points: [String]?
    let layers: [String]?
    let guidePoints: [String]?
    let guideCodes: [String]?
    let trivia: [String]?
}

// MARK: - Story

struct ChaptersFile: Decodable, Sendable {
    let chapters: [Chapter]
    let regionNote: String
    let characterNotes: String
}

struct Chapter: Decodable, Identifiable, Sendable {
    let number: Int
    let name: String
    /// Name of the mission that ends the chapter's free roam.
    let pointOfNoReturn: String?
    let freeRoamReturnsAfter: String?
    let note: String?
    /// Where the chapter is based, and the road from there to the next chapter ([x, y] pairs).
    let place: MapSpot?
    let route: [[Double]]?

    var id: Int { number }
    var shortLabel: String { number == 0 ? name : ui("Chapter %lld", number) }
    var label: String { number == 0 ? name : ui("Chapter %lld: %@", number, name) }
}

struct MissionsFile: Decodable, Sendable {
    let missions: [Mission]
    let countNote: String
    let codeReports: [CodeReport]?
}

/// A report with a location name but no reliable pin. Never turn it into a waypoint.
struct CodeReport: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let codes: [String]
    let note: String
    let sources: [String]
}

/// A point where the player can leave a story thread and return later.
/// A wait belongs to the part *after* the break. IDs stay stable across translations.
struct MissionPart: Decodable, Identifiable, Sendable {
    struct Path: Decodable, Identifiable, Sendable {
        let id: String
        let title: String
        let wait: String?
        let trigger: String?
    }

    let id: String
    let title: String
    let trigger: String
    let character: String?
    let wait: String?
    let requires: [String]?
    /// What happened at the end of the preceding part determines when this one opens.
    let question: String?
    let paths: [Path]?
    /// False for phone tasks and preparation before the mission's location becomes relevant.
    let usesMissionStart: Bool?
    /// An optional activity worth checking during this particular break.
    let waitingActivity: String?
    let guidePoints: [String]?
    let trivia: [String]?
}

struct Mission: Decodable, Identifiable, Sendable {
    let number: Int
    let id: String
    let name: String
    let chapter: Int
    /// "Jason", "Lucia" or "Jason & Lucia".
    let character: String
    let region: String
    let area: String?
    let giver: String?
    let trigger: String
    /// How it starts: call, text, marker, auto or time.
    let triggerType: String?
    let wait: String?
    let parts: [MissionPart]?
    /// The rest of the story thread can be optional and have its own deadline.
    let continuation: String?
    struct AfterPart: Decodable, Sendable {
        let mission: String
        let part: String
    }
    /// One parallel thread may start while the earlier mission still has unfinished parts.
    let afterPart: AfterPart?
    let needs: String?
    let description: String?
    let rewards: [String]?
    let unlocks: [String]?
    /// Things to grab or do around this mission that cannot be done later.
    let missables: [String]?
    /// Corrections to the wording must not change the key used in older saves.
    let hintKeys: [String: String]?
    func hintID(_ text: String) -> String { "todo-\(id)-\(hintKeys?[text] ?? text)" }
    /// An exact subset of the English hints. Only one-shot opportunities need a final check.
    struct FinishReminder: Decodable, Sendable {
        let hint: String
        let pin: String?
    }
    let finishReminders: [FinishReminder]?
    let guidePoints: [String]?
    let guideCodes: [String]?
    let trivia: [String]?
    /// Only for missions that end a chapter's free roam.
    let loses: [String]?
    let keeps: [String]?
    let location: MapSpot?
    /// Missions that must be done first; nil = the previous mission in story order.
    let requires: [String]?
    let sources: [String]
}

struct MissablesFile: Decodable, Sendable {
    let missables: [Missable]
}

struct Missable: Decodable, Identifiable, Sendable {
    let id: String
    let title: String
    let chapter: Int?
    let character: String?
    let deadline: String
    /// Story mission that ends the chance; nil when it is not tied to one.
    let before: String?
    /// A pickup inside this mission, available until it ends.
    let missionPickup: String?
    let alsoBefore: [String]?
    let unlockedBy: String?
    let resolvedBy: String?
    let trigger: String?
    let consequence: String
    let blocks100: Bool?
    let trophyRisk: String?
    let status: String
    let note: String?
    let location: MapSpot?
    /// The same thing as these side quests: done when they are done.
    let quests: [String]?
    let sources: [String]
}

// MARK: - Trophies

struct TrophiesFile: Decodable, Sendable {
    let trophies: [Trophy]
    let steps: [RoadmapStep]?
    let notes: String
}

struct RoadmapStep: Decodable, Identifiable, Sendable {
    var id: String { title }
    let title: String
    let text: String
    let hours: String?
}

struct Trophy: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let grade: String
    let gamerscore: Int
    let description: String
    let hidden: Bool
    let howToGet: String
    let chapter: Int?
    let chapterNote: String?
    let missable: Bool?
    let missableReason: String?
    let tips: String?
    let comesWith100: Bool?
    let autoEarn: AutoEarn?
    let sources: [String]
}

/// When the app can tick a trophy by itself: all listed missions done, a checklist
/// counter reached, or a rule ("100%" = full checklist, "platinum" = all other trophies).
struct AutoEarn: Decodable, Sendable {
    let missions: [String]?
    let category: String?
    let count: Int?
    let distinctGroups: Int?
    let rule: String?
}

// MARK: - Choices

struct ChoicesFile: Decodable, Sendable {
    let systems: [GameSystem]
    let relationshipLevels: [RelationshipLevel]
    let criminalProfiles: [String]
    let profileNote: String
    let decisions: [Decision]
    let endings: [Ending]
    let endingsNote: String
    let bestEnding: BestEnding
    let flowcharts: [Flowchart]
}

struct GameSystem: Decodable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let summary: String?
    let raises: [String]?
    let lowers: [String]?
    let howItChanges: String
    let effects: String
    let sources: [String]
}

struct RelationshipLevel: Decodable, Identifiable, Sendable {
    var id: Int { level }
    let level: Int
    let name: String
    let note: String?
}

struct Decision: Decodable, Identifiable, Sendable {
    var id: String { "\(chapter)-\(missionId ?? mission)-\(title ?? "")" }
    let mission: String
    let missionId: String?
    let title: String?
    let chapter: Int
    let options: [DecisionOption]
    let sources: [String]
}

struct DecisionOption: Decodable, Identifiable, Sendable {
    var id: String { choice }
    let choice: String
    let immediate: String
    let longTerm: String
    /// relationshipUp, relationshipDown, profileRestrained, profileRuthless, money, item, cosmetic, story
    let effects: [String]?
    /// Supports the best ending.
    let best: Bool?
}

struct Ending: Decodable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let outcome: String?
    let requirements: String
    let trophies: String
    let sources: [String]
}

struct BestEnding: Decodable, Sendable {
    let jason: String
    let lucia: String
    let relationship: String
    let mendez: String
    let bridge: String
    let savings: Int
    let deadline: String
    let note: String
    let sources: [String]
}

struct Flowchart: Decodable, Identifiable, Sendable {
    var id: Int { chapter }
    let chapter: Int
    let nodes: [FlowNode]
    let edges: [FlowEdge]
}

struct FlowNode: Decodable, Identifiable, Sendable {
    let id: String
    let label: String
    let kind: String
    /// The mission it belongs to, where the id does not say so.
    let mission: String?

    /// The mission number in the id: M8 is the mission, D8 its decision, R8A and P8B what comes of it.
    var number: Int? { id.first.map("MDRP".contains) == true ? Int(id.dropFirst().prefix { $0.isNumber }) : nil }
    var isMission: Bool { id.hasPrefix("M") && number != nil }
}

struct FlowEdge: Decodable, Sendable {
    let from: String
    let to: String
    let label: String?
}

// MARK: - Map

/// A place copied from an existing map point (the data check rejects invented coordinates).
struct MapSpot: Decodable, Hashable, Sendable {
    var point: CGPoint { CGPoint(x: x, y: y) }
    let x: Double
    let y: Double
    let label: String
}

/// A name printed on the map.
struct MapPlace: Decodable, Sendable {
    let name: String
    let x: Double
    let y: Double
    /// city, town, district, nature, water or place
    let kind: String
    /// Zoom level from which the name is shown.
    let zoom: Double
}

struct PlacesFile: Decodable, Sendable {
    let places: [MapPlace]
}

struct MapIndex: Decodable, Sendable {
    let source: String
    let sourceUrl: String
    let license: String
    let iconBase: String?
    let tiles: MapTiles
    let layers: [MapLayerInfo]
}

struct MapTiles: Decodable, Sendable {
    let day: String
    let night: String
}

struct MapLayerInfo: Decodable, Identifiable, Sendable {
    let key: String
    let name: String
    let group: String
    let groupName: String
    let icon: String?
    let color: String?
    let category: String?
    let collectible: Bool
    let file: String
    let count: Int
    var id: String { key }

    static let safes = "native_keypad_safes"
    var isWildlife: Bool { group == "wildlife" }
    var isVehicleSpawn: Bool { group.hasPrefix("native_vehicle_") }
}

struct MapFile<Point: Decodable & Sendable>: Decodable, Sendable {
    struct Layer: Decodable, Sendable {
        let key: String
        let points: [Point]
    }
    let layers: [Layer]
}

/// Spawn areas (190,000 animals) are nothing but coordinates.
struct SpawnPoint: Decodable, Sendable {
    let x: Float
    let y: Float
}

/// x/y are normalized to the map square (0...1, y pointing south; 1 = 24.576 km).
struct MapPoint: Decodable, Sendable {
    let id: String?
    let title: String?
    let x: Double
    let y: Double
    let desc: String?
    let code: String?
    var codeStatus: String?
    /// Numbers mentioned in a clue, e.g. a nearby garage or a mission-specific variant.
    /// Searchable, but never a replacement for the code on the marker itself.
    var hintCodes: [String]?
    let images: [String]?
}

extension MapPoint {
    /// Some markers are only known by their number in the game files, e.g. "Catalog 94cd88a2".
    var hasRealName: Bool {
        guard let last = title?.split(separator: " ").last else { return false }
        return !(last.count >= 8 && last.allSatisfy(\.isHexDigit) && last.contains(where: \.isNumber))
    }

    var displayTitle: String? { hasRealName ? title : nil }

    /// A reported combination can differ between playthroughs. Keep leading zeros and alternatives intact.
    var safeCodeLabel: String {
        switch codeStatus {
        case "fixed": return ui("Safe code")
        case "reported": return ui("Reported code · may vary")
        case "possible": return ui("Possible codes")
        case "dynamic": return ui("Code set in game")
        case "none": return ui("No code configured")
        default: return code == nil ? ui("Code unknown") : ui("Safe code")
        }
    }

    var safeCodeSummary: String {
        code.map { safeCodeLabel + " · " + $0 } ?? safeCodeLabel
    }

    /// Only actual combinations can be copied. Nearby hint codes can belong to a different door.
    func codeOptions(personal: String?) -> [String] {
        let listed = code?.components(separatedBy: " / ") ?? []
        var seen = Set<String>()
        return ([personal].compactMap { $0 } + listed).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
