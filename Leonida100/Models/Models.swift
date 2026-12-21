import Foundation

// Mirrors data/*.json. Unknown keys are ignored by Decodable, so new fields in the
// GitHub data never break older app builds; only renamed/removed required keys do.

struct Manifest: Codable {
    let schemaVersion: Int
    let updated: String
    let files: [String]
}

struct ChecklistFile: Decodable {
    let groups: [CategoryGroup]
    let quickTips: [String]
    let categories: [ChecklistCategory]
    let fences: [Fence]
    let fencingHowItWorks: String
}

struct CategoryGroup: Decodable, Identifiable {
    let id: String
    let name: String
}

struct ChecklistCategory: Decodable, Identifiable {
    let id: String
    let group: String
    let name: String
    let icon: String?
    let required: Int
    let total: Int?
    let unit: String
    let weight: Int
    let mandatory: Bool
    let hours: Double
    let unlockChapter: Int?
    let unlockNote: String
    let trigger: String?
    let beforeContinuing: String?
    let howItWorks: String?
    let tools: String?
    let tracking: String?
    let tip: String
    let video: String
    let notes: String?
    let sources: [String]
    let countsTowards: [String]?

    var isMoney: Bool { unit == "usd" }
}

struct Fence: Decodable, Identifiable {
    let id: String
    let title: String
    let region: String?
    let location: String?
    let chapter: Int?
    let tip: String
    let sources: [String]
}

struct ItemFile: Decodable {
    let category: String
    let found: Int
    let notes: String?
    let status: String?
    let items: [Item]
}

struct Item: Decodable, Identifiable {
    let id: String
    let title: String
    let region: String?
    let location: String?
    let chapter: Int?
    let chapterNote: String?
    let trigger: String?
    let tip: String?
    let video: String
    let sources: [String]
    let group: String?
    /// Story mission after which this entry becomes available.
    let unlockedBy: String?
    /// Story mission that makes this entry disappear (missable side jobs).
    let availableUntil: String?
}

/// A place copied from an existing map point (the data check rejects invented coordinates).
struct MapSpot: Decodable {
    let x: Double
    let y: Double
    let label: String
}

struct ChaptersFile: Decodable {
    let chapters: [Chapter]
    let regions: [String]
    let regionNote: String
    let characterNotes: String
}

struct Chapter: Decodable, Identifiable {
    let number: Int
    let name: String
    let pointOfNoReturn: String?
    let note: String?
    var id: Int { number }
    var label: String { number == 0 ? name : "Ch. \(number): \(name)" }
}

struct MissionsFile: Decodable {
    let missions: [Mission]
    let countNote: String
}

struct Mission: Decodable, Identifiable {
    let number: Int
    let id: String
    let name: String
    let chapter: Int
    let character: String
    let region: String
    let trigger: String
    let unlocks: [String]?
    let giver: String?
    let missables: [String]?
    let description: String?
    let location: MapSpot?
    let sources: [String]
}

struct MissablesFile: Decodable {
    let missables: [Missable]
}

struct Missable: Decodable, Identifiable {
    let id: String
    let title: String
    let chapter: Int?
    let character: String?
    let deadline: String
    let trigger: String?
    let consequence: String
    let blocks100: Bool?
    let trophyRisk: String?
    let status: String
    let note: String?
    let location: MapSpot?
    let sources: [String]
}

struct TrophiesFile: Decodable {
    let trophies: [Trophy]
    let roadmap: [String]
    let notes: String
}

struct Trophy: Decodable, Identifiable {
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
struct AutoEarn: Decodable {
    let missions: [String]?
    let category: String?
    let count: Int?
    let rule: String?
}

struct ChoicesFile: Decodable {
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

struct GameSystem: Decodable {
    let name: String
    let howItChanges: String
    let effects: String
    let sources: [String]
}

struct RelationshipLevel: Decodable {
    let level: Int
    let name: String
    let note: String?
}

struct Decision: Decodable {
    let mission: String
    let chapter: Int
    let options: [DecisionOption]
    let sources: [String]
}

struct DecisionOption: Decodable {
    let choice: String
    let immediate: String
    let longTerm: String
}

struct Ending: Decodable {
    let name: String
    let requirements: String
    let trophies: String
    let sources: [String]
}

struct BestEnding: Decodable {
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

struct Flowchart: Decodable {
    let chapter: Int
    let nodes: [FlowNode]
    let edges: [FlowEdge]
}

struct FlowNode: Decodable, Identifiable {
    let id: String
    let label: String
    let kind: String
}

struct FlowEdge: Decodable {
    let from: String
    let to: String
    let label: String?
}

struct MapIndex: Decodable {
    let source: String
    let sourceUrl: String
    let license: String
    let iconBase: String?
    let tiles: MapTiles
    let layers: [MapLayerInfo]

    /// The source map's own marker symbol for a layer (loaded from GTAVIMap like the screenshots).
    func iconURL(_ layer: MapLayerInfo) -> URL? {
        guard let base = iconBase, let icon = layer.icon else { return nil }
        return URL(string: base + icon + ".png")
    }
}

struct MapTiles: Decodable {
    let day: String
    let night: String
}

struct MapLayerInfo: Decodable, Identifiable {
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
}

struct MapFile: Decodable {
    let layers: [MapLayer]
}

struct MapLayer: Decodable {
    let key: String
    let points: [MapPoint]
}

/// x/y are normalized to the map square (0...1, y pointing south).
struct MapPoint: Decodable {
    let id: String?
    /// Id of the matching checklist entry (same object); ticks are shared.
    let item: String?
    let title: String?
    let x: Double
    let y: Double
    let desc: String?
    let code: String?
    let images: [String]?
}

struct GameData {
    let manifest: Manifest
    let checklist: ChecklistFile
    let itemsByCategory: [String: ItemFile]
    let chapters: ChaptersFile
    let missions: MissionsFile
    let missables: MissablesFile
    let trophies: TrophiesFile
    let choices: ChoicesFile
    let map: MapIndex?
    let mapPoints: [String: [MapPoint]]

    func category(_ id: String) -> ChecklistCategory? { checklist.categories.first { $0.id == id } }

    /// The category's chosen map symbol, else the symbol of its first map layer.
    func iconURL(for category: ChecklistCategory) -> URL? {
        guard let map else { return nil }
        if let icon = category.icon, let base = map.iconBase { return URL(string: base + icon + ".png") }
        return map.layers.first { $0.category == category.id && $0.icon != nil }.flatMap(map.iconURL)
    }

    /// Entries that open up after a mission, and the map layers holding their markers.
    func itemsUnlocked(by mission: Mission) -> [Item] {
        itemsByCategory.values.flatMap(\.items).filter { $0.unlockedBy == mission.id }
    }

    func layers(showing items: Set<String>) -> Set<String> {
        Set(mapPoints.filter { _, points in points.contains { $0.item.map(items.contains) ?? false } }.keys)
    }

    func mission(_ id: String) -> Mission? { missions.missions.first { $0.id == id } }

    func chapterName(_ n: Int?) -> String {
        guard let n else { return "Unknown" }
        return chapters.chapters.first { $0.number == n }?.label ?? "Ch. \(n)"
    }
}

extension MapIndex {
    /// The source splits some layers across two files under one key; treat each key as one layer.
    func mergingDuplicateLayers() -> MapIndex {
        var order: [String] = []
        var merged: [String: MapLayerInfo] = [:]
        for l in layers {
            if let m = merged[l.key] {
                merged[l.key] = MapLayerInfo(key: m.key, name: m.name, group: m.group, groupName: m.groupName,
                                             icon: m.icon ?? l.icon, color: m.color ?? l.color, category: m.category ?? l.category,
                                             collectible: m.collectible || l.collectible, file: m.file, count: m.count + l.count)
            } else {
                order.append(l.key)
                merged[l.key] = l
            }
        }
        return MapIndex(source: source, sourceUrl: sourceUrl, license: license, iconBase: iconBase,
                        tiles: tiles, layers: order.compactMap { merged[$0] })
    }

    /// Everything except wildlife and ordinary vehicle spawns; exotic vehicles stay visible.
    var defaultLayers: Set<String> {
        let exotic: Set<String> = ["native_vehicle_unique", "native_vehicle_cars_super", "native_vehicle_cars_hyper"]
        return Set(layers.filter { l in
            l.group != "wildlife" && (!l.group.hasPrefix("native_vehicle_") || exotic.contains(l.group))
        }.map(\.key))
    }
}
