import SwiftUI

/// The story as a road on the real map. When `progress` changes inside an animation, the arrow
/// drives there and the map follows it.
struct RouteMap: View, Animatable {
    enum Framing {
        /// Close to the player, with the next stop in view.
        case nextStop
        /// The whole road.
        case state
    }

    let data: GameData
    /// Chapter number plus the finished part of it, e.g. 1.86 (`Playthrough.roadProgress`).
    var progress: Double
    var framing: Framing = .nextStop
    /// Space that other content covers: the arrow, the next stop and all names stay out of it.
    let insets: EdgeInsets

    /// Room that the arrow and a stop need around their middle.
    private static let arrow: CGFloat = 19, stop: CGFloat = 13

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        StillMap(data: data, above: Space.pull, camera: { camera(in: $0) }) { context, size, camera in
            // Names may also stand above the frame, which only shows while the page is pulled down.
            let above = CGRect(x: 8, y: 0, width: size.width - 16, height: Space.pull)
            let height: CGFloat = max(0, size.height - Space.pull - insets.top - insets.bottom)
            let free = CGRect(x: 8, y: Space.pull + insets.top, width: size.width - 16, height: height)
            var discs = data.route.stops.map { MapDisc(center: $0.point, radius: Self.stop) }
            if let player = data.route.cut(at: progress).position { discs.append(MapDisc(center: player.point, radius: Self.arrow)) }
            MapArt.names(context, size: size, camera: camera, places: data.mapPlaces, discs: discs, road: data.route, progress: progress, areas: [free, above])
            MapArt.road(context, size: size, camera: camera, route: data.route, progress: progress)
        }
        .accessibilityLabel("Map of the story road")
    }

    private func camera(in size: CGSize) -> MapCamera {
        let stops = data.route.stops.map(\.point)
        guard let player = data.route.cut(at: progress).position?.point, let last = stops.indices.last else { return .wholeState }
        // The arrow at one end and a stop at the other: half of what both need, the rest comes below.
        let edge = (Self.arrow + Self.stop) / 2
        func view(_ points: [CGPoint]) -> MapCamera {
            .fitting(points, in: size, insets: (insets.top + edge, insets.leading, insets.bottom + edge, insets.trailing), zoom: 9...9.7)
        }
        var camera: MapCamera
        switch framing {
        case .state:
            camera = view(stops)
            camera.x = MapCamera.wholeState.x  // the land in the middle, not the road
        case .nextStop:
            let reached = min(last, max(0, Int(progress))), next = stops[min(last, reached + 1)], after = stops[min(last, reached + 2)]
            camera = view([player, next])
            // Close to a stop the view already opens towards the one after, so nothing jumps on arrival.
            let turn = min(1, max(0, (progress - Double(reached) - 0.92) / 0.08)), t = turn * turn * (3 - 2 * turn), wide = view([player, next, after])
            camera.x += (wide.x - camera.x) * t
            camera.y += (wide.y - camera.y) * t
            camera.zoom += (wide.zoom - camera.zoom) * t
        }
        // When the next stop is too far away for that, the player matters more.
        let spot = camera.screen(player, in: size)
        camera.x += (spot.x - min(max(spot.x, insets.leading), size.width - insets.trailing)) / camera.scale
        camera.y += (spot.y - min(max(spot.y, insets.top + Self.arrow), size.height - insets.bottom - Self.arrow)) / camera.scale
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
            MapArt.names(context, size: size, camera: camera, places: data.mapPlaces, discs: spots.map { MapDisc(center: $0, radius: 16) })
            for spot in spots { MapArt.pin(context, at: camera.screen(spot, in: size), isSmall: spots.count > 8) }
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
