import Foundation

/// The complete, immutable content of the app plus the lookups the screens need.
/// A class, so passing it through hundreds of views costs one pointer.
final class GameData: Sendable {
    /// Newest data format this build understands.
    static let supportedSchema = 1

    let language: AppLanguage
    let text: GameText
    let manifest: Manifest
    let checklist: ChecklistFile
    let chapters: [Chapter]
    let chapterNotes: ChaptersFile
    let missions: [Mission]
    /// The finale does not depend on every branch. Build its path once for checklist rows and map filters.
    let finalePath: [Mission]
    let codeReports: [CodeReport]
    let glitches: [GameGlitch]
    private let glitchByID: [String: GameGlitch]
    private let glitchesByTarget: [String: [GameGlitch]]
    let missables: [Missable]
    let trophies: TrophiesFile
    let choices: ChoicesFile
    let map: MapIndex?
    let mapPlaces: [MapPlace]
    let mapOverview: MapOverview
    /// Points of all layers that are decoded at launch; the rest is in `lazyFiles`.
    let points: [String: [MapPoint]]
    /// Map files that are only decoded once one of their layers is shown (wildlife alone has
    /// 190,000 points), and the folder they are read from.
    let lazyFiles: Set<String>
    let directory: URL

    let movedMarkers: [String: [MovedMarker]]
    private let itemsByCategory: [String: [Item]]
    private let categoryByID: [String: ChecklistCategory]
    private let itemByID: [String: Item]
    private let itemCategory: [String: String]
    private let missionByID: [String: Mission]
    private let missableByID: [String: Missable]
    private let pickupByPin: [String: Missable]
    let hintByPin: [String: String]
    private let trophyByID: [String: Trophy]
    private let layerByKey: [String: MapLayerInfo]
    private let missionsByChapter: [Int: [Mission]]
    private let missionBefore: [String: Mission]
    private let missionAfter: [String: Mission]
    private let missableByQuest: [String: Missable]
    private let decisionsByMission: [String: [Decision]]
    private let missionByLooseDecision: [String: String]
    private let trophiesByMission: [String: [Trophy]]
    let route: StoryRoute
    private let itemsByUnlock: [String: [Item]]
    private let itemsByDeadline: [String: [Item]]
    private let placesByID: [String: Place]
    private let itemByPoint: [String: String]
    /// Entries of the markers that stand for several.
    private let itemsByPoint: [String: [String]]
    private let albumByLayer: [String: Item]

    /// Position of a marker inside `points`.
    private struct Place { let layer: String; let index: Int }

    struct PlacedMarker {
        let layer: MapLayerInfo
        let point: MapPoint
        var position: CGPoint { CGPoint(x: point.x, y: point.y) }
    }

    enum LoadError: Error {
        case broken(file: String, underlying: Error)
        /// The data needs a newer app.
        case newerSchema
    }

    /// Decodes a complete data set. `readFile` returns the raw file (from the bundle, the
    /// cache or a fresh download); it throws when anything required is missing or broken.
    init(directory: URL, language: AppLanguage = .en, readFile: @Sendable (String) throws -> Data) throws {
        self.language = language
        var strings = GameText(translations: [:])
        func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
            do { return try JSONDecoder().decode(type, from: try strings.localized(readFile(name), file: name)) } catch { throw LoadError.broken(file: name, underlying: error) }
        }
        let manifest = try load(Manifest.self, "manifest.json")
        guard manifest.schemaVersion <= Self.supportedSchema else { throw LoadError.newerSchema }
        if language == .de, manifest.files.contains("i18n/de.json") {
            strings = GameText(translations: try load([String: String].self, "i18n/de.json"))
        }
        self.text = strings
        self.manifest = manifest
        self.directory = directory
        checklist = try load(ChecklistFile.self, "checklist.json")
        chapterNotes = try load(ChaptersFile.self, "chapters.json")
        chapters = chapterNotes.chapters
        let story = try load(MissionsFile.self, "missions.json")
        missions = story.missions.sorted { $0.number < $1.number }
        codeReports = story.codeReports ?? []
        // Both texts travel with each report so a new update is never half translated.
        // Older offline bundles and caches need no migration.
        if manifest.files.contains("glitches.json") {
            do {
                let file = try JSONDecoder().decode(GlitchesFile.self, from: readFile("glitches.json"))
                glitches = file.glitches.map { $0.localized(language) }
            } catch { throw LoadError.broken(file: "glitches.json", underlying: error) }
        } else {
            glitches = []
        }
        glitchByID = Self.index(glitches, by: \.id)
        var reports: [String: [GameGlitch]] = [:]
        for note in glitches {
            var linked = Set(note.targets + note.pins)
            if let gate = note.afterMission { linked.insert(gate) }
            for id in linked { reports[id, default: []].append(note) }
        }
        glitchesByTarget = reports
        missables = try load(MissablesFile.self, "missables.json").missables
        trophies = try load(TrophiesFile.self, "trophies.json")
        choices = try load(ChoicesFile.self, "choices.json")
        mapPlaces = manifest.files.contains("places.json") ? try load(PlacesFile.self, "places.json").places : []

        var moved: [String: [MovedMarker]] = [:]
        var items: [String: [Item]] = [:], allItems: [Item] = []
        for name in manifest.files where name.hasPrefix("items/") {
            let file = try load(ItemFile.self, name)
            moved[file.category] = file.movedMarkers
            items[file.category] = file.items
            allItems += file.items
        }
        movedMarkers = moved
        itemsByCategory = items

        // Map: decode every file with a layer that is visible by default or tied to the
        // checklist; the others wait until they are needed.
        let index = manifest.files.contains("map/index.json") ? try load(MapIndex.self, "map/index.json") : nil
        map = index?.mergingDuplicateLayers()
        let mapFiles = Set(manifest.files.filter { $0.hasPrefix("map/") && $0 != "map/index.json" })
        let lazy = mapFiles.filter { file in
            let inFile = (index?.layers ?? []).filter { $0.file == file }
            return !inFile.isEmpty && inFile.allSatisfy(\.isWildlife)
        }
        lazyFiles = lazy
        var points: [String: [MapPoint]] = [:]
        for name in mapFiles.subtracting(lazy).sorted() {
            for layer in try load(MapFile<MapPoint>.self, name).layers {
                // Preserve coordinates and code strings directly from the source decoder.
                let localized = strings.translations.isEmpty ? layer.points : layer.points.map { pin in
                    MapPoint(id: pin.id, title: pin.title.map { strings($0) }, x: pin.x, y: pin.y,
                             desc: pin.desc.map { strings($0) }, code: pin.code, codeStatus: pin.codeStatus, hintCodes: pin.hintCodes, images: pin.images)
                }
                points[layer.key, default: []] += localized
            }
        }
        self.points = points
        mapOverview = MapOverview(points: points)

        // Lookups. Ids are unique (checked in the data repository); on a clash the first wins.
        missionsByChapter = Dictionary(grouping: missions, by: \.chapter)
        let previous = Dictionary(zip(missions.dropFirst().map(\.id), missions), uniquingKeysWith: { a, _ in a })
        missionBefore = previous
        missionAfter = Dictionary(zip(missions.map(\.id), missions.dropFirst()), uniquingKeysWith: { a, _ in a })
        missableByQuest = Dictionary(missables.flatMap { m in (m.quests ?? []).map { ($0, m) } }, uniquingKeysWith: { a, _ in a })
        decisionsByMission = Dictionary(grouping: choices.decisions.filter { $0.missionId != nil }, by: { $0.missionId ?? "" })
        var latest: [Int: Mission] = [:], loose: [String: String] = [:]
        for decision in choices.decisions {
            if let mission = missions.first(where: { $0.id == decision.missionId }) {
                if mission.number > latest[decision.chapter]?.number ?? 0 { latest[decision.chapter] = mission }
            } else {
                loose[decision.id] = (latest[decision.chapter] ?? missions.first { $0.chapter == decision.chapter })?.id
            }
        }
        missionByLooseDecision = loose
        trophiesByMission = Dictionary(grouping: trophies.trophies.filter { $0.autoEarn?.missions?.isEmpty == false }, by: { $0.autoEarn?.missions?.last ?? "" })
        route = StoryRoute(chapters: chapters)
        categoryByID = Self.index(checklist.categories, by: \.id)
        let byID = Self.index(missions, by: \.id)
        missionByID = byID
        finalePath = Self.path(to: missions.last, missions: missions, byID: byID, previous: previous)
        missableByID = Self.index(missables, by: \.id)
        pickupByPin = Dictionary(missables.compactMap { m in m.missionPickup.map { ($0, m) } }, uniquingKeysWith: { first, _ in first })
        trophyByID = Self.index(trophies.trophies, by: \.id)
        let layerByKey = Self.index(map?.layers ?? [], by: \.key)
        self.layerByKey = layerByKey
        itemByID = Self.index(allItems, by: \.id)
        let itemCategory = Dictionary(items.flatMap { category, list in list.map { ($0.id, category) } }, uniquingKeysWith: { a, _ in a })
        self.itemCategory = itemCategory
        itemsByUnlock = Dictionary(grouping: allItems.filter { $0.unlockedBy != nil }, by: { $0.unlockedBy ?? "" })
        itemsByDeadline = Dictionary(grouping: allItems.filter { $0.availableUntil != nil }, by: { $0.availableUntil ?? "" })

        // Entries list their markers. A marker shares its tick with the entry it stands for: the only one, or
        // the only one of its layer's category. The others host several (a shooting range has 18 challenges).
        var owners: [String: [String]] = [:]
        for item in allItems {
            for id in item.points ?? [] { owners[id, default: []].append(item.id) }
        }
        var position: [String: Place] = [:], owner: [String: String] = [:]
        for (key, list) in points {
            let category = layerByKey[key]?.category
            for (i, point) in list.enumerated() {
                guard let id = point.id else { continue }
                position[id] = Place(layer: key, index: i)
                guard let all = owners[id] else { continue }
                let own = all.count == 1 ? all : all.filter { itemCategory[$0] == category }
                if own.count == 1 { owner[id] = own[0] }
            }
        }
        placesByID = position
        itemByPoint = owner
        itemsByPoint = owners.filter { owner[$0.key] == nil }
        var hints: [String: String] = [:]
        for mission in missions {
            for reminder in mission.finishReminders ?? [] {
                guard let pin = reminder.pin, mission.guidePoints?.contains(pin) == true,
                      mission.missables?.contains(reminder.hint) == true,
                      owners[pin] == nil, pickupByPin[pin] == nil else { continue }
                hints[pin] = mission.hintID(reminder.hint)
            }
        }
        hintByPin = hints
        let whole = allItems.filter { $0.layers?.count == 1 && ($0.points ?? []).isEmpty }
        albumByLayer = Dictionary(grouping: whole, by: { $0.layers?.first ?? "" }).compactMapValues { $0.count == 1 ? $0[0] : nil }
    }

    private static func index<T>(_ list: [T], by key: KeyPath<T, String>) -> [String: T] {
        Dictionary(list.map { ($0[keyPath: key], $0) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Lookups

    func category(_ id: String?) -> ChecklistCategory? { id.flatMap { categoryByID[$0] } }
    func items(in category: String) -> [Item] { itemsByCategory[category] ?? [] }
    func item(_ id: String) -> Item? { itemByID[id] }
    func category(ofItem id: String) -> ChecklistCategory? { category(itemCategory[id]) }
    func mission(_ id: String?) -> Mission? { id.flatMap { missionByID[$0] } }
    func glitch(_ id: String) -> GameGlitch? { glitchByID[id] }
    func glitches(for id: String) -> [GameGlitch] { glitchesByTarget[id] ?? [] }
    func missable(_ id: String) -> Missable? { missableByID[id] }
    func missionPickup(at id: String) -> Missable? { pickupByPin[id] }
    /// The missable that describes what happens if this side quest is not done in time.
    func missable(quest id: String) -> Missable? { missableByQuest[id] }
    func trophy(_ id: String) -> Trophy? { trophyByID[id] }
    func layer(_ key: String?) -> MapLayerInfo? { key.flatMap { layerByKey[$0] } }
    func chapter(_ number: Int?) -> Chapter? { chapters.first { $0.number == number } }

    func missions(in chapter: Int) -> [Mission] { missionsByChapter[chapter] ?? [] }
    func mission(after mission: Mission) -> Mission? { missionAfter[mission.id] }
    func mission(before mission: Mission) -> Mission? { missionBefore[mission.id] }

    func path(to mission: Mission) -> [Mission] {
        if mission.id == missions.last?.id { return finalePath }
        return Self.path(to: mission, missions: missions, byID: missionByID, previous: missionBefore)
    }

    private static func path(to mission: Mission?, missions: [Mission], byID: [String: Mission], previous: [String: Mission]) -> [Mission] {
        guard let mission else { return [] }
        var found: Set<String> = [], open = [mission]
        while let next = open.popLast() {
            guard found.insert(next.id).inserted else { continue }
            if let required = next.requires { open += required.compactMap { byID[$0] } }
            else if let before = previous[next.id] { open.append(before) }
        }
        return missions.filter { found.contains($0.id) }
    }

    /// Entries (side quests, shops, collectibles ...) that open after a mission or end with it.
    func itemsUnlocked(by mission: Mission) -> [Item] { itemsByUnlock[mission.id] ?? [] }
    func itemsEnding(with mission: Mission) -> [Item] { itemsByDeadline[mission.id] ?? [] }
    func decisions(in mission: Mission) -> [Decision] { decisionsByMission[mission.id] ?? [] }
    /// The decisions of a chapter in story order.
    func decisions(in chapter: Int) -> [Decision] {
        choices.decisions.filter { $0.chapter == chapter }.map { (decision: $0, number: mission(of: $0)?.number ?? 0) }.enumerated()
            .sorted { ($0.element.number, $0.offset) < ($1.element.number, $1.offset) }.map(\.element.decision)
    }
    /// The mission a decision belongs to; one outside the story missions follows the one before it in the data, else the first of its chapter.
    func mission(of decision: Decision) -> Mission? { mission(decision.missionId) ?? mission(missionByLooseDecision[decision.id]) }
    /// The mission a sign of a flowchart belongs to. Without any it counts as the last of the chapter, so that it never shows too early.
    func mission(of node: FlowNode, in chart: Flowchart) -> Mission? {
        mission(node.mission) ?? node.number.flatMap { number in missions.first { $0.number == number } } ?? missions(in: chart.chapter).last
    }
    func trophies(earnedBy mission: Mission) -> [Trophy] { trophiesByMission[mission.id] ?? [] }

    /// The checklist entry a marker stands for.
    func item(of point: MapPoint) -> Item? { point.id.flatMap(entry(ofMarker:)) }
    func entry(ofMarker id: String) -> Item? { itemByPoint[id].flatMap { itemByID[$0] } }
    /// The entries of a marker that stands for several: the races of a meet, the weapons of a store.
    func items(at point: MapPoint) -> [Item] { point.id.flatMap { itemsByPoint[$0] }?.compactMap { itemByID[$0] } ?? [] }

    /// Ticked through its entry, once all of its entries are, or as the marker it is.
    func isFound(_ point: MapPoint, checked: Set<String>) -> Bool {
        guard let id = point.id else { return false }
        if let m = pickupByPin[id], checked.contains(m.id) { return true }
        if let hint = hintByPin[id], checked.contains(hint) { return true }
        if let item = itemByPoint[id] { return checked.contains(item) }
        return itemsByPoint[id]?.allSatisfy(checked.contains) ?? checked.contains(id)
    }

    /// Whether place and directions of an entry fit this marker of it. They do not for one copy of a magazine among many.
    func describes(_ item: Item, _ point: MapPoint) -> Bool {
        markers(of: item).allSatisfy { hypot($0.point.x - point.x, $0.point.y - point.y) * MapDistance.metres < 500 }
    }

    /// The nearest town or district on the map, if there is one within 2.5 km.
    func nearestName(to point: MapPoint) -> String? {
        let named = mapPlaces.filter { ["town", "district", "place"].contains($0.kind) }
            .map { (name: $0.name, metres: hypot($0.x - point.x, $0.y - point.y) * MapDistance.metres) }
            .min { $0.metres < $1.metres }
        return named.flatMap { $0.metres < 2500 ? ui("Near %@", $0.name) : nil }
    }

    /// The entry a whole layer stands for (a card album), unless several share it (races on one track).
    func album(_ layer: MapLayerInfo) -> Item? { albumByLayer[layer.key] }

    func marker(_ id: String) -> PlacedMarker? {
        guard let place = placesByID[id], let layer = layerByKey[place.layer], let list = points[place.layer] else { return nil }
        return PlacedMarker(layer: layer, point: list[place.index])
    }

    /// Markers of one entry (not the whole layers of sets and species).
    func markers(of item: Item) -> [PlacedMarker] {
        (item.points ?? []).compactMap(marker)
    }

    /// Layers showing the given entries, for a map that is limited to them.
    func layers(showing items: Set<String>) -> Set<String> {
        items.reduce(into: Set<String>()) { result, id in result.formUnion((itemByID[id]?.points ?? []).compactMap { placesByID[$0]?.layer }) }
    }


    // MARK: - Map symbols

    func iconURL(_ layer: MapLayerInfo) -> URL? { symbolURL(layer.icon) }

    /// The category's chosen map symbol, else the symbol of its first map layer.
    func iconURL(_ category: ChecklistCategory) -> URL? {
        symbolURL(category.icon ?? map?.layers.first { $0.category == category.id && $0.icon != nil }?.icon)
    }

    private func symbolURL(_ name: String?) -> URL? {
        guard let name, let base = map?.iconBase else { return nil }
        return URL(string: base + name + ".png")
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
        return Set(layers.filter { !$0.isWildlife && (!$0.isVehicleSpawn || exotic.contains($0.group)) }.map(\.key))
    }
}
