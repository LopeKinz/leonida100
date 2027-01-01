import SwiftUI

/// The selected marker: what it is, where exactly, Found, and the way to the next one.
struct MarkerCard: View {
    let data: GameData
    let model: MapModel
    let marker: MapMarker
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var next: MapMarker?
    @State private var entry: Item?
    /// Falls back by itself, also when a scroll view takes the drag over.
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.25))) private var pull: CGFloat = 0
    @State private var isPhotoLarge = false

    /// The entry, else the list the marker counts for (a shooting range hosts 18 challenges).
    private var route: Route? { marker.route ?? entry.map { .item($0.id) } ?? marker.layer?.category.map { .category($0) } }

    var body: some View {
        let outcome = progress.play(data).outcome(at: marker.point)
        VStack(spacing: 14) {
            Capsule().fill(.track).frame(width: 38, height: 5).padding(.bottom, -4)
                .contentShape(.accessibility, Rectangle().inset(by: -20))
                .accessibilityElement()
                .accessibilityLabel("Close")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { close() }
            if let trip = model.itinerary(progress.play(data)), let index = trip.ids.firstIndex(of: marker.id) {
                HStack(spacing: 8) {
                    Text(ui("Stop %lld of %lld", index + 1, trip.ids.count))
                        .accessibilityIdentifier("trip.position")
                        .font(.subheadline.weight(.bold)).foregroundStyle(.go)
                    Spacer(minLength: 0)
                    if outcome == .open {
                        Button("Skip stop") {
                            progress.undoable(ui("Stop skipped")) { progress.skipStop(marker.id) }
                        }
                        .font(.subheadline).foregroundStyle(.inkSecondary).frame(minHeight: 44)
                        .accessibilityIdentifier("trip.skip")
                    } else if trip.remaining.isEmpty {
                        Button("End trip") { progress.endTrip() }
                            .font(.subheadline).foregroundStyle(.inkSecondary).frame(minHeight: 44)
                    }
                }
            }
            ViewThatFits(in: .vertical) {
                MarkerFacts(data: data, marker: marker, isPhotoLarge: $isPhotoLarge)
                ScrollView { MarkerFacts(data: data, marker: marker, isPhotoLarge: $isPhotoLarge) }
            }
            if outcome == .missed { MissedLabel().frame(maxWidth: .infinity, alignment: .leading) }
            buttons(outcome)
            if let next {
                Button { model.goOn(to: next) } label: { nextLabel(next) }
                    .buttonStyle(.row)
                    .accessibilityLabel("Next: \(next.name(data)), \(MapDistance.text(from: marker.position, to: next.position))")
                    .accessibilityHint("Moves the map there")
                    .padding(.vertical, -6)
            }
        }
        .padding(EdgeInsets(top: 10, leading: 16, bottom: 16, trailing: 16))
        .background(.page, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        .shadow(color: Color.well.opacity(0.6), radius: 20, y: -4)
        .contentShape(Rectangle())
        .offset(y: max(0, pull))
        .gesture(swipe)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.cardResized(to: $0) }
        .onChange(of: marker.id, initial: true) {
            entry = marker.entry(data)
            isPhotoLarge = false
            findNext()
        }
        .onChange(of: progress.active.checked) { findNext() }
        .onChange(of: progress.active.missed) { findNext() }
        .onChange(of: model.focus) { findNext() }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { close() }
    }

    @ViewBuilder private func buttons(_ outcome: Playthrough.Outcome) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        let hosted = data.items(at: marker.point)
        if !hosted.isEmpty {
            HostedEntries(data: data, items: hosted, asked: asked, spot: marker.position, checked: progress.active.checked).id("\(marker.id) \(progress.activeID)")
        } else if marker.point.id != nil || route != nil {
            layout {
                if let layer = marker.layer, marker.point.id != nil {
                    foundButton(outcome, layer: layer)
                    if let route { Button("Details") { router.open(route) }.buttonStyle(.secondary) }
                } else if let route {
                    Button("Details") { router.open(route) }.buttonStyle(.primary)
                }
            }
        }
    }

    /// The entry the map was opened for.
    private var asked: String? {
        if case .item(let id) = model.focus { return id }
        return nil
    }

    private func foundButton(_ outcome: Playthrough.Outcome, layer: MapLayerInfo) -> some View {
        let isFound = outcome == .done
        return Button {
            progress.tick(marker.point, layer: layer, data: data)
            // This button takes it back in the same place; the notice would cover the card.
            if let undo = progress.undo { progress.dismissUndo(undo.id) }
        } label: {
            Label { Text("Found") } icon: {
                Image(systemName: isFound ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isFound ? Color.go : outcome == .missed ? .inkSecondary : .inkOnColor)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(FoundButtonStyle(isOpen: outcome == .open))
        .accessibilityValue(isFound ? ui("Yes") : ui("No"))
        .accessibilityAddTraits(.isToggle)
    }

    private func nextLabel(_ next: MapMarker) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "location.fill").foregroundStyle(.go).accessibilityHidden(true)
            // The largest text sizes leave no room for a long name between symbol and distance; the card there has it.
            Text(typeSize.isAccessibilitySize ? ui("Next") : ui("Next: %@", next.name(data))).foregroundStyle(.ink).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Text(MapDistance.text(from: marker.position, to: next.position)).foregroundStyle(.inkSecondary).monospacedDigit()
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 6)
        .frame(minHeight: 44)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($pull) { value, pull, _ in pull = value.translation.height }
            .onEnded { if $0.translation.height > 70 || $0.predictedEndTranslation.height > 160 { close() } }
    }

    private func close() { model.selection = nil }

    /// Follow the plan across layers. Outside a trip, stay on the same layer.
    private func findNext() {
        guard let layer = marker.layer, marker.point.id != nil else { next = nil; return }
        let play = progress.play(data)
        if let trip = model.itinerary(play) {
            next = trip.next(after: marker.id).flatMap(data.marker).map { MapMarker($0.point, layer: $0.layer) }
            return
        }
        if case .stops(let ids, _) = model.focus, ids.count > 1, let index = ids.firstIndex(of: marker.id) {
            let remaining = ids.dropFirst(index + 1) + ids.prefix(index)
            let stop = remaining.compactMap(data.marker).first { play.outcome(at: $0.point) == .open }
            next = stop.map { MapMarker($0.point, layer: $0.layer) }
            return
        }
        var best: MapPoint?, shortest = Double.infinity
        for point in data.points[layer.key] ?? [] where point.id != marker.point.id {
            let distance = hypot(point.x - marker.point.x, point.y - marker.point.y)
            if distance < shortest, play.outcome(at: point) == .open { best = point; shortest = distance }
        }
        next = best.map { MapMarker($0, layer: layer) }
    }
}

/// The races of a meet, the trials of a drone, the weapons of a store: a tick for each of them. With more
/// than three the card offers the first open ones and the way to the list.
private struct HostedEntries: View {
    let data: GameData
    let items: [Item]
    let spot: CGPoint
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    /// Chosen once per marker, so that a ticked row stays where it is.
    @State private var shown: [Item]

    /// `asked`: the entry the player came from; it is always among them.
    init(data: GameData, items: [Item], asked: String?, spot: CGPoint, checked: Set<String>) {
        self.data = data
        self.items = items
        self.spot = spot
        let first = items.filter { $0.id == asked }, others = items.filter { $0.id != asked }, open = others.filter { !checked.contains($0.id) }
        _shown = State(initialValue: items.count <= 3 ? items : Array((first + (open.isEmpty ? others : open)).prefix(3)))
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(shown) { item in
                let isDone = progress.active.checked.contains(item.id)
                HStack(spacing: 4) {
                    TickButton(isOn: isDone, label: item.title) {
                        progress.tick(item, at: spot, data: data)
                        // Taken back in the same place; the notice would cover the card.
                        if let undo = progress.undo { progress.dismissUndo(undo.id) }
                    }
                    Button { router.open(.item(item.id)) } label: {
                        HStack(spacing: 8) {
                            Text(item.title).font(.callout.weight(.semibold)).foregroundStyle(isDone ? .inkTertiary : .ink).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track).accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.row)
                    .accessibilityHint("Opens the details")
                }
            }
            if items.count > 3, let category = data.category(ofItem: items[0].id) {
                Button { router.open(.category(category.id)) } label: {
                    Text("Show the whole list").font(.callout.weight(.semibold)).foregroundStyle(.go).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.leading, 48)
                }
                .buttonStyle(.row)
            }
        }
        .padding(.leading, -8)
    }
}

/// Asks for a tap while open, steps back once found. One button, so VoiceOver stays on it.
private struct FoundButtonStyle: ButtonStyle {
    let isOpen: Bool

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if isOpen { PrimaryButtonStyle().makeBody(configuration: configuration) } else { SecondaryButtonStyle().makeBody(configuration: configuration) }
    }
}

/// Photo or symbol, name, place, directions and door code.
private struct MarkerFacts: View {
    let data: GameData
    let marker: MapMarker
    @Binding var isPhotoLarge: Bool
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var isRead: Bool

    private var photo: URL? { marker.point.images?.lazy.compactMap { Net.loadable($0) }.first }
    /// Its entry, if place and directions there are about this marker.
    private var item: Item? { data.item(of: marker.point).flatMap { data.describes($0, marker.point) ? $0 : nil } }
    private var place: String? { marker.layer == nil ? marker.point.desc : item?.region ?? data.nearestName(to: marker.point) }

    private var directions: String? { marker.layer == nil ? nil : marker.point.desc ?? item?.location }

    var body: some View {
        let isStacked = isPhotoLarge || typeSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        VStack(alignment: .leading, spacing: 4) {
            content(layout, isStacked: isStacked)
            if let id = marker.point.id, let placed = data.marker(id) {
                PlaceTools(data: data, marker: placed, id: id).id(id)
            }
        }
    }

    private func content(_ layout: AnyLayout, isStacked: Bool) -> some View {
        layout {
            if let photo {
                Button { withAnimation(.snappy(duration: 0.3)) { isPhotoLarge.toggle() } } label: {
                    RemotePhoto(url: photo)
                        .frame(maxWidth: isStacked ? .infinity : 124)
                        .frame(height: isPhotoLarge ? 184 : 100)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Photo of the place")
                .accessibilityHint(isPhotoLarge ? ui("Makes it smaller") : ui("Makes it larger"))
            } else if let layer = marker.layer {
                SymbolDisc(url: data.iconURL(layer), fallback: layer.isWildlife ? "pawprint.fill" : "mappin", size: 52)
            }
            text.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 4) {
            let name = marker.name(data)
            Text(name).signFont(32).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                .accessibilityFocused($isRead)
                // VoiceOver goes on in the card once it is in place.
                .task(id: marker.id) {
                    try? await Task.sleep(for: .milliseconds(500))
                    if !Task.isCancelled { isRead = true }
                }
            if let place { Text(place).placeFont(.body).foregroundStyle(.inkSecondary) }
            if let layer = marker.layer {
                let kind = layer.isWildlife ? ui("Lives around here") : layer.name
                if kind != name { Text(kind).font(.footnote).foregroundStyle(.inkTertiary) }
            }
            let safe = marker.layer?.key == MapLayerInfo.safes
            if let id = marker.point.id, safe, let mine = progress.active.safeCodes[id] {
                Text(ui("My code · %@", mine)).font(.title3.bold().monospacedDigit()).foregroundStyle(.go)
                    .accessibilityLabel(ui("My code · %@", mine.map(String.init).joined(separator: " ")))
                    .textSelection(.enabled)
            }
            if safe || marker.point.code != nil {
                Text(safe ? marker.point.safeCodeLabel : ui("Door code"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary).padding(.top, 4)
                if let code = marker.point.code {
                    Text(code).font(.title2.bold().monospacedDigit()).foregroundStyle(.go)
                        .textSelection(.enabled)
                        .accessibilityLabel(code.map(String.init).joined(separator: " "))
                }
            }
            if let directions, !directions.isEmpty { Text(directions).font(.subheadline).foregroundStyle(.ink).padding(.top, 2) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Markers that stay on one spot at every zoom.
struct PileSheet: View {
    let data: GameData
    let model: MapModel
    let markers: [MapMarker]
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let play = progress.play(data)
        NavigationStack {
            List(markers) { marker in
                let outcome = play.outcome(at: marker.point), name = marker.name(data)
                Button {
                    dismiss()
                    model.go(to: marker)
                } label: {
                    HStack(spacing: 14) {
                        if let layer = marker.layer { SymbolDisc(url: data.iconURL(layer), fallback: "mappin") }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).font(.body.weight(.semibold)).foregroundStyle(outcome == .open ? .ink : .inkTertiary)
                            if let layer = marker.layer, layer.name != name { Text(layer.name).font(.subheadline).foregroundStyle(.inkSecondary) }
                        }
                        Spacer(minLength: 0)
                        if outcome == .done { Image(systemName: "checkmark.circle.fill").foregroundStyle(.go).accessibilityLabel("Found") }
                        if outcome == .missed { Image(systemName: "xmark.circle.fill").foregroundStyle(.inkTertiary).accessibilityLabel("Missed") }
                    }
                    .frame(minHeight: 52)
                }
                .buttonStyle(.row)
                .listRowBackground(Color.page)
                .listRowSeparatorTint(.hairline)
            }
            .listStyle(.plain)
            .pageBackground()
            .navigationTitle("\(markers.count) in one spot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.page)
    }
}
