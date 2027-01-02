import SwiftUI

/// Everything that moves with the map. Nothing outside this file reads the camera.
struct MapCanvas: View {
    let data: GameData
    let model: MapModel

    var body: some View {
        let camera = model.camera, isDay = model.isDay
        ZStack {
            TileLayer(data: data, camera: camera, isDay: isDay)
                .saturation(isDay ? 1 : 1.12)
                .brightness(isDay ? 0 : 0.035)
            NameLayer(data: data, model: model, step: MapArt.nameStep(camera.zoom))
            MarkerCanvas(data: data, model: model)
        }
        .accessibilityIgnoresInvertColors()
    }
}

/// Finds room for the names. It does not read the camera, so this only runs when the zoom has reached another step or the
/// markers have changed. While the map is moved the names just follow.
private struct NameLayer: View {
    let data: GameData
    let model: MapModel
    let step: Int

    var body: some View {
        // The places in focus and the selected one with the rings around them.
        var discs = model.focusMarkers.map { MapDisc(center: $0.position, radius: 24) }
        if let selection = model.selection { discs.append(MapDisc(center: selection.position, radius: 31)) }
        return NameCanvas(names: MapArt.placeNames(data.mapPlaces, beside: model.field, discs: discs, step: step), model: model)
    }
}

private struct NameCanvas: View {
    let names: [PlacedName]
    let model: MapModel

    var body: some View {
        let camera = model.camera, isDay = model.isDay
        Canvas { context, size in MapArt.names(context, size: size, camera: camera, placed: names, isDay: isDay) }
    }
}

private struct MarkerCanvas: View {
    let data: GameData
    let model: MapModel
    @Environment(ProgressStore.self) private var progress
    private let symbols = SymbolStore.shared

    var body: some View {
        let camera = model.camera, field = model.field, spawns = model.spawns, selection = model.selection, focused = model.focusMarkers
        let play = progress.play(data), revision = symbols.revision
        let trip = model.itinerary(play) ?? model.preview(play)
        Canvas { context, size in
            _ = revision
            drawSpawns(context, size, camera, spawns)
            if let trip { drawLegs(trip, from: selection, in: context, camera: camera, size: size) }
            let view = camera.visible(in: size, margin: 30)
            field.forEach(in: view, zoom: camera.zoom) { node in
                guard view.contains(CGPoint(x: node.x, y: node.y)) else { return }
                let image = node.count == 1
                    ? MarkerSprites.shared.marker(field.layer(of: node), node.outcome, data: data)
                    : MarkerSprites.shared.cluster(count: Int(node.count), found: Int(node.found), missed: Int(node.missed))
                context.draw(Image(uiImage: image), at: camera.screen(node.x, node.y, in: size))
            }
            for marker in focused where marker.id != selection?.id {
                let center = camera.screen(marker.position, in: size)
                draw(marker, context, at: center, play: play, trip: trip)
                context.stroke(MapArt.circle(center, 21), with: .color(.caution), lineWidth: 2)
            }
            if let selection {
                let center = camera.screen(selection.position, in: size)
                draw(selection, context, at: center, play: play, trip: trip)
                context.stroke(MapArt.circle(center, 26), with: .color(.well.opacity(0.7)), lineWidth: 6)
                context.stroke(MapArt.circle(center, 26), with: .color(.caution), lineWidth: 3)
            }
            if let trip { drawNumbers(trip, in: context, camera: camera, size: size) }
        }
    }

    private func drawLegs(_ trip: ChapterTrip, from selection: MapMarker?, in context: GraphicsContext, camera: MapCamera, size: CGSize) {
        var coordinates = trip.remaining.compactMap(data.marker).map { camera.screen($0.position, in: size) }
        if coordinates.isEmpty, let selection, trip.ids.contains(selection.id) {
            coordinates.append(camera.screen(selection.position, in: size))
        }
        if let end = trip.destination?.location { coordinates.append(camera.screen(end.point, in: size)) }
        guard let first = coordinates.first, coordinates.count > 1 else { return }
        var line = Path()
        line.move(to: first)
        for end in coordinates.dropFirst() { line.addLine(to: end) }
        context.stroke(line, with: .color(.well.opacity(0.82)), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        context.stroke(line, with: .color(.go), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [7, 6]))
    }

    private func drawNumbers(_ trip: ChapterTrip, in context: GraphicsContext, camera: MapCamera, size: CGSize) {
        var labels: [CGPoint] = []
        for (index, id) in trip.ids.enumerated() where trip.remaining.contains(id) {
            guard let marker = data.marker(id) else { continue }
            let pin = camera.screen(marker.position, in: size)
            let at = CGPoint(x: pin.x + 14, y: pin.y - 17)
            guard !labels.contains(where: { hypot($0.x - at.x, $0.y - at.y) < 24 }) else { continue }
            labels.append(at)
            context.fill(MapArt.circle(at, 12), with: .color(.well))
            context.fill(MapArt.circle(at, 10), with: .color(id == trip.remaining.first ? .caution : .go))
            context.draw(Text(String(index + 1)).font(.system(size: 12, weight: .heavy)).foregroundStyle(Color.inkOnColor), at: at)
        }
    }

    private func draw(_ marker: MapMarker, _ context: GraphicsContext, at center: CGPoint, play: Playthrough, trip: ChapterTrip?) {
        if let layer = marker.layer {
            let state: Playthrough.Outcome = play.isGuideLocationOnly(marker.point, focus: model.focus)
                ? .open : play.outcome(at: marker.point, goals: trip?.goals ?? [:])
            let image = MarkerSprites.shared.marker(layer, state, data: data)
            context.draw(Image(uiImage: image), at: center)
        } else {
            MapArt.pin(context, at: center)
        }
    }

    private func drawSpawns(_ context: GraphicsContext, _ size: CGSize, _ camera: MapCamera, _ spawns: SpawnField) {
        var paths: [UInt16: Path] = [:]
        let view = camera.visible(in: size, margin: 4), radius = camera.zoom < 12 ? 2.0 : 3.0
        spawns.forEach(in: view, zoom: camera.zoom) { dot in
            let x = Double(dot.x), y = Double(dot.y)
            guard view.contains(CGPoint(x: x, y: y)) else { return }
            let center = camera.screen(x, y, in: size)
            paths[dot.layer, default: Path()].addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        }
        for (layer, path) in paths { context.fill(path, with: .color(spawns.layers[Int(layer)].dotColor)) }
    }
}

/// The map for VoiceOver: markers and clusters of the resting view, zoom and scroll actions.
struct SpokenMap: View {
    let data: GameData
    let model: MapModel
    @Environment(ProgressStore.self) private var progress
    @Environment(\.accessibilityVoiceOverEnabled) private var isSpeaking
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitching

    private var usesAccessibleMap: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["PREVIEW_SPOKEN_MAP"] == "1" { return true }
        #endif
        return isSpeaking || isSwitching
    }

    var body: some View {
        ZStack {
            if usesAccessibleMap {
                // An element of its own: actions on the container could not be reached.
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel("Map")
                    .accessibilityZoomAction { model.zoom(by: $0.direction == .zoomIn ? 1 : -1) }
                    .accessibilityAction(named: "Zoom in") { model.zoom(by: 1) }
                    .accessibilityAction(named: "Zoom out") { model.zoom(by: -1) }
                let play = progress.play(data)
                let trip = model.itinerary(play) ?? model.preview(play)
                if let target = model.spokenFocus {
                    let marker = target.marker
                    markerElement(marker, state: marker.layer == nil ? nil : play.outcome(at: marker.point, goals: trip?.goals ?? [:]), trip: trip)
                        .position(target.position)
                        .accessibilitySortPriority(1)
                        .accessibilityIdentifier("map.spokenFocus")
                }
                ForEach(model.spokenNodes, id: \.node.first) { node, position in
                    element(node, trip: trip).position(position)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
        .accessibilityScrollAction { model.scroll($0) }
    }

    private var area: some View {
        Color.clear.frame(width: 44, height: 44).accessibilityElement().accessibilityAddTraits(.isButton)
    }

    private func markerElement(_ marker: MapMarker, state: Playthrough.Outcome?, trip: ChapterTrip?) -> some View {
        let locationOnly = progress.play(data).isGuideLocationOnly(marker.point, focus: model.focus)
        let name = locationOnly ? (marker.point.displayTitle ?? ui("Mission location"))
            : (trip?.goals[marker.id].flatMap(data.item)?.title ?? marker.name(data))
        let kind = locationOnly ? nil : marker.layer?.name
        let value = state.map { $0 == .done ? ui("Found") : $0 == .missed ? ui("Missed") : ui("Open") } ?? ""
        let label = [trip?.positionText(of: marker.id), name, kind == name ? nil : kind].compactMap { $0 }.joined(separator: ", ")
        return area
            .accessibilityLabel(label)
            .accessibilityValue(locationOnly ? ui("Location only") : value)
            .accessibilityAction { model.open(marker) }
            .accessibilityActions {
                // One that stands for several entries has a tick for each of them on its card.
                if !locationOnly, let layer = marker.layer, data.items(at: marker.point).isEmpty {
                    Button(state == .done ? ui("Mark as open") : ui("Mark as found")) { progress.tick(marker.point, layer: layer, data: data) }
                }
            }
    }

    @ViewBuilder private func element(_ node: MarkerField.Node, trip: ChapterTrip?) -> some View {
        if node.count == 1 {
            markerElement(model.field.marker(of: node), state: node.found == 1 ? .done : (node.missed == 1 ? .missed : .open), trip: trip)
        } else {
            area
                .accessibilityLabel("\(node.count) places")
                .accessibilityValue(ui("%lld found", node.found) + (node.missed == 0 ? "" : ui(", %lld missed", node.missed)))
                .accessibilityHint("Zooms in")
                .accessibilityAction { model.open(node) }
        }
    }
}

extension MapMarker {
    /// The checklist entry behind it, by marker or, for species and models, by layer. An entry of the
    /// layer's own category comes first (the animal, not a challenge about it); nil if several share the layer.
    func entry(_ data: GameData) -> Item? {
        guard let layer else { return nil }
        if let item = data.item(of: point) { return item }
        let all = data.checklist.categories.flatMap { data.items(in: $0.id) }.filter { $0.layers?.contains(layer.key) == true }
        let own = all.filter { data.category(ofItem: $0.id)?.id == layer.category }
        return own.count == 1 ? own[0] : all.count == 1 ? all[0] : nil
    }

    func name(_ data: GameData) -> String {
        // The map's own species names are raw, the checklist has proper ones.
        if layer?.isWildlife == true, let species = entry(data) { return species.title }
        return data.item(of: point)?.title ?? (point.hasRealName || layer == nil ? point.title : nil) ?? layer?.name ?? ""
    }
}
