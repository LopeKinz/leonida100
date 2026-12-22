import SwiftUI

/// The story as a road on the real map. When `progress` changes inside an animation, the arrow
/// drives there and the map follows it.
struct RouteMap: View, Animatable {
    enum Framing {
        /// Close to the player, with the next stop in view.
        case nextStop
        /// The whole state.
        case state
    }

    let data: GameData
    /// Chapter number plus the finished part of it, e.g. 1.86 (`Playthrough.roadProgress`).
    var progress: Double
    var framing: Framing = .nextStop
    /// Space that other content covers.
    var insets = EdgeInsets(top: 100, leading: 40, bottom: 100, trailing: 40)

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        StillMap(data: data, above: Space.pull, camera: { camera(in: $0) }) { context, size, camera in
            let top = Space.pull + insets.top - 40
            MapArt.names(context, size: size, camera: camera, places: data.mapPlaces, avoiding: data.route.stops.map(\.point),
                         road: data.route, progress: progress,
                         bounds: CGRect(x: 8, y: top, width: size.width - 16, height: size.height - top - insets.bottom + 30))
            MapArt.road(context, size: size, camera: camera, route: data.route, progress: progress)
        }
        .accessibilityLabel("Map of the story road")
    }

    /// The next stop. Close to it the view already turns to the one after, so nothing jumps on arrival.
    private var target: CGPoint? {
        let stops = data.route.stops
        guard let last = stops.indices.last else { return nil }
        let reached = min(last, max(0, Int(progress))), turn = min(1, max(0, (progress - Double(reached) - 0.75) / 0.25))
        let next = stops[min(last, reached + 1)].point, after = stops[min(last, reached + 2)].point, t = turn * turn * (3 - 2 * turn)
        return CGPoint(x: next.x + (after.x - next.x) * t, y: next.y + (after.y - next.y) * t)
    }

    private func camera(in size: CGSize) -> MapCamera {
        if framing == .state { return .wholeState }
        guard let position = data.route.cut(at: progress).position else { return .wholeState }
        var camera = MapCamera.fitting([position.point, target ?? position.point], in: size,
                                       insets: (insets.top, insets.leading, insets.bottom, insets.trailing), zoom: 9.15...9.7)
        // When the next stop is too far away for that, the player matters more.
        let player = camera.screen(position.point, in: size)
        camera.x += (player.x - min(max(player.x, insets.leading), size.width - insets.trailing)) / camera.scale
        camera.y += (player.y - min(max(player.y, insets.top + 8), size.height - insets.bottom - 8)) / camera.scale
        return camera
    }
}

/// A small still map around one or a few places. Not interactive: put it into a button that
/// opens the big map.
struct MapPreview: View {
    let data: GameData
    let spots: [CGPoint]
    var zoom = 13.6
    /// `Space.pull` at the top of a page.
    var above: CGFloat = 0

    var body: some View {
        StillMap(data: data, above: above, camera: { MapCamera.fitting(spots, in: $0, insets: (36, 40, 36, 40), zoom: 8...zoom) }) { context, size, camera in
            MapArt.names(context, size: size, camera: camera, places: data.mapPlaces, avoiding: spots)
            for spot in spots { MapArt.pin(context, at: camera.screen(spot, in: size)) }
        }
        .accessibilityLabel(spots.count == 1 ? "Map of the place" : "Map of the places")
    }
}

/// Map and marks for a frame. `above` continues them past its top edge, so that pulling a page
/// down shows more map instead of a gap.
private struct StillMap: View {
    let data: GameData
    let above: CGFloat
    let camera: (CGSize) -> MapCamera
    let marks: (GraphicsContext, CGSize, MapCamera) -> Void

    var body: some View {
        GeometryReader { geometry in
            let camera = camera(geometry.size).raised(by: above)
            ZStack {
                TileLayer(data: data, camera: camera).saturation(1.12).brightness(0.035)
                Canvas { context, size in marks(context, size, camera) }
            }
            .frame(width: geometry.size.width, height: geometry.size.height + above)
            .clipped()
            .offset(y: -above)
        }
        .accessibilityIgnoresInvertColors()
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
    }
}

private extension MapCamera {
    /// The same picture in a frame that is taller at the top.
    func raised(by points: CGFloat) -> MapCamera { MapCamera(x: x, y: y - points / 2 / scale, zoom: zoom) }
}

extension MapSpot {
    var point: CGPoint { CGPoint(x: x, y: y) }
}
