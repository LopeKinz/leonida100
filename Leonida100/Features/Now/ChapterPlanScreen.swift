import SwiftUI

struct ChapterPlanScreen: View {
    let data: GameData
    var startID: String? = nil
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var area: MapSpot?
    @State private var focus = ChapterPlan.Focus.mixed
    @State private var radius = 750
    @State private var limit = 6
    @State private var adjusting = false

    var body: some View {
        let play = progress.play(data)
        let plan = ChapterPlan(play: play, from: area, focus: focus, radius: Double(radius), limit: limit)
        let running = !ChapterTrip(play: play).remaining.isEmpty
        DetailPage(title: ui("Chapter plan")) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Chapter plan").signFont(34).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                Text("\(progress.activeName) · \(data.chapter(play.chapter)?.shortLabel ?? ui("Free roam")) · \(play.percentDone)%")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary)
                if play.canRoam {
                    TripResume(play: play)
                    Button { adjusting.toggle() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "slider.horizontal.3")
                            VStack(alignment: .leading, spacing: 3) {
                                Text(running ? ui("Plan another trip") : ui("Customize trip")).font(.headline)
                                if !adjusting && !running, let start = plan.start {
                                    Text(start.label + " · " + ui(focus.rawValue) + " · " + MapDistance.text(metres: Double(radius)))
                                        .font(.subheadline).foregroundStyle(.inkSecondary)
                                }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: adjusting ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold))
                        }
                        .foregroundStyle(.go)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.row)
                    .accessibilityIdentifier("plan.customize")
                    if adjusting { controls(plan) }
                } else {
                    Text("Finish this story sequence to get back to free roam.").foregroundStyle(.inkSecondary)
                }
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, 12)
        } content: {
            if play.canRoam && (!running || adjusting) {
                if let start = plan.start, !plan.stops.isEmpty {
                    trip(plan.stops, from: start, distance: MapDistance.text(metres: plan.distance))
                } else if focus == .saved && play.personalPlaces.isEmpty {
                    EmptyHint(title: ui("No saved places"), text: ui("Open a place on the map and tap Save place to plan a trip there."), symbol: "bookmark")
                        .padding(Space.margin)
                } else {
                    EmptyHint(title: ui("No stops in range"), text: ui("Choose another starting point, a wider radius or a different filter."), symbol: "map")
                        .padding(Space.margin)
                }
            }
            if !play.deadlines.isEmpty || !play.timelyJobs.isEmpty {
                HomeLink(title: ui("Missable tasks"), icon: "hourglass", id: "plan.deadlines") { router.open(.chapterList(.deadlines)) }
                    .padding(.horizontal, Space.margin)
            }
        } tools: { EmptyView() }
        .onChange(of: startID, initial: true) {
            guard let startID, let marker = data.marker(startID) else { return }
            area = MapSpot(x: marker.point.x, y: marker.point.y, label: marker.point.displayTitle ?? marker.layer.name)
            adjusting = running
        }
        .onChange(of: progress.activeID) { area = nil }
        .onChange(of: play.chapter) { area = nil }
    }

    private func controls(_ plan: ChapterPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                Button("Automatic") { area = nil }
                ForEach(plan.starts, id: \.self) { spot in Button(spot.label) { area = spot } }
            } label: {
                HStack(spacing: 8) {
                    Text("Start point").foregroundStyle(.ink)
                    Spacer(minLength: 0)
                    Text((area == nil ? ui("Auto · ") : "") + (plan.start?.label ?? ui("Choose a start")))
                        .multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold))
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("plan.origin")
            HStack(spacing: 8) {
                Text("Focus").font(.subheadline.weight(.semibold)).foregroundStyle(.ink)
                Spacer(minLength: 0)
                Picker("Focus", selection: $focus) {
                    ForEach(ChapterPlan.Focus.allCases, id: \.self) { Text(ui($0.rawValue)).tag($0) }
                }
                .tint(.go)
                .labelsHidden()
                .accessibilityLabel("Focus")
            }
            .frame(minHeight: 44)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Max stops")
                    Picker("Stops", selection: $limit) {
                        ForEach([3, 6, 12], id: \.self) { Text(String($0)).tag($0) }
                    }
                    .accessibilityLabel("Max stops")
                }
                GridRow {
                    Text("Radius")
                    Picker("Search radius", selection: $radius) {
                        Text("250 m").tag(250)
                        Text("750 m").tag(750)
                        Text("2 km").tag(2000)
                    }
                }
            }
            .pickerStyle(.segmented)
            .foregroundStyle(.ink)
            .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 14)
        .background(.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func trip(_ stops: [ChapterPlan.Stop], from start: MapSpot, distance: String) -> some View {
        let ids = stops.map(\.id)
        return VStack(alignment: .leading, spacing: 12) {
            if ChapterTrip(play: progress.play(data)).remaining != ids {
                TripStartButton(play: progress.play(data), ids: ids)
                    .accessibilityIdentifier("plan.start")
            }
            Button { router.showOnMap(.tripPreview(ids, selected: nil)) } label: {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Label("Trip preview", systemImage: "map.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                        Spacer(minLength: 0)
                        Text(ui("%@ straight line", distance)).font(.footnote).foregroundStyle(.inkSecondary)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.go)
                    }
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    MapPreview(data: data, spots: stops.map { $0.marker.position }).frame(height: 140)
                }
                .background(.surface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.row)
            .accessibilityLabel("Show all stops on the map")
            .accessibilityIdentifier("plan.preview")
            Text("Time-limited stops first, then nearby places. Check access in the game.")
                .font(.footnote).foregroundStyle(.inkSecondary)
            ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                let previous = index == 0 ? start.point : stops[index - 1].marker.position
                let distance = MapDistance.text(from: previous, to: stop.marker.position)
                let detail = stop.item.flatMap { data.category(ofItem: $0.id)?.name } ?? progress.play(data).codeText(for: stop.marker)
                HStack(spacing: 8) {
                    if stop.item != nil || data.items(at: stop.marker.point).isEmpty {
                        TickButton(isOn: false, label: stop.title) {
                            if let item = stop.item { progress.tick(item, at: stop.marker.position, data: data) }
                            else { progress.tick(stop.marker.point, layer: stop.marker.layer, data: data) }
                        }
                    }
                    Button {
                        if let item = stop.item { router.open(.item(item.id)) }
                        else { router.showOnMap(.tripPreview(ids, selected: stop.id)) }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(index + 1). \(stop.title)").font(.body.weight(.semibold)).foregroundStyle(.ink)
                            Text(distance + " · " + detail).font(.subheadline).foregroundStyle(.inkSecondary)
                            if let end = stop.deadline { Text("Before “\(end.name)”").font(.footnote).foregroundStyle(.caution) }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.row)
                    Button { router.showOnMap(.tripPreview(ids, selected: stop.id)) } label: {
                        Text("Map").font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.row)
                    .accessibilityLabel("Show \(stop.title) on map")
                }
                Hairline()
            }
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 16)
    }
}

/// The same, explicit start action on the plan and the map. A preview never replaces a saved trip.
struct TripStartButton: View {
    let play: Playthrough
    let ids: [String]
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var replacing = false

    var body: some View {
        let current = ChapterTrip(play: play)
        let resume = current.remaining == ids
        let title = ids.count == 1 ? ui("Start trip · 1 stop") : ui("Start trip · %lld stops", ids.count)
        Button {
            if resume {
                router.showOnMap(.trip(current.ids, selected: current.remaining.first))
            } else if current.remaining.isEmpty {
                begin()
            } else { replacing = true }
        } label: {
            Label(resume ? ui("Resume trip") : title, systemImage: "location.north.fill")
        }
        .buttonStyle(.primary)
        .disabled(ids.isEmpty || !play.canRoam)
        .confirmationDialog("Replace your current trip?", isPresented: $replacing, titleVisibility: .visible) {
            Button("Start this trip") { begin() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your finds and saved places will stay as they are.") }
    }

    private func begin() {
        progress.startTrip(ids, data: play.data)
        router.showOnMap(.trip(ids, selected: ids.first))
    }
}

/// Keep the planned route available after visiting an entry, searching or reopening the app.
struct TripResume: View {
    let play: Playthrough
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        let trip = ChapterTrip(play: play)
        if play.canRoam, !trip.ids.isEmpty {
            HStack(spacing: 8) {
                if let id = trip.remaining.first, let pin = play.data.marker(id) {
                    Button { router.showOnMap(.trip(trip.ids, selected: id)) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Resume trip", systemImage: "arrow.forward.circle.fill")
                                .font(.headline).foregroundStyle(.go)
                            Text(trip.progressText + " · " + (play.data.item(of: pin.point)?.title ?? pin.point.displayTitle ?? pin.layer.name))
                                .font(.subheadline).foregroundStyle(.ink).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .multilineTextAlignment(.leading)
                    }
                    .accessibilityHint("Resume on the map")
                    .accessibilityIdentifier("trip.resume")
                } else {
                    Label("Trip complete", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.go).font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("End trip") {
                    progress.undoable(ui("Trip ended")) { progress.endTrip() }
                }
                .foregroundStyle(.inkSecondary).font(.subheadline.weight(.semibold))
                .frame(minHeight: 44).accessibilityIdentifier("trip.end")
            }
            .buttonStyle(.row)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}
