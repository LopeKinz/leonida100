import SwiftUI
import UIKit

/// Draws what every map view shares: tiles, the story road, names. All of it works for any
/// camera, so the big map, the hero and the small previews look the same.
@MainActor
enum MapArt {
    // MARK: - Tiles

    /// Draws the tiles for a camera and asks for the missing ones. Coarser tiles fill the gaps meanwhile.
    static func tiles(_ context: GraphicsContext, size: CGSize, camera: MapCamera, store: TileStore, data: GameData, isDay: Bool) {
        let sharp = TileGrid.sharpLevel(for: camera.zoom)
        let base = TileGrid.levels.lowerBound
        // Request the whole state first. It covers the next pan and all intermediate zooms.
        let root = TileStore.Tile(z: base, x: TileGrid.base, y: TileGrid.base)
        if store.image(root) == nil { store.request(root) }
        var missing = false
        let fine = tiles(at: sharp, size: size, camera: camera).map { tile, rect -> (UIImage?, CGRect) in
            let image = store.image(tile)
            if image == nil { missing = true; store.request(tile) }
            return (image, rect)
        }
        if missing {
            overview(context, size: size, camera: camera, store: store, data: data, isDay: isDay)
            // Reuse every available parent, including an adjacent zoom saved on an earlier visit.
            for level in max(base, sharp - 5)..<sharp {
                var coarse = context
                if level < sharp - 3 { coarse.opacity = 0.48 }
                for (tile, rect) in tiles(at: level, size: size, camera: camera) {
                    if let image = store.image(tile) { coarse.draw(Image(uiImage: image), in: rect) }
                    else if level == sharp - 2 || level == sharp - 4 { store.request(tile) }
                }
            }
        }
        for (image, rect) in fine { if let image { context.draw(Image(uiImage: image), in: rect) } }
    }

    private static func overview(_ context: GraphicsContext, size: CGSize, camera: MapCamera, store: TileStore, data: GameData, isDay: Bool) {
        if let backdrop = store.overview(data) {
            var glow = context.resolve(Image(uiImage: backdrop).renderingMode(.template))
            glow.shading = .color(isDay ? .well : .go)
            let origin = camera.screen(0, 0, in: size)
            var layer = context
            layer.opacity = 0.62
            layer.draw(glow, in: CGRect(origin: origin, size: CGSize(width: camera.scale, height: camera.scale)))
        }
        let spacing = MapOverview.gridStep(for: camera) * camera.scale
        let origin = camera.screen(0, 0, in: size)
        var grid = Path()
        for x in stride(from: origin.x.truncatingRemainder(dividingBy: spacing), to: size.width, by: spacing) {
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: size.height))
        }
        for y in stride(from: origin.y.truncatingRemainder(dividingBy: spacing), to: size.height, by: spacing) {
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.stroke(grid, with: .color(Color.ink.opacity(0.13)), lineWidth: 0.7)
    }

    private static func tiles(at level: Int, size: CGSize, camera: MapCamera) -> [(TileStore.Tile, CGRect)] {
        guard let grid = TileGrid(camera: camera, size: size, level: level) else { return [] }
        let n = 1 << (level - TileGrid.levels.lowerBound)
        // Shared edges on whole pixels, otherwise hairlines show between the tiles.
        func edge(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x * 3).rounded() / 3, y: (p.y * 3).rounded() / 3) }
        var result: [(TileStore.Tile, CGRect)] = []
        for y in grid.rows {
            for x in grid.columns {
                let a = edge(camera.screen(Double(x) / Double(n), Double(y) / Double(n), in: size))
                let b = edge(camera.screen(Double(x + 1) / Double(n), Double(y + 1) / Double(n), in: size))
                result.append((TileStore.Tile(z: level, x: TileGrid.base * n + x, y: TileGrid.base * n + y),
                               CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)))
            }
        }
        return result
    }

    // MARK: - Road

    /// The story road: driven part lit, the rest dashed, a numbered stop per chapter and the player's arrow.
    static func road(_ context: GraphicsContext, size: CGSize, camera: MapCamera, route: StoryRoute, progress: Double, width: CGFloat = 5.5) {
        let cut = route.cut(at: progress)
        func path(_ points: [CGPoint]) -> Path {
            Path { path in path.addLines(points.map { camera.screen($0, in: size) }) }
        }
        let ahead = cut.ahead.map(path), driven = cut.driven.map(path)
        let round = { (width: CGFloat) in StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        for piece in ahead + driven { context.stroke(piece, with: .color(.well), style: round(width + 4.5)) }
        for piece in ahead {
            context.stroke(piece, with: .color(.road), style: round(width))
            context.stroke(piece, with: .color(.ink.opacity(0.55)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
        }
        for piece in driven { context.stroke(piece, with: .color(.go), style: round(width)) }

        let chapter = Int(progress)
        for stop in route.stops {
            let center = camera.screen(stop.point, in: size)
            context.fill(circle(center, 12.5), with: .color(.well))
            context.fill(circle(center, 10), with: .color(stop.chapter < chapter ? .go : stop.chapter == chapter ? .caution : .ink))
            context.draw(Text(stop.chapter == 0 ? "P" : "\(stop.chapter)").font(.system(size: 13, weight: .heavy)).foregroundStyle(Color.inkOnColor), at: center)
        }
        if let position = cut.position { puck(context, at: camera.screen(position.point, in: size), heading: position.heading) }
    }

    /// The player: a sand arrow pointing down the road.
    static func puck(_ context: GraphicsContext, at point: CGPoint, heading: Double) {
        var context = context
        context.translateBy(x: point.x, y: point.y)
        context.rotate(by: .radians(heading))
        let arrow = Path { path in
            path.addLines([CGPoint(x: 15, y: 0), CGPoint(x: -11, y: -11), CGPoint(x: -5.5, y: 0), CGPoint(x: -11, y: 11)])
            path.closeSubpath()
        }
        context.stroke(arrow, with: .color(.well), style: StrokeStyle(lineWidth: 6, lineJoin: .round))
        context.fill(arrow, with: .color(.caution))
    }

    /// A place that a small map is about; small when there are many of them.
    static func pin(_ context: GraphicsContext, at point: CGPoint, isSmall: Bool = false) {
        if !isSmall { context.fill(circle(point, 18), with: .color(.caution.opacity(0.28))) }
        context.fill(circle(point, isSmall ? 6.5 : 11.5), with: .color(.well))
        context.fill(circle(point, isSmall ? 4.5 : 8.5), with: .color(.caution))
    }

    static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    // MARK: - Names

    /// Names in atlas lettering: heavy sans for towns, italic serif for nature and water. None lies on a disc, the road or
    /// another name. With a road its stops are named first, the next one before all others.
    /// `areas`: the parts of the frame where names may stand, nil = everywhere.
    static func names(_ context: GraphicsContext, size: CGSize, camera: MapCamera, places: [MapPlace], discs: [MapDisc],
                      road: StoryRoute? = nil, progress: Double = 0, areas: [CGRect]? = nil) {
        let discs = discs.map { $0.seen(by: camera, in: size) }
        var layout = NameLayout(line: road.map { line($0, camera: camera, size: size) } ?? [], areas: areas)
        let stops = road?.stops ?? [], next = min(stops.count - 1, Int(progress) + 1)
        for i in stops.indices.sorted(by: { ($0 == next ? -1 : $0) < ($1 == next ? -1 : $1) }) {
            let stop = MapPlace(name: stops[i].label, x: stops[i].point.x, y: stops[i].point.y, kind: "town", zoom: 0), box = box(stop)
            // Beside its disc, a little further off where the arrow stands on it. The next one is named wherever there is room.
            var ways: [CGSize] = []
            for gap in [CGFloat(14), 20] {
                let x = box.width / 2 + gap, y = box.height / 2 + gap
                ways += [CGSize(width: -x, height: 0), CGSize(width: x, height: 0), CGSize(width: 0, height: y), CGSize(width: 0, height: -y)]
            }
            if i == next { ways += nearby }
            layout.add(stop, box: box, at: camera.screen(stops[i].point, in: size), ways: ways, discs: discs)
        }
        let named = Set(stops.map(\.label))
        for place in places.sorted(by: { rank($0) < rank($1) }) where place.zoom <= camera.zoom && !named.contains(place.name) {
            let box = box(place)
            // On the spot, else just above or below it.
            let ways = [0, -box.height, box.height].map { CGSize(width: 0, height: $0) }
            layout.add(place, box: box, at: camera.screen(place.x, place.y, in: size), ways: ways, discs: discs)
        }
        draw(layout.names, context, size: size)
    }

    /// The big map lays its names out once per eighth of a zoom step, see `placeNames`.
    static func nameStep(_ zoom: Double) -> Int { Int((zoom + 0.0005) * 8) }

    /// Room for the names of the big map: on their places, or as near as its markers and the other `discs` allow. Decided for the
    /// whole map and the middle of a step, not for what is visible, so no name moves or flickers while panning.
    static func placeNames(_ places: [MapPlace], beside field: MarkerField, discs: [MapDisc], step: Int) -> [PlacedName] {
        let camera = MapCamera(x: 0, y: 0, zoom: (Double(step) + 0.5) / 8), scale = camera.scale
        let discs = discs.map { $0.seen(by: camera, in: .zero) }
        // Names rather stay where even a small iPhone shows them complete in the view of the whole state.
        let half: Double = max(184, 0.236 * scale)
        let middle = CGRect(x: MapCamera.wholeState.x * scale - half, y: 0, width: half * 2, height: scale)
        var layout = NameLayout(), result: [PlacedName] = []
        for place in places.sorted(by: { rank($0) < rank($1) }) where nameStep(place.zoom) <= step {
            let box = box(place), spot = camera.screen(place.x, place.y, in: .zero)
            // Only the markers that the name could meet.
            let x = (box.width / 2 + 110) / scale, y = (box.height / 2 + 90) / scale
            var near = discs
            field.forEach(in: CGRect(x: place.x - x, y: place.y - y, width: x * 2, height: y * 2), zoom: camera.zoom) { node in
                near.append(MapDisc(center: CGPoint(x: node.x, y: node.y), radius: node.clearance).seen(by: camera, in: .zero))
            }
            var taken: CGRect?
            for areas: [CGRect]? in [[middle], nil] where taken == nil {
                layout.areas = areas
                taken = layout.add(place, box: box, at: spot, ways: nearby, discs: near)
            }
            if let taken { result.append(PlacedName(place: place, box: taken.offsetBy(dx: -spot.x, dy: -spot.y))) }
        }
        return result
    }

    /// The names of the big map as `placeNames` has laid them out: each box is seen from its place.
    static func names(_ context: GraphicsContext, size: CGSize, camera: MapCamera, placed: [PlacedName], isDay: Bool) {
        var names: [PlacedName] = []
        for name in placed where name.place.zoom <= camera.zoom {
            let spot = camera.screen(name.place.x, name.place.y, in: size)
            names.append(PlacedName(place: name.place, box: name.box.offsetBy(dx: spot.x, dy: spot.y)))
        }
        draw(names, context, size: size, isDay: isDay)
    }

    /// The tints are made for the night map and too close to the day map's own colours.
    private static func draw(_ names: [PlacedName], _ context: GraphicsContext, size: CGSize, isDay: Bool = false) {
        let screen = CGRect(origin: .zero, size: size).insetBy(dx: -6, dy: -6)
        let visible = names.filter { $0.box.intersects(screen) }
        guard !visible.isEmpty else { return }
        var halo = context
        halo.addFilter(.shadow(color: .page, radius: 1.5))
        halo.addFilter(.shadow(color: .page.opacity(0.9), radius: 3))
        halo.drawLayer { layer in
            for name in visible {
                let look = look(name.place.kind)
                layer.draw(Text(name.place.name).font(look.font).foregroundStyle(isDay ? .ink : look.color), at: CGPoint(x: name.box.midX, y: name.box.midY))
            }
        }
    }

    /// Points along the road, close enough together that no name slips in between.
    private static func line(_ road: StoryRoute, camera: MapCamera, size: CGSize) -> [CGPoint] {
        road.legs.flatMap { leg -> [CGPoint] in
            let points = leg.map { camera.screen($0, in: size) }
            return zip(points, points.dropFirst()).flatMap { a, b -> [CGPoint] in
                let steps = max(1, Int(StoryRoute.distance(a, b) / 8))
                return (0...steps).map { i in
                    let t = CGFloat(i) / CGFloat(steps)
                    return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                }
            }
        }
    }

    private static func rank(_ place: MapPlace) -> Int { ["city", "town", "water", "nature", "district"].firstIndex(of: place.kind) ?? 9 }

    /// `measure` is the same font for UIKit; the serif needs hardly less room than the system font.
    private static func look(_ kind: String) -> (font: Font, measure: UIFont, color: Color) {
        switch kind {
        case "city": return (.system(size: 18, weight: .heavy).width(.condensed), .systemFont(ofSize: 18, weight: .heavy, width: .condensed), .ink)
        case "town": return (.system(size: 14.5, weight: .bold).width(.condensed), .systemFont(ofSize: 14.5, weight: .bold, width: .condensed), .ink)
        case "nature": return (.system(size: 14, weight: .medium, design: .serif).italic(), .systemFont(ofSize: 14, weight: .medium), Color(hex: 0xA9E3CF))
        case "water": return (.system(size: 14, weight: .medium, design: .serif).italic(), .systemFont(ofSize: 14, weight: .medium), Color(hex: 0xA7B6FF))
        default: return (.system(size: 12.5, weight: .semibold), .systemFont(ofSize: 12.5, weight: .semibold), .inkSecondary)
        }
    }

    private static var boxes: [String: CGSize] = [:]

    /// The size of a name, with two points of air at its ends. Measured only once.
    private static func box(_ place: MapPlace) -> CGSize {
        let key = place.kind + place.name
        if let box = boxes[key] { return box }
        let size = NSAttributedString(string: place.name, attributes: [.font: look(place.kind).measure]).size(), box = CGSize(width: size.width + 4, height: size.height)
        boxes[key] = box
        return box
    }

    /// Where a name may go: its own place, then everything within 60 points (75 to the sides), nearest first.
    private static let nearby: [CGSize] = {
        func length(_ way: CGSize) -> CGFloat { hypot(way.width * 0.8, way.height) }
        var ways: [CGSize] = []
        for x in stride(from: -80.0, through: 80, by: 10) {
            for y in stride(from: -60.0, through: 60, by: 6) { ways.append(CGSize(width: x, height: y)) }
        }
        return ways.filter { length($0) <= 60 }.sorted { length($0) < length($1) }
    }()
}

/// Something round that names keep clear of.
struct MapDisc {
    let center: CGPoint
    let radius: CGFloat

    /// From a place on the map to one in the frame.
    func seen(by camera: MapCamera, in size: CGSize) -> MapDisc { MapDisc(center: camera.screen(center, in: size), radius: radius) }

    func touches(_ box: CGRect) -> Bool {
        let x = min(max(center.x, box.minX), box.maxX), y = min(max(center.y, box.minY), box.maxY)
        return hypot(center.x - x, center.y - y) < radius
    }
}

/// A name that has found room.
struct PlacedName {
    let place: MapPlace
    let box: CGRect
}

private extension MarkerField.Node {
    /// Half the width of its image (`MarkerSprites`) and two points of air.
    var clearance: CGFloat {
        switch count {
        case 1: return 19
        case ..<10: return 20
        case ..<100: return 21
        case ..<1000: return 24
        default: return 27
        }
    }
}

/// Finds room for names: no two overlap, none lies on the road or a disc.
private struct NameLayout {
    private(set) var names: [PlacedName] = []
    var line: [CGPoint] = []
    var areas: [CGRect]?

    /// Takes the first way from the spot that leads to free ground, or leaves the name out.
    @discardableResult
    mutating func add(_ place: MapPlace, box size: CGSize, at spot: CGPoint, ways: [CGSize], discs: [MapDisc]) -> CGRect? {
        // There can be hundreds of ways, so everything out of reach goes first.
        let reach = CGRect(origin: spot, size: .zero).insetBy(dx: -size.width - 100, dy: -size.height - 80)
        let discs = discs.filter { $0.touches(reach) }, names = names.filter { $0.box.intersects(reach) }, line = line.filter { reach.contains($0) }
        for way in ways {
            let box = CGRect(x: spot.x + way.width - size.width / 2, y: spot.y + way.height - size.height / 2, width: size.width, height: size.height)
            if discs.contains(where: { $0.touches(box) }) || names.contains(where: { $0.box.intersects(box) }) { continue }
            // The road is 10 points wide.
            let wide = box.insetBy(dx: -4, dy: -3)
            if line.contains(where: { wide.contains($0) }) { continue }
            // Corner by corner, because for a whole box `contains` stumbles over rounding.
            let first = CGPoint(x: box.minX, y: box.minY), last = CGPoint(x: box.maxX, y: box.maxY)
            if let areas, !areas.contains(where: { $0.contains(first) && $0.contains(last) }) { continue }
            self.names.append(PlacedName(place: place, box: box))
            return box
        }
        return nil
    }
}

/// The night map without any marks on it.
struct TileLayer: View {
    let data: GameData
    let camera: MapCamera
    var isDay = false

    var body: some View {
        if let tiles = data.map?.tiles, let url = Net.loadable(isDay ? tiles.day : tiles.night) {
            let store = TileStore.shared(url), revision = store.revision
            Canvas { context, size in
                _ = revision
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(isDay ? Color(hex: 0x549CB4) : .page))
                MapArt.tiles(context, size: size, camera: camera, store: store, data: data, isDay: isDay)
            }
        } else {
            Color.page
        }
    }
}
