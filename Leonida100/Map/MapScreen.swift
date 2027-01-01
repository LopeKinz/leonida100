import SwiftUI

struct MapScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(DataStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = MapModel()
    @State private var isChoosing = false

    /// Everything the markers depend on.
    private struct FieldKey: Equatable {
        let data: ObjectIdentifier
        let layers: Set<String>
        let focus: MapFocus?
        let hideFound: Bool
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
            model.show(focus, data: data)
        }
        // The way out to the whole state without a second finger.
        .onChange(of: progress.activeID) { if case .stops = model.focus { model.leaveFocus() } }
        .onChange(of: profile.currentChapter) { if case .stops = model.focus { model.leaveFocus() } }
        .onChange(of: profile.tripIDs) { previous, ids in
            guard case .stops(let shown, _) = model.focus, shown == previous else { return }
            if ids.isEmpty { model.leaveFocus() }
            else {
                let trip = ChapterTrip(play: progress.play(data))
                model.show(.stops(trip.ids, selected: trip.remaining.first), data: data)
            }
        }
        .onChange(of: ObjectIdentifier(data)) {
            if let focus = model.focus {
                if case .stops(let ids, _) = focus {
                    model.show(.stops(ids, selected: model.selection?.id), data: data)
                } else { model.show(focus, data: data) }
            } else if let id = model.selection?.id, let pin = data.marker(id) {
                model.selection = MapMarker(pin.point, layer: pin.layer)
            }
        }
        .onChange(of: router.scrollToTop[.map]) { model.showWholeState() }
        .task(id: FieldKey(data: ObjectIdentifier(data), layers: model.layers(data), focus: model.focus, hideFound: model.hideFound,
                           checked: profile.checked, missed: profile.missed, chapter: profile.currentChapter)) {
            await model.load(Playthrough(data: data, profile: profile))
        }
        .task(id: SpawnKey(data: ObjectIdentifier(data), layers: animals, loaded: store.spawns.count)) {
            store.loadLayers(animals)
            await model.loadSpawns(animals, data: data, from: store.spawns)
        }
    }

    private func bottom(hasAnimals: Bool) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 190)
            if let marker = model.selection {
                MarkerCard(data: data, model: model, marker: marker)
                    .frame(maxWidth: 520)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                    .layoutPriority(1)
                    .accessibilitySortPriority(1)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            } else {
                if let trip = model.itinerary(progress.play(data)) {
                    Button {
                        if let id = trip.remaining.first, let pin = data.marker(id) {
                            model.go(to: MapMarker(pin.point, layer: pin.layer))
                        } else {
                            progress.endTrip()
                            model.leaveFocus()
                        }
                    } label: {
                        Label(trip.progressText, systemImage: trip.remaining.isEmpty ? "checkmark.circle.fill" : "arrow.forward.circle.fill")
                    }
                    .buttonStyle(.primary)
                    .padding(.horizontal, Space.margin)
                }
                MapNotes(data: data, model: model, isEmpty: model.isReady && model.field.isEmpty && model.focusMarkers.isEmpty && !hasAnimals) { isChoosing = true }
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.3), value: model.selection == nil)
    }
}

/// What is shown (opens the layers) at the left; found markers and day or night at the right.
private struct MapControls: View {
    let data: GameData
    let model: MapModel
    @Environment(ProgressStore.self) private var progress
    let isLoading: Bool
    let choose: () -> Void

    private var title: String {
        switch model.focus {
        case nil: return model.ownLayers == nil ? ui("Default layers") : ui("My layers")
        case .category(let id): return data.category(id)?.name ?? ui("Category")
        case .item(let id): return data.item(id)?.title ?? ui("Entry")
        case .mission(let id): return data.mission(id)?.name ?? ui("Mission")
        case .missable(let id): return data.missable(id)?.title ?? ui("Entry")
        case .place(let name): return name
        case .stops(let ids, _):
            if ids == progress.active.tripIDs { return ui("Chapter plan") }
            return ids.count == 1 ? data.marker(ids[0])?.layer.name ?? ui("Place") : ui("%lld places", ids.count)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            HStack(spacing: 0) {
                Button(action: choose) {
                    HStack(spacing: 8) {
                        if isLoading { ProgressView().tint(.ink).accessibilityLabel("Loading animals") } else { Image(systemName: "square.3.layers.3d").accessibilityHidden(true) }
                        Text(title).lineLimit(4).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, model.focus == nil ? 16 : 4)
                    .padding(.vertical, 6)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .accessibilityHint("Opens the map layers")
                if model.focus != nil {
                    Button { model.leaveFocus() } label: {
                        Image(systemName: "xmark").font(.subheadline.weight(.bold)).foregroundStyle(.inkSecondary).frame(width: 46, height: 48).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Back to my layers")
                }
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(.ink)
            .buttonStyle(.plain)
            .floatingGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                toggle(ui("Hide found"), symbol: model.hideFound ? "eye.slash.fill" : "eye.fill", isOn: model.hideFound) { model.hideFound.toggle() }
                toggle(ui("Day map"), symbol: model.isDay ? "sun.max.fill" : "moon.fill", isOn: model.isDay) { model.isDay.toggle() }
            }
            .buttonStyle(.plain)
            .floatingGlass(in: Capsule())
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        // Read before the up to 60 markers of the map.
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(2)
        .frame(maxHeight: .infinity, alignment: .top)
        .sensoryFeedback(.selection, trigger: model.hideFound)
        .sensoryFeedback(.selection, trigger: model.isDay)
    }

    private func toggle(_ title: String, symbol: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(isOn ? Color.go : .ink)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? ui("On") : ui("Off"))
        .accessibilityAddTraits(.isToggle)
    }
}

/// Above the tab bar while nothing is selected: what is missing, and whose map this is.
private struct MapNotes: View {
    let data: GameData
    let model: MapModel
    let isEmpty: Bool
    let choose: () -> Void

    private var isOffline: Bool {
        guard let tiles = data.map?.tiles, let url = Net.loadable(model.isDay ? tiles.day : tiles.night) else { return false }
        return TileStore.shared(url).isOffline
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
            if isOffline {
                note(ui("Offline. Parts of the map you have not seen before stay empty."), symbol: "wifi.slash") { EmptyView() }
            }
            if let map = data.map, let url = webURL(map.sourceUrl) {
                Link(destination: url) {
                    // In full, with authors and licence, under Settings, About.
                    Text("Map: GTAVIMap, Open GTA 6 Map")
                        .font(.footnote)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(model.isDay ? Color.ink : .inkSecondary)
                        .shadow(color: .page, radius: 2)
                        .shadow(color: .page, radius: 2)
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
