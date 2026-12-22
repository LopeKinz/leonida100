import SwiftUI
import UIKit

/// Draws what every map view shares: tiles, the story road, names. All of it works for any
/// camera, so the big map, the hero and the small previews look the same.
@MainActor
enum MapArt {
    // MARK: - Tiles

    /// Draws the tiles for a camera and asks for the missing ones. Coarser tiles fill the gaps meanwhile.
    static func tiles(_ context: GraphicsContext, size: CGSize, camera: MapCamera, store: TileStore) {
        let sharp = TileGrid.sharpLevel(for: camera.zoom)
        var missing = false
        let fine = tiles(at: sharp, size: size, camera: camera).map { tile, rect -> (UIImage?, CGRect) in
            let image = store.image(tile)
            if image == nil { missing = true; store.request(tile) }
            return (image, rect)
        }
        if missing {
            for level in [sharp - 4, sharp - 2] where level >= TileGrid.levels.lowerBound {
                for (tile, rect) in tiles(at: level, size: size, camera: camera) {
                    if let image = store.image(tile) { context.draw(Image(uiImage: image), in: rect) } else { store.request(tile) }
                }
            }
        }
        for (image, rect) in fine { if let image { context.draw(Image(uiImage: image), in: rect) } }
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

    /// The one place a small map is about.
    static func pin(_ context: GraphicsContext, at point: CGPoint) {
        context.fill(circle(point, 18), with: .color(.caution.opacity(0.28)))
        context.fill(circle(point, 11.5), with: .color(.well))
        context.fill(circle(point, 8.5), with: .color(.caution))
    }

    static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    // MARK: - Names

    /// Names in atlas lettering: heavy sans for towns, italic serif for nature and water. Which
    /// names fit is decided on the whole map, not on the visible part, so none flickers while panning.
    /// The tints are made for the night map and too close to the day map's own colours.
    /// With a road its stops are named first, the next one before all others, inside `bounds`.
    static func names(_ context: GraphicsContext, size: CGSize, camera: MapCamera, places: [MapPlace], avoiding: [CGPoint] = [],
                      road: StoryRoute? = nil, progress: Double = 0, bounds: CGRect = .zero, isDay: Bool = false) {
        var layout = NameLayout(avoiding: (avoiding + (road?.cut(at: progress).position.map { [$0.point] } ?? [])).map { camera.screen($0, in: size) },
                                line: road.map { line($0, camera: camera, size: size) } ?? [])
        let stops = road?.stops ?? [], next = min(stops.count - 1, Int(progress) + 1)
        for stop in stops.indices.sorted(by: { ($0 == next ? -1 : $0) < ($1 == next ? -1 : $1) }).map({ stops[$0] }) {
            let look = look("town"), box = CGSize(width: CGFloat(stop.label.count) * look.size * 0.5 + 6, height: look.size + 5)
            let p = camera.screen(stop.point, in: size), x = box.width / 2 + 15, y = box.height / 2 + 15
            let around = [(-x, 0), (x, 0), (0, y), (0, -y), (7 - x, -16), (x - 7, -16), (7 - x, 16), (x - 7, 16)]
            layout.add(stop.label, kind: "town", size: box, at: around.map { CGPoint(x: p.x + $0.0, y: p.y + $0.1) }, inside: bounds)
        }
        let named = Set(stops.map(\.label))
        for place in places.sorted(by: { rank($0) < rank($1) }) where place.zoom <= camera.zoom && !named.contains(place.name) {
            let look = look(place.kind), p = camera.screen(place.x, place.y, in: size)
            let box = CGSize(width: CGFloat(place.name.count) * look.size * 0.52 + 8, height: look.size + 8)
            // On the spot, else just below or above it.
            layout.add(place.name, kind: place.kind, size: box, at: [0, box.height, -box.height].map { CGPoint(x: p.x, y: p.y + $0) })
        }
        let screen = CGRect(origin: .zero, size: size).insetBy(dx: -80, dy: -30)
        let visible = layout.names.filter { screen.contains($0.center) }
        guard !visible.isEmpty else { return }
        var halo = context
        halo.addFilter(.shadow(color: .page, radius: 1.5))
        halo.addFilter(.shadow(color: .page.opacity(0.9), radius: 3))
        halo.drawLayer { layer in
            for name in visible {
                let look = look(name.kind)
                layer.draw(Text(name.text).font(look.font).foregroundStyle(isDay ? .ink : look.color), at: name.center)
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

    private static func look(_ kind: String) -> (font: Font, size: CGFloat, color: Color) {
        switch kind {
        case "city": return (.system(size: 18, weight: .heavy).width(.condensed), 18, .ink)
        case "town": return (.system(size: 14.5, weight: .bold).width(.condensed), 14.5, .ink)
        case "nature": return (.system(size: 14, weight: .medium, design: .serif).italic(), 14, Color(hex: 0xA9E3CF))
        case "water": return (.system(size: 14, weight: .medium, design: .serif).italic(), 14, Color(hex: 0xA7B6FF))
        default: return (.system(size: 12.5, weight: .semibold), 12.5, .inkSecondary)
        }
    }
}

/// Finds room for names: no two overlap, none lies on the road or a marker.
private struct NameLayout {
    private(set) var names: [(text: String, kind: String, center: CGPoint)] = []
    private var taken: [CGRect]
    private let line: [CGPoint]

    init(avoiding points: [CGPoint], line: [CGPoint]) {
        taken = points.map { CGRect(x: $0.x - 14, y: $0.y - 14, width: 28, height: 28) }
        self.line = line
    }

    /// Takes the first free spot, or leaves the name out.
    mutating func add(_ text: String, kind: String, size: CGSize, at centers: [CGPoint], inside bounds: CGRect? = nil) {
        for center in centers {
            let box = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
            if let bounds, !bounds.contains(box) { continue }
            if taken.contains(where: { $0.intersects(box) }) || line.contains(where: { box.contains($0) }) { continue }
            taken.append(box)
            names.append((text, kind, center))
            return
        }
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
                MapArt.tiles(context, size: size, camera: camera, store: store)
            }
        } else {
            Color.page
        }
    }
}
