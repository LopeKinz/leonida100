import Foundation

/// The road from chapter to chapter: one leg per chapter, from its base to the next one's.
/// Progress 1.5 means halfway through chapter 1.
struct StoryRoute: Sendable {
    struct Stop: Sendable {
        let chapter: Int
        let label: String
        let point: CGPoint
    }

    /// Where something is on the road and which way it points.
    struct Position: Equatable, Sendable {
        let point: CGPoint
        /// Radians, 0 = east, clockwise (y points south).
        let heading: Double
    }

    let stops: [Stop]
    let legs: [[CGPoint]]

    init(chapters: [Chapter]) {
        stops = chapters.compactMap { chapter in
            chapter.place.map { Stop(chapter: chapter.number, label: $0.label, point: CGPoint(x: $0.x, y: $0.y)) }
        }
        legs = chapters.compactMap { chapter in
            let points = (chapter.route ?? []).filter { $0.count == 2 }.map { CGPoint(x: $0[0], y: $0[1]) }
            return points.count > 1 ? points : nil
        }
    }

    var length: Double { Double(legs.count) }

    /// Cuts a leg at a fraction of its length.
    static func split(_ leg: [CGPoint], at fraction: Double) -> (driven: [CGPoint], ahead: [CGPoint], position: Position) {
        var lengths = [0.0]
        for (a, b) in zip(leg, leg.dropFirst()) { lengths.append(lengths[lengths.count - 1] + distance(a, b)) }
        let target = lengths[lengths.count - 1] * min(1, max(0, fraction))
        let i = max(1, min(leg.count - 1, lengths.firstIndex { $0 >= target } ?? leg.count - 1))
        let a = leg[i - 1], b = leg[i], piece = lengths[i] - lengths[i - 1]
        let t = piece > 0 ? (target - lengths[i - 1]) / piece : 0
        let cut = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        let position = Position(point: cut, heading: atan2(Double(b.y - a.y), Double(b.x - a.x)))
        return (Array(leg[..<i]) + [cut], [cut] + Array(leg[i...]), position)
    }

    /// The lit and the unlit part of the whole road, and the puck.
    func cut(at progress: Double) -> (driven: [[CGPoint]], ahead: [[CGPoint]], position: Position?) {
        guard !legs.isEmpty else { return ([], [], nil) }
        let progress = min(length, max(0, progress))
        let index = min(legs.count - 1, Int(progress))
        let part = Self.split(legs[index], at: progress - Double(index))
        return (Array(legs[..<index]) + [part.driven], [part.ahead] + Array(legs[(index + 1)...]), part.position)
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(Double(a.x - b.x), Double(a.y - b.y)) }
}

/// What part of the map is shown: centre in the unit square, zoom as in web maps (8 = the square is 256 pt).
struct MapCamera: Equatable, Sendable {
    var x: Double
    var y: Double
    var zoom: Double

    static let wholeState = MapCamera(x: 0.515, y: 0.5, zoom: 9.6)

    /// Points on screen per map square.
    var scale: Double { 256 * pow(2, zoom - 8) }

    func screen(_ x: Double, _ y: Double, in size: CGSize) -> CGPoint {
        CGPoint(x: (x - self.x) * scale + size.width / 2, y: (y - self.y) * scale + size.height / 2)
    }

    func screen(_ point: CGPoint, in size: CGSize) -> CGPoint { screen(point.x, point.y, in: size) }

    func map(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: x + (point.x - size.width / 2) / scale, y: y + (point.y - size.height / 2) / scale)
    }

    /// The part of the map square that is visible, a little larger by `margin` points.
    func visible(in size: CGSize, margin: Double = 0) -> CGRect {
        let w = (size.width + margin * 2) / scale, h = (size.height + margin * 2) / scale
        return CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
    }

    /// The closest view that shows all points inside the frame minus its insets (top, left, bottom, right).
    static func fitting(_ points: [CGPoint], in size: CGSize, insets: (top: Double, left: Double, bottom: Double, right: Double),
                        zoom range: ClosedRange<Double>) -> MapCamera {
        guard let first = points.first, size.width > 0, size.height > 0 else { return .wholeState }
        var box = CGRect(origin: first, size: .zero)
        for p in points { box = box.union(CGRect(origin: p, size: .zero)) }
        let width = max(40, size.width - insets.left - insets.right), height = max(40, size.height - insets.top - insets.bottom)
        let scale = min(width / max(box.width, 1e-6), height / max(box.height, 1e-6))
        let zoom = min(range.upperBound, max(range.lowerBound, 8 + log2(scale / 256)))
        var camera = MapCamera(x: box.midX, y: box.midY, zoom: zoom)
        camera.x += (insets.right - insets.left) / 2 / camera.scale
        camera.y += (insets.bottom - insets.top) / 2 / camera.scale
        return camera
    }
}

/// The map tiles needed for a camera. World coordinates are the unit square that sits on the
/// single zoom-8 tile (127, 127) of the archive; deeper levels subdivide it.
struct TileGrid: Equatable, Sendable {
    let level: Int
    let columns: ClosedRange<Int>
    let rows: ClosedRange<Int>

    static let base = 127
    static let levels = 8...16

    /// nil when the square is off screen.
    init?(camera: MapCamera, size: CGSize, level: Int) {
        let n = 1 << (level - 8), view = camera.visible(in: size)
        let x0 = max(0, Int(floor(view.minX * Double(n)))), x1 = min(n - 1, Int(floor(view.maxX * Double(n))))
        let y0 = max(0, Int(floor(view.minY * Double(n)))), y1 = min(n - 1, Int(floor(view.maxY * Double(n))))
        guard x0 <= x1, y0 <= y1 else { return nil }
        self.level = level
        columns = x0...x1
        rows = y0...y1
    }

    /// Level whose tiles are about as sharp as a 3x screen.
    static func sharpLevel(for zoom: Double) -> Int { min(levels.upperBound, max(levels.lowerBound, Int((zoom + 1.25).rounded()))) }

    var count: Int { columns.count * rows.count }
}

/// Distances on the map in words: 1 map square = 24.576 km.
enum MapDistance {
    static let metres = 24_576.0

    static func text(from a: CGPoint, to b: CGPoint) -> String {
        text(metres: StoryRoute.distance(a, b) * metres)
    }

    static func text(metres m: Double) -> String {
        if m >= 950 { return String(format: "%.1f km", locale: AppLanguage.current.locale, m / 1000) }
        return ui("%lld m", Int((m / 10).rounded()) * 10)
    }
}
