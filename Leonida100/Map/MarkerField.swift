import Foundation

/// One place on the map that can be selected.
struct MapMarker: Identifiable, Sendable {
    let id: String
    let point: MapPoint
    /// nil for the start of a mission or the place of a missable.
    let layer: MapLayerInfo?
    /// The screen behind such a place.
    var route: Route?

    var position: CGPoint { CGPoint(x: point.x, y: point.y) }

    init(_ point: MapPoint, layer: MapLayerInfo) {
        id = point.id ?? "\(layer.key) \(point.x) \(point.y)"
        self.point = point
        self.layer = layer
    }

    init(_ spot: MapSpot, title: String, route: Route) {
        id = "spot \(title)"
        point = MapPoint(id: nil, title: title, x: spot.x, y: spot.y, desc: spot.label, code: nil, images: nil)
        layer = nil
        self.route = route
    }
}

/// Which markers are shown: whole layers, and single markers of other layers.
struct ShownMarkers: Sendable {
    var layers: Set<String> = []
    var single: [String: Set<String>] = [:]
    private(set) var guide: MapFocus?

    init() {}

    init(own: Set<String>, focus: MapFocus?, data: GameData, chapter: Int? = nil) {
        if case .guide = focus { guide = focus }
        switch focus {
        case .stops(let ids, _) where ids.count == 1, .guide(let ids, _) where ids.count == 1:
            // MapModel draws the one focused pin without clustering it.
            break
        case .stops(let ids, _), .guide(let ids, _), .trip(let ids, _), .tripPreview(let ids, _, _, _):
            for id in ids {
                if let marker = data.marker(id) { single[marker.layer.key, default: []].insert(id) }
            }
        case .category(let id):
            layers = Set((data.map?.layers ?? []).filter { $0.category == id }.map(\.key))
            for item in data.items(in: id) { add(item, data: data) }
        case .item(let id):
            layers = own
            if let item = data.item(id) { add(item, data: data) }
        default:
            layers = own
        }
        switch focus {
        case .category, .item:
            guard let chapter, let homes = single["ogm_safehouses"] else { return }
            layers.remove("ogm_safehouses")
            single["ogm_safehouses"] = homes.filter { ChapterPlan.isHome($0, chapter: chapter) }
        default: break
        }
    }

    private mutating func add(_ item: Item, data: GameData) {
        layers.formUnion(item.layers ?? [])
        for marker in data.markers(of: item) {
            if let id = marker.point.id { single[marker.layer.key, default: []].insert(id) }
        }
    }
}

/// How close the map can go. Markers are prepared once per half zoom step.
enum MapZoom {
    static let range = 9.0...16.5
    static let steps = Array(stride(from: range.lowerBound, through: range.upperBound, by: 0.5))

    static func step(_ zoom: Double) -> Int { min(steps.count - 1, max(0, Int((zoom - range.lowerBound) * 2 + 0.001))) }
    static func scale(_ zoom: Double) -> Double { 256 * pow(2, zoom - 8) }
}

/// Elements sorted into 128 x 128 cells, so a frame only touches what is visible.
struct CellIndex<Element: Sendable>: Sendable {
    let elements: [Element]
    private let starts: [Int32]

    init(_ list: [Element], x: (Element) -> Double, y: (Element) -> Double) {
        let cells = list.map { Self.cell(y($0)) * 128 + Self.cell(x($0)) }
        var starts = [Int32](repeating: 0, count: 128 * 128 + 1)
        for cell in cells { starts[cell + 1] += 1 }
        for i in 1..<starts.count { starts[i] += starts[i - 1] }
        var next = starts, order = [Int](repeating: 0, count: list.count)
        for (i, cell) in cells.enumerated() {
            order[Int(next[cell])] = i
            next[cell] += 1
        }
        elements = order.map { list[$0] }
        self.starts = starts
    }

    private static func cell(_ value: Double) -> Int { min(127, max(0, Int(value * 128))) }

    /// Everything in the cells that `rect` touches.
    func forEach(in rect: CGRect, _ body: (Element) -> Void) {
        let left = Self.cell(rect.minX), right = Self.cell(rect.maxX)
        for row in Self.cell(rect.minY)...Self.cell(rect.maxY) {
            for i in Int(starts[row * 128 + left])..<Int(starts[row * 128 + right + 1]) { body(elements[i]) }
        }
    }
}

/// All shown markers with their clusters for every zoom step. Clusters are made in map space,
/// from fine to coarse, so nothing changes while the map is only moved.
struct MarkerField: Sendable {
    /// A marker (count 1) or a cluster at the mean position of its members.
    struct Node: Sendable {
        var x: Double
        var y: Double
        var count: Int32 = 1
        var found: Int32
        var missed: Int32
        /// First and last member; the ones between hang on `next`.
        var first: Int32
        var last: Int32

        /// Of a single marker.
        var outcome: Playthrough.Outcome { found == 1 ? .done : missed == 1 ? .missed : .open }
    }

    private let layers: [MapLayerInfo]
    private let places: [(layer: Int32, point: Int32)]
    private let next: [Int32]
    private let levels: [CellIndex<Node>]
    private let points: [String: [MapPoint]]

    var isEmpty: Bool { places.isEmpty }

    static let empty = MarkerField(play: nil, shown: ShownMarkers(), hideFound: false)

    init(play: Playthrough?, shown: ShownMarkers, hideFound: Bool, goals: [String: String] = [:]) {
        var layers: [MapLayerInfo] = [], places: [(layer: Int32, point: Int32)] = [], nodes: [Node] = []
        if let play {
            for layer in play.data.map?.layers ?? [] {
                let isWhole = shown.layers.contains(layer.key), single = shown.single[layer.key]
                guard isWhole || single != nil, let list = play.data.points[layer.key] else { continue }
                for (i, point) in list.enumerated() {
                    guard isWhole || point.id.map({ single?.contains($0) == true }) == true else { continue }
                    let outcome = play.isGuideLocationOnly(point, focus: shown.guide) ? .open : play.outcome(at: point, goals: goals)
                    if hideFound && outcome != .open { continue }
                    let index = Int32(places.count)
                    places.append((Int32(layers.count), Int32(i)))
                    nodes.append(Node(x: point.x, y: point.y, found: outcome == .done ? 1 : 0, missed: outcome == .missed ? 1 : 0, first: index, last: index))
                }
                layers.append(layer)
            }
        }
        var next = [Int32](repeating: -1, count: nodes.count), levels: [CellIndex<Node>] = []
        for zoom in MapZoom.steps.reversed() {
            // Leave room for place names and four-digit totals at the state view.
            // Close-up pins still split apart at the same zoom as before.
            let spacing: Double = zoom >= 14 ? 32 : 44 + max(0, 11 - zoom) * 20
            let radius = spacing / MapZoom.scale(zoom)
            // The second round joins clusters whose middles moved together in the first.
            for _ in 0..<2 { nodes = Self.merged(nodes, radius: radius, next: &next) }
            levels.append(CellIndex(nodes, x: \.x, y: \.y))
        }
        self.layers = layers
        self.places = places
        self.next = next
        self.levels = levels.reversed()
        points = play?.data.points ?? [:]
    }

    private static func merged(_ list: [Node], radius: Double, next: inout [Int32]) -> [Node] {
        let nodes = list.sorted { ($0.x, $0.first) < ($1.x, $1.first) }
        var taken = [Bool](repeating: false, count: nodes.count), result: [Node] = []
        for i in nodes.indices where !taken[i] {
            let seed = nodes[i]
            var node = seed, j = i + 1
            while j < nodes.count, nodes[j].x - seed.x <= radius {
                let other = nodes[j]
                if !taken[j], hypot(other.x - seed.x, other.y - seed.y) <= radius {
                    taken[j] = true
                    let share = Double(other.count) / Double(node.count + other.count)
                    node.x += (other.x - node.x) * share
                    node.y += (other.y - node.y) * share
                    node.count += other.count
                    node.found += other.found
                    node.missed += other.missed
                    next[Int(node.last)] = other.first
                    node.last = other.last
                }
                j += 1
            }
            result.append(node)
        }
        return result
    }

    // MARK: - Reading

    func forEach(in rect: CGRect, zoom: Double, _ body: (Node) -> Void) {
        levels[MapZoom.step(zoom)].forEach(in: rect, body)
    }

    func layer(of node: Node) -> MapLayerInfo { layers[Int(places[Int(node.first)].layer)] }
    func marker(of node: Node) -> MapMarker { marker(Int(node.first)) }

    private func marker(_ index: Int) -> MapMarker {
        let place = places[index], layer = layers[Int(place.layer)]
        return MapMarker((points[layer.key] ?? [])[Int(place.point)], layer: layer)
    }

    func members(of node: Node) -> [MapMarker] {
        var result: [MapMarker] = [], index = node.first
        for _ in 0..<node.count {
            result.append(marker(Int(index)))
            index = next[Int(index)]
        }
        return result
    }

    /// Even the closest view shows these members as one.
    func isInseparable(_ node: Node) -> Bool {
        levels[levels.count - 1].elements.contains { $0.first == node.first && $0.count == node.count }
    }

    /// The zoom from which a marker stands alone; the closest one if it never does.
    func zoomShowing(_ marker: MapMarker) -> Double {
        for (level, zoom) in zip(levels, MapZoom.steps) {
            var isAlone = false
            level.forEach(in: CGRect(origin: marker.position, size: .zero)) { node in
                if node.count == 1, node.x == marker.point.x, node.y == marker.point.y { isAlone = true }
            }
            if isAlone { return zoom }
        }
        return MapZoom.range.upperBound
    }
}

/// Where animals live: up to 190,000 points as small dots. Per zoom step only one dot is kept
/// for every few points of screen, which bounds a frame to about 4,000 on a phone.
struct SpawnField: Sendable {
    struct Dot: Sendable {
        let x: Float
        let y: Float
        let layer: UInt16
    }

    let layers: [MapLayerInfo]
    private let levels: [CellIndex<Dot>]

    static let empty = SpawnField([])

    init(_ spawns: [(layer: MapLayerInfo, points: [SpawnPoint])]) {
        layers = spawns.map(\.layer)
        var dots: [Dot] = []
        for (i, spawn) in spawns.enumerated() { dots += spawn.points.map { Dot(x: $0.x, y: $0.y, layer: UInt16(i)) } }
        guard !dots.isEmpty else { levels = []; return }
        var levels: [CellIndex<Dot>] = []
        for zoom in MapZoom.steps.reversed() {
            let cells = MapZoom.scale(zoom) / 9
            var used = Set<Int>()
            let kept = dots.filter { used.insert(Int(Double($0.y) * cells) * 1_000_000 + Int(Double($0.x) * cells)).inserted }
            // Nothing left out: both steps share one copy.
            if kept.count == dots.count, let last = levels.last { levels.append(last); continue }
            dots = kept
            levels.append(CellIndex(dots, x: { Double($0.x) }, y: { Double($0.y) }))
        }
        self.levels = levels.reversed()
    }

    func forEach(in rect: CGRect, zoom: Double, _ body: (Dot) -> Void) {
        if !levels.isEmpty { levels[MapZoom.step(zoom)].forEach(in: rect, body) }
    }
}
