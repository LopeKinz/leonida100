import SwiftUI

/// What the Map tab shows and where it looks. Only the canvases read `camera`.
@MainActor @Observable
final class MapModel {
    var camera: MapCamera
    private(set) var field = MarkerField.empty
    private(set) var spawns = SpawnField.empty
    /// False until the first markers are ready, so nothing claims the map is empty before.
    private(set) var isReady = false
    /// The camera after the last movement; VoiceOver reads the markers of this view.
    private(set) var restingCamera: MapCamera

    private(set) var focus: MapFocus?
    /// The places the focus is about; always drawn, never part of a cluster.
    private(set) var focusMarkers: [MapMarker] = []
    var selection: MapMarker?
    /// Markers too close together for any zoom, offered as a list.
    var pile: Pile?

    struct Pile: Identifiable {
        let id = UUID()
        let markers: [MapMarker]
    }

    /// The player's own layers; nil = the standard selection.
    private(set) var ownLayers: Set<String>?
    var hideFound: Bool { didSet { UserDefaults.standard.set(hideFound, forKey: "mapHideFound") } }
    var isDay: Bool { didSet { UserDefaults.standard.set(isDay, forKey: "mapDay") } }

    @ObservationIgnored weak var driver: MapDriver?
    @ObservationIgnored private var size = CGSize.zero
    @ObservationIgnored private var safeArea = EdgeInsets()
    @ObservationIgnored private var cardHeight: CGFloat = 270
    /// Where the current movement ends.
    @ObservationIgnored private var target: MapCamera?
    /// Places to show as soon as the map has a size.
    @ObservationIgnored private var waiting: (places: [CGPoint], zoom: ClosedRange<Double>)?

    init() {
        let defaults = UserDefaults.standard
        var camera = MapCamera.wholeState
        if let saved = defaults.array(forKey: "mapCamera") as? [Double], saved.count == 3, saved.allSatisfy(\.isFinite) {
            camera = MapCamera(x: saved[0], y: saved[1], zoom: saved[2]).limited
        }
        self.camera = camera
        restingCamera = camera
        ownLayers = (defaults.array(forKey: "mapLayers") as? [String]).map(Set.init)
        hideFound = defaults.bool(forKey: "mapHideFound")
        isDay = defaults.bool(forKey: "mapDay")
    }

    // MARK: - Content

    func itinerary(_ play: Playthrough) -> ChapterTrip? {
        guard case .trip(let ids, _) = focus, !play.profile.tripIDs.isEmpty else { return nil }
        let trip = ChapterTrip(play: play)
        return trip.ids == ids ? trip : nil
    }

    /// Evaluate a draft against the same open stops as a saved trip, without changing the profile.
    func preview(_ play: Playthrough) -> ChapterTrip? {
        guard case .tripPreview(let ids, _, let missionID, let goals) = focus else { return nil }
        var draft = play.profile
        draft.tripIDs = ids
        draft.tripMissionID = missionID
        draft.tripGoals = goals
        return ChapterTrip(play: Playthrough(data: play.data, profile: draft))
    }

    func tripEnd(_ play: Playthrough) -> Mission? {
        (itinerary(play) ?? preview(play))?.destination
    }

    /// Completing a mission or undoing its prerequisite can invalidate the final flag in place.
    func refreshTripEnd(_ play: Playthrough) {
        guard isTripMap else { return }
        let destination = tripEnd(play)
        if case .mission(let id) = selection?.route, id != destination?.id { selection = nil }
        if let mission = destination, let spot = mission.location {
            focusMarkers = [MapMarker(spot, title: mission.name, route: .mission(mission.id))]
        } else { focusMarkers = [] }
    }

    /// Keep a trip separate from search and guide pins, even when they have the same IDs.
    var isTripMap: Bool {
        switch focus {
        case .trip, .tripPreview: return true
        default: return false
        }
    }

    func clearStops() {
        switch focus {
        case .stops, .guide, .trip, .tripPreview: leaveFocus()
        default: break
        }
    }

    func overview(_ play: Playthrough) {
        switch focus {
        case .trip(let ids, _): show(.trip(ids, selected: nil), play: play)
        case .tripPreview(let ids, _, let missionID, let goals):
            show(.tripPreview(ids, selected: nil, missionID: missionID, goals: goals), play: play)
        default: selection = nil
        }
    }

    func layers(_ data: GameData) -> Set<String> { ownLayers ?? data.map?.defaultLayers ?? [] }

    /// nil goes back to the standard selection.
    func setLayers(_ layers: Set<String>?) {
        ownLayers = layers
        if let layers { UserDefaults.standard.set(layers.sorted(), forKey: "mapLayers") } else { UserDefaults.standard.removeObject(forKey: "mapLayers") }
        // A category hides the own layers; whoever changes them wants to see them.
        switch focus {
        case .category, .stops, .guide, .trip, .tripPreview: leaveFocus()
        default: break
        }
    }

    func load(_ play: Playthrough) async {
        let own = layers(play.data), focus = focus
        let goals = (itinerary(play) ?? preview(play))?.goals ?? [:]
        // A selected search result already reflects its own "Hide found" switch.
        // A filter from the free map must not remove places from an explicit list.
        let hideFound: Bool
        switch focus {
        case .stops, .guide: hideFound = false
        default: hideFound = self.hideFound
        }
        let field = await Task.detached(priority: .userInitiated) {
            MarkerField(play: play, shown: ShownMarkers(own: own, focus: focus, data: play.data, chapter: play.chapter), hideFound: hideFound, goals: goals)
        }.value
        guard !Task.isCancelled else { return }
        self.field = field
        isReady = true
    }

    /// Animal layers to draw; with "Hide found" without the species that are done.
    func spawnLayers(_ data: GameData, checked: Set<String>) -> Set<String> {
        var keys = ShownMarkers(own: layers(data), focus: focus, data: data).layers
        keys.formIntersection((data.map?.layers ?? []).filter(\.isWildlife).map(\.key))
        guard hideFound, !keys.isEmpty else { return keys }
        for item in data.items(in: "animals") where checked.contains(item.id) { keys.subtract(item.layers ?? []) }
        return keys
    }

    func loadSpawns(_ keys: Set<String>, data: GameData, from all: [String: [SpawnPoint]]) async {
        let chosen = keys.sorted().compactMap { key in data.layer(key).flatMap { layer in all[key].map { (layer: layer, points: $0) } } }
        let field = await Task.detached(priority: .userInitiated) { SpawnField(chosen) }.value
        if !Task.isCancelled { spawns = field }
    }

    // MARK: - Focus

    func show(_ focus: MapFocus, play: Playthrough) {
        let data = play.data
        if case .place(let name) = focus {
            leaveFocus()
            selection = nil
            if let place = data.mapPlaces.first(where: { $0.name == name }) {
                fly(to: [CGPoint(x: place.x, y: place.y)], zoom: 9...(place.kind == "city" ? 11.5 : 13.5))
            }
            return
        }
        self.focus = focus
        selection = nil
        focusMarkers = []
        var places: [CGPoint] = []
        switch focus {
        case .category:
            let shown = ShownMarkers(own: [], focus: focus, data: data, chapter: play.chapter)
            for (key, points) in data.points {
                let single = shown.single[key]
                if shown.layers.contains(key) || single != nil {
                    places += points.filter { shown.layers.contains(key) || single?.contains($0.id ?? "") == true }.map { CGPoint(x: $0.x, y: $0.y) }
                }
            }
        case .item(let id):
            focusMarkers = data.item(id).map(play.chapterMarkers)?.map { MapMarker($0.point, layer: $0.layer) } ?? []
            places = focusMarkers.map(\.position)
            if places.isEmpty {
                places = (data.item(id)?.layers ?? []).flatMap { data.points[$0] ?? [] }.map { CGPoint(x: $0.x, y: $0.y) }
            }
        case .mission(let id):
            if let mission = data.mission(id), let spot = mission.location {
                focusMarkers = [MapMarker(spot, title: mission.name, route: .mission(id))]
            }
        case .missable(let id):
            guard let missable = data.missable(id) else { break }
            if let spot = missable.location {
                focusMarkers = [MapMarker(spot, title: missable.title, route: .missable(id))]
            } else {
                focusMarkers = (missable.quests ?? []).compactMap(data.item).flatMap(data.markers).map { MapMarker($0.point, layer: $0.layer) }
            }
        case .stops(let ids, let selected), .guide(let ids, let selected),
             .trip(let ids, let selected), .tripPreview(let ids, let selected, _, _):
            let stops = ids.compactMap(data.marker).map { MapMarker($0.point, layer: $0.layer) }
            refreshTripEnd(play)
            if let selected, let target = (stops + focusMarkers).first(where: { $0.id == selected }) {
                selection = target
                places = [target.position]
            } else {
                places = (stops + focusMarkers).map(\.position)
            }
            if ids.count == 1 && !isTripMap { focusMarkers = stops }
        case .place: break
        }
        if places.isEmpty { places = focusMarkers.map(\.position) }
        if focusMarkers.count == 1 && !isTripMap { selection = focusMarkers[0] }
        if places.isEmpty { move(to: .wholeState) } else { fly(to: places) }
    }

    func leaveFocus() {
        if let current = selection, focusMarkers.contains(where: { $0.id == current.id }) { selection = nil }
        switch focus {
        case .stops, .guide, .trip, .tripPreview: selection = nil
        default: break
        }
        focus = nil
        focusMarkers = []
        if selection?.layer == nil { selection = nil }
    }

    // MARK: - Looking somewhere

    func resized(to size: CGSize) {
        self.size = size
        if let next = waiting {
            waiting = nil
            fly(to: next.places, zoom: next.zoom, animated: false)
        }
        settled()
    }

    func safeAreaChanged(to insets: EdgeInsets) { safeArea = insets }

    /// The card has its height: the selected marker must not be behind it.
    func cardResized(to height: CGFloat) {
        cardHeight = height
        reveal()
    }

    /// Part of the screen that neither controls nor card cover.
    private var free: CGRect {
        let notes: CGFloat = isTripMap ? 112 : 44
        let top = safeArea.top + 64, bottom = size.height - safeArea.bottom - (selection == nil ? notes : cardHeight + 10)
        return CGRect(x: 0, y: top, width: size.width, height: max(80, bottom - top))
    }

    func fly(to places: [CGPoint], zoom: ClosedRange<Double> = 9...15, animated: Bool = true) {
        guard size.width > 0 else { waiting = (places, zoom); return }
        let free = free, edge = min(44, free.height / 4)
        move(to: .fitting(places, in: size, insets: (free.minY + edge, 48, size.height - free.maxY + edge, 48), zoom: zoom), animated: animated)
    }

    func showWholeState() {
        selection = nil
        move(to: .wholeState)
    }

    private func move(to camera: MapCamera, animated: Bool = true) {
        guard let driver else { self.camera = camera; return }
        target = camera
        driver.move(to: camera, animated: animated)
    }

    /// Moves the map only as far as needed to see the selected marker.
    private func reveal() {
        guard let selection, size.width > 0 else { return }
        let now = target ?? camera, free = free, point = now.screen(selection.position, in: size)
        guard !free.insetBy(dx: 32, dy: min(32, free.height / 4)).contains(point) else { return }
        var camera = now
        camera.x = selection.point.x + (size.width / 2 - free.midX) / camera.scale
        camera.y = selection.point.y + (size.height / 2 - free.midY) / camera.scale
        move(to: camera)
    }

    /// The map stands still again.
    func settled() {
        target = nil
        restingCamera = camera
        UserDefaults.standard.set([camera.x, camera.y, camera.zoom], forKey: "mapCamera")
    }

    /// The finger took over, so the old destination no longer counts.
    func interrupted() { target = nil }

    // MARK: - Selecting

    /// Selects a marker and goes where it stands alone.
    func go(to marker: MapMarker) {
        selection = marker
        let zoom = min(MapZoom.range.upperBound, max(camera.zoom, field.zoomShowing(marker)))
        fly(to: [marker.position], zoom: zoom...zoom)
    }

    /// On to the next of its kind. Coming from a single entry, the map now shows the whole category.
    func goOn(to marker: MapMarker) {
        guard case .item = focus, let category = marker.layer?.category else { return go(to: marker) }
        focus = .category(category)
        focusMarkers = []
        selection = marker
        fly(to: [marker.position], zoom: camera.zoom...camera.zoom)
    }

    func open(_ node: MarkerField.Node) {
        if node.count == 1 {
            open(field.marker(of: node))
        } else {
            let members = field.members(of: node)
            if field.isInseparable(node) { pile = Pile(markers: members) } else { selection = nil; fly(to: members.map(\.position), zoom: MapZoom.range) }
        }
    }

    func open(_ marker: MapMarker) {
        selection = marker
        reveal()
    }

    func tap(at point: CGPoint) {
        let place = camera.map(point, in: size), reach = 26 / camera.scale
        let area = CGRect(x: place.x - reach, y: place.y - reach, width: reach * 2, height: reach * 2)
        func distance(_ x: Double, _ y: Double) -> Double { hypot(x - place.x, y - place.y) }

        var best = reach, hit: (() -> Void)?
        field.forEach(in: area, zoom: camera.zoom) { node in
            let d = distance(node.x, node.y)
            if d < best { best = d; hit = { self.open(node) } }
        }
        for marker in focusMarkers {
            let d = distance(marker.point.x, marker.point.y)
            if d <= best { best = d; hit = { self.open(marker) } }
        }
        if hit == nil {
            spawns.forEach(in: area, zoom: camera.zoom) { dot in
                let d = distance(Double(dot.x), Double(dot.y))
                guard d < best else { return }
                best = d
                hit = {
                    self.selection = MapMarker(MapPoint(id: nil, title: nil, x: Double(dot.x), y: Double(dot.y), desc: nil, code: nil, images: nil),
                                               layer: self.spawns.layers[Int(dot.layer)])
                    self.reveal()
                }
            }
        }
        if let hit { hit() } else { selection = nil }
    }

    /// The start of a mission or a single search result can sit outside the current layers.
    /// It must remain selectable by VoiceOver after closing its card.
    var spokenFocus: (marker: MapMarker, position: CGPoint)? {
        guard focusMarkers.count == 1, let marker = focusMarkers.first,
              restingCamera.visible(in: size).contains(marker.position) else { return nil }
        return (marker, restingCamera.screen(marker.position, in: size))
    }

    /// What VoiceOver reads: markers and clusters of the resting view, nearest to the middle first.
    var spokenNodes: [(node: MarkerField.Node, position: CGPoint)] {
        let camera = restingCamera, area = camera.visible(in: size)
        let focusedID = spokenFocus?.marker.id
        var result: [(node: MarkerField.Node, position: CGPoint)] = []
        field.forEach(in: area, zoom: camera.zoom) { node in
            if let focusedID, node.count == 1, field.marker(of: node).id == focusedID { return }
            if area.contains(CGPoint(x: node.x, y: node.y)) { result.append((node, camera.screen(node.x, node.y, in: size))) }
        }
        func distance(_ p: CGPoint) -> Double { hypot(p.x - size.width / 2, p.y - size.height / 2) }
        return Array(result.sorted { distance($0.position) < distance($1.position) }.prefix(60))
    }

    func zoom(by step: Double) { driver?.zoom(by: step, around: CGPoint(x: size.width / 2, y: size.height / 2)) }

    func scroll(_ edge: Edge) {
        var camera = camera
        switch edge {
        case .top: camera.y -= size.height * 0.4 / camera.scale
        case .bottom: camera.y += size.height * 0.4 / camera.scale
        case .leading: camera.x -= size.width * 0.6 / camera.scale
        case .trailing: camera.x += size.width * 0.6 / camera.scale
        }
        move(to: camera)
    }
}
