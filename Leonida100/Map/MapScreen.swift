import SwiftUI

struct MapScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(DataStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSize
    @State private var model = MapModel()
    @State private var isChoosing = false

    /// Everything the markers depend on.
    private struct FieldKey: Equatable {
        let data: ObjectIdentifier
        let layers: Set<String>
        let focus: MapFocus?
        let hideFound: Bool
        let goals: [String: String]
        let checked: Set<String>
        let missed: Set<String>
        let chapter: Int
    }

    private struct SpawnKey: Equatable {
        let data: ObjectIdentifier
        let layers: Set<String>
        let loaded: Int
    }

    var body: some View {
        if data.map == nil {
            EmptyHint(title: ui("No map data"), text: ui("Check for new data in Settings."), symbol: "map.fill").pageBackground()
        } else {
            map
        }
    }

    private var map: some View {
        let profile = progress.active, animals = model.spawnLayers(data, checked: profile.checked)
        return ZStack {
            Group {
                MapCanvas(data: data, model: model).accessibilityHidden(true)
                MapScroller(model: model).accessibilityHidden(true)
                SpokenMap(data: data, model: model)
            }
            .ignoresSafeArea()
            LinearGradient(colors: [.page.opacity(0.75), .page.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 120)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            MapControls(data: data, model: model, isLoading: store.loadingLayers) { isChoosing = true }
            bottom(hasAnimals: !animals.isEmpty)
        }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { model.safeAreaChanged(to: $0) }
        .safeAreaInset(edge: .bottom, spacing: 0) { UndoToast() }
        .toolbar(.hidden, for: .navigationBar)
        .modifier(OpaqueTabBar())
        .sensoryFeedback(.selection, trigger: model.selection?.id) { $1 != nil }
        .sheet(isPresented: $isChoosing) { LayersSheet(data: data, model: model) }
        .sheet(item: Bindable(model).pile) { PileSheet(data: data, model: model, markers: $0.markers) }
        // Taken over at once, so asking for the same place again later works too.
        .onChange(of: router.mapFocus, initial: true) { _, focus in
            guard let focus else { return }
            router.mapFocus = nil
            isChoosing = false
            model.show(focus, play: progress.play(data))
        }
        // A trip or a draft always belongs to a single chapter and profile.
        .onChange(of: progress.activeID) { model.clearStops() }
        .onChange(of: profile.currentChapter) { model.clearStops() }
        .onChange(of: model.tripEnd(progress.play(data))?.id) { model.refreshTripEnd(progress.play(data)) }
        .onChange(of: profile.tripIDs) { previous, ids in
            guard case .trip(let shown, _) = model.focus, shown == previous.filter({ data.marker($0) != nil }) else { return }
            if ids.isEmpty { model.leaveFocus() }
            else {
                let trip = ChapterTrip(play: progress.play(data))
                model.show(.trip(trip.ids, selected: trip.remaining.first), play: progress.play(data))
            }
        }
        .onChange(of: progress.active.currentChapter) {
            if case .item(let id) = model.focus, data.category(ofItem: id)?.id == "videogames" {
                model.show(.item(id), play: progress.play(data))
            }
        }
        .onChange(of: ObjectIdentifier(data)) {
            if let focus = model.focus {
                let selected = model.selection?.id
                switch focus {
                case .stops(let ids, _): model.show(.stops(ids, selected: selected), play: progress.play(data))
                case .guide(let ids, _): model.show(.guide(ids, selected: selected), play: progress.play(data))
                case .trip:
                    let trip = ChapterTrip(play: progress.play(data))
                    if trip.ids.isEmpty { model.leaveFocus() }
                    else { model.show(.trip(trip.ids, selected: selected), play: progress.play(data)) }
                case .tripPreview(let ids, _, let missionID, let goals):
                    model.show(.tripPreview(ids, selected: selected, missionID: missionID, goals: goals), play: progress.play(data))
                default: model.show(focus, play: progress.play(data))
                }
            } else if let id = model.selection?.id {
                model.selection = data.marker(id).map { MapMarker($0.point, layer: $0.layer) }
            }
        }
        .onChange(of: router.scrollToTop[.map]) { model.showWholeState() }
        .task(id: FieldKey(data: ObjectIdentifier(data), layers: model.layers(data), focus: model.focus, hideFound: model.hideFound,
                           goals: profile.tripGoals, checked: profile.checked, missed: profile.missed, chapter: profile.currentChapter)) {
            await model.load(Playthrough(data: data, profile: profile))
        }
        .task(id: SpawnKey(data: ObjectIdentifier(data), layers: animals, loaded: store.spawns.count)) {
            store.loadLayers(animals)
            await model.loadSpawns(animals, data: data, from: store.spawns)
        }
    }

    private func bottom(hasAnimals: Bool) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: verticalSize == .compact ? 112 : (progress.undo == nil ? 166 : 136))
            if let marker = model.selection {
                MarkerCard(data: data, model: model, marker: marker)
                    .frame(maxWidth: 520)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                    .layoutPriority(1)
                    .accessibilitySortPriority(1)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            } else {
                let play = progress.play(data)
                if model.itinerary(play) != nil {
                    TripResume(play: play)
                        .frame(maxWidth: 520)
                        .padding(.horizontal, 10)
                } else if let draft = model.preview(play) {
                    if draft.remaining.isEmpty {
                        Button("Chapter plan") { router.open(.chapterPlan) }
                            .buttonStyle(.primary)
                            .padding(.horizontal, Space.margin)
                    } else {
                        TripStartButton(play: play, ids: draft.remaining, missionID: draft.destination?.id, goals: draft.goals)
                            .accessibilityIdentifier("preview.start")
                            .frame(maxWidth: 520)
                            .padding(.horizontal, Space.margin)
                    }
                }
                MapNotes(data: data, model: model, isEmpty: model.isReady && model.field.isEmpty && model.focusMarkers.isEmpty && !hasAnimals) { isChoosing = true }
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.3), value: model.selection == nil)
    }
}

/// Keep the map's mode separate from the button for editing the player's own layers.
private struct MapControls: View {
    let data: GameData
    let model: MapModel
    let isLoading: Bool
    let choose: () -> Void
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    private var title: String? {
        switch model.focus {
        case nil: return nil
        case .category(let id): return data.category(id)?.name ?? ui("Category")
        case .item(let id): return data.item(id)?.title ?? ui("Entry")
        case .mission(let id): return data.mission(id)?.name ?? ui("Mission")
        case .missable(let id): return data.missable(id)?.title ?? ui("Entry")
        case .place(let name): return name
        case .guide: return ui("Mission locations")
        case .trip: return ui("Active trip")
        case .tripPreview: return ui("Trip preview")
        case .stops(let ids, _):
            if ids.count > 1, ids.allSatisfy({ data.marker($0)?.layer.key == MapLayerInfo.safes }) {
                return ui("Safes · %lld", ids.count)
            }
            return ids.count == 1 ? data.marker(ids[0])?.layer.name ?? ui("Place") : ui("%lld places", ids.count)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            if let title {
                Button { model.leaveFocus() } label: {
                    Label("Map", systemImage: "chevron.left").frame(minHeight: 46)
                }
                .foregroundStyle(.go)
                .accessibilityLabel("Back to my layers")
                .accessibilityIdentifier("map.leaveFocus")
                Text(title)
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("map.focus")
            }
            Button(action: choose) {
                HStack(spacing: 6) {
                    if isLoading { ProgressView().tint(.ink).accessibilityLabel("Loading animals") }
                    else { Image(systemName: "line.3.horizontal.decrease.circle.fill").accessibilityHidden(true) }
                    Text("Filters")
                    if model.focus == nil, let own = model.ownLayers {
                        Text(String(own.count))
                            .font(.caption.weight(.bold)).foregroundStyle(.inkOnColor)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.go, in: Capsule())
                    }
                }
                .frame(minHeight: 46)
            }
            .foregroundStyle(.go)
            .accessibilityHint("Opens the map layers")
            .accessibilityIdentifier("map.filters")
            if model.focus == nil {
                Spacer(minLength: 0)
                Button { model.hideFound.toggle() } label: {
                    Label("Open only", systemImage: model.hideFound ? "checkmark.circle.fill" : "circle")
                        .frame(minHeight: 46)
                }
                .foregroundStyle(model.hideFound ? Color.go : .ink)
                .accessibilityLabel("Hide found")
                .accessibilityValue(model.hideFound ? ui("On") : ui("Off"))
                .accessibilityAddTraits(.isToggle)
                Spacer(minLength: 0)
                Button {
                    switch progress.play(data).nextDestination {
                    case .map(let focus): model.show(focus, play: progress.play(data))
                    case .details(let route): router.open(route)
                    }
                } label: {
                    Label("My goal", systemImage: "location.north.fill")
                        .frame(minHeight: 46)
                }
                .foregroundStyle(.go)
                .accessibilityHint("Shows the next step from Home")
                .accessibilityIdentifier("map.goal")
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.ink)
        .buttonStyle(.row)
        .lineLimit(1).minimumScaleFactor(0.8)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, 14)
        .background(Color.page, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.hairline))
        .frame(maxWidth: 520)
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(2)
        .frame(maxHeight: .infinity, alignment: .top)
        .sensoryFeedback(.selection, trigger: model.hideFound)
        .sensoryFeedback(.selection, trigger: model.isDay)
    }
}

/// Above the tab bar while nothing is selected: what is missing, and whose map this is.
private struct MapNotes: View {
    let data: GameData
    let model: MapModel
    let isEmpty: Bool
    let choose: () -> Void

    private var tileStore: TileStore? {
        guard let tiles = data.map?.tiles, let url = Net.loadable(model.isDay ? tiles.day : tiles.night) else { return nil }
        return TileStore.shared(url)
    }

    private var hasNoLayers: Bool { model.focus == nil && model.layers(data).isEmpty }

    private var emptyText: String {
        if model.hideFound && !hasNoLayers { return ui("Nothing open is left here.") }
        return model.focus == nil ? ui("No layers are shown.") : ui("No places are known for this yet.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isEmpty {
                note(emptyText, symbol: "mappin.slash") {
                    if model.hideFound && !hasNoLayers {
                        Button { model.hideFound = false } label: { noteAction(ui("Show found")) }
                    } else if model.focus == nil {
                        Button(action: choose) { noteAction(ui("Choose layers")) }
                    }
                }
            }
            if let tiles = tileStore, tiles.isOffline {
                note(ui("Offline. Markers are available. Streets appear in saved areas."), symbol: "wifi.slash") { EmptyView() }
            } else if let tiles = tileStore, tiles.revision == 0, !isEmpty {
                note(ui("Loading streets…"), symbol: "map") { ProgressView().tint(.go) }
            }
            if let map = data.map, let url = webURL(map.sourceUrl) {
                Link(destination: url) {
                    // In full, with authors and licence, under Settings, About.
                    Text("Map: GTAVIMap, Open GTA 6 Map")
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(.ink)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.page, in: RoundedRectangle(cornerRadius: 15))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.margin)
    }

    private func noteAction(_ text: String) -> some View { Text(text).frame(minHeight: 44).contentShape(Rectangle()) }

    private func note<Action: View>(_ text: String, symbol: String, @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.caution).accessibilityHidden(true)
            Text(text).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            action().font(.subheadline.weight(.bold)).foregroundStyle(.go).buttonStyle(.plain)
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .frame(minHeight: 48)
        .background(.page, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// Before iOS 26 the tab bar would be clear over the map.
private struct OpaqueTabBar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            content.toolbarBackground(Color.page, for: .tabBar).toolbarBackground(.visible, for: .tabBar)
        }
    }
}
