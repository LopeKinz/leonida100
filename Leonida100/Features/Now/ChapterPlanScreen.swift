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
    @State private var replacing = false

    var body: some View {
        let play = progress.play(data)
        let plan = ChapterPlan(play: play, from: area, focus: focus, radius: Double(radius), limit: limit)
        DetailPage(title: ui("Chapter plan")) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Chapter plan").signFont(42).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                Text("\(play.profile.name) · \(data.chapter(play.chapter)?.shortLabel ?? ui("Free roam")) · \(play.percentDone)%")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary)
                if play.canRoam {
                    TripResume(play: play)
                    if let first = play.deadlines.first {
                        FactLink(label: play.lastChance(first).map { ui("Before “%@”", $0.name) } ?? ui("Time limited"),
                                 symbol: "hourglass", text: first.title) { router.open(first.route) }
                    }
                    controls(plan)
                } else {
                    Text("Finish this story sequence to get back to free roam.").foregroundStyle(.inkSecondary)
                }
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, 12)
        } content: {
            if let start = plan.start {
                if plan.stops.isEmpty {
                    EmptyHint(title: ui("No stops in range"), text: ui("Choose another starting point, a wider radius or a different filter."), symbol: "map")
                        .padding(Space.margin)
                } else {
                    trip(plan.stops, from: start, distance: MapDistance.text(metres: plan.distance))
                }
            }
            let options = play.missionOptions
            if !options.isEmpty {
                PageSection(ui("Next story missions")) {
                    Text("Fewest losses first, then the most new checklist entries. Some still need a call, equipment or a visit.")
                        .font(.subheadline).foregroundStyle(.inkSecondary).padding(.horizontal, Space.margin)
                    ForEach(options) { option in
                        FactLink(label: ui("Closes %lld · Opens %lld", option.lost, option.opens), symbol: option.lost > 0 ? "exclamationmark.triangle.fill" : "flag.fill",
                                 text: option.mission.name) { router.open(.mission(option.id)) }
                            .padding(.horizontal, Space.margin)
                    }
                }
            }
            TimelyJobs(play: play)
            BeforeYouGo(data: data)
            OpenSideQuests(data: data)
        } tools: { EmptyView() }
        .onChange(of: startID, initial: true) {
            guard let startID, let marker = data.marker(startID) else { return }
            area = MapSpot(x: marker.point.x, y: marker.point.y, label: marker.point.displayTitle ?? marker.layer.name)
        }
        .confirmationDialog("Replace your current trip?", isPresented: $replacing, titleVisibility: .visible) {
            Button("Start this trip") { begin(plan.stops.map(\.id)) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your finds and saved places will stay as they are.") }
        .onChange(of: progress.activeID) { area = nil }
        .onChange(of: play.chapter) { area = nil }
    }

    private func controls(_ plan: ChapterPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu {
                Button("Automatic") { area = nil }
                ForEach(plan.starts, id: \.self) { spot in Button(spot.label) { area = spot } }
            } label: {
                Label((area == nil ? ui("Auto · ") : "") + (plan.start?.label ?? ui("Choose a start")), systemImage: "chevron.up.chevron.down")
                    .font(.headline).foregroundStyle(.go).multilineTextAlignment(.leading).frame(minHeight: 44)
            }
            LabeledContent(ui("Focus")) {
                Picker("Focus", selection: $focus) {
                    ForEach(ChapterPlan.Focus.allCases, id: \.self) { Text(ui($0.rawValue)).tag($0) }
                }
                .labelsHidden()
                .accessibilityLabel("Focus")
            }
            .foregroundStyle(.ink).tint(.go)
            HStack(spacing: 12) {
                Text("Stops").font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary)
                Picker("Stops", selection: $limit) {
                    ForEach([3, 6, 12], id: \.self) { Text(String($0)).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Picker("Search radius", selection: $radius) {
                Text("250 m").tag(250)
                Text("750 m").tag(750)
                Text("2 km").tag(2000)
            }
            .pickerStyle(.segmented)
        }
    }

    private func begin(_ ids: [String]) {
        progress.startTrip(ids, data: data)
        router.showOnMap(.stops(ids, selected: ids.first))
    }

    private func trip(_ stops: [ChapterPlan.Stop], from start: MapSpot, distance: String) -> some View {
        let ids = stops.map(\.id)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                let current = ChapterTrip(play: progress.play(data))
                if !current.remaining.isEmpty && current.ids != ids { replacing = true } else { begin(ids) }
            } label: {
                Label(ui("Start trip · %lld stops", ids.count), systemImage: "location.north.fill")
            }
            .buttonStyle(.primary)
            .accessibilityIdentifier("plan.start")
            Button { router.showOnMap(.stops(ids, selected: nil)) } label: {
                MapPreview(data: data, spots: stops.map { $0.marker.position })
                    .frame(height: 158)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        Label("Show on map", systemImage: "map.fill")
                            .font(.callout.weight(.semibold)).foregroundStyle(.ink)
                            .padding(12).background(.page, in: Capsule()).padding(10)
                    }
            }
            .buttonStyle(.row)
            .accessibilityLabel("Show all stops on the map")
            Text(ui("%@ in straight lines. Deadlines first, then nearby places. Check access in the game.", distance))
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
                        else { router.showOnMap(.stops(ids, selected: stop.id)) }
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
                    Button { router.showOnMap(.stops(ids, selected: stop.id)) } label: {
                        Image(systemName: "mappin.circle.fill").font(.title2).foregroundStyle(.go).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Show \(stop.title) on map")
                }
                Hairline()
            }
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 16)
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
                Button { router.showOnMap(.stops(trip.ids, selected: trip.remaining.first)) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: trip.remaining.isEmpty ? "checkmark.circle.fill" : "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.title2).foregroundStyle(.go)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(trip.progressText).font(.headline).foregroundStyle(.ink)
                            if let id = trip.remaining.first, let pin = play.data.marker(id) {
                                Text(ui("Next: %@", pin.point.displayTitle ?? pin.layer.name))
                                    .font(.subheadline).foregroundStyle(.inkSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .multilineTextAlignment(.leading)
                    }
                }
                .buttonStyle(.row)
                .accessibilityHint("Resume on the map")
                Button {
                    progress.undoable(ui("Trip ended")) { progress.endTrip() }
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.inkSecondary)
                        .font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("End trip")
            }
            .padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 6)
            .background(.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}
