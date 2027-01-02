import SwiftUI

struct ChapterPlanScreen: View {
    let data: GameData
    var startID: String? = nil
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var area: MapSpot?
    @State private var destinationID: String?
    @State private var focus = ChapterPlan.Focus.mixed
    @State private var radius = 750
    @State private var limit = 6
    @State private var adjusting = false
    @State private var draft: (request: Request, plan: ChapterPlan)?

    /// Keep a calculation tied to the exact save and map it was made for.
    private struct Request: Equatable, Sendable {
        let content: ObjectIdentifier
        let profile: Profile
        let area: MapSpot?
        let destinationID: String?
        let focus: ChapterPlan.Focus
        let radius: Int
        let limit: Int
    }

    var body: some View {
        let play = progress.play(data)
        let current = ChapterTrip(play: play)
        let running = !current.remaining.isEmpty || current.destination != nil
        let request = play.canRoam && (!running || adjusting)
            ? Request(content: ObjectIdentifier(data), profile: play.profile, area: area, destinationID: destinationID,
                      focus: focus, radius: radius, limit: limit) : nil
        let plan = draft?.request == request ? draft?.plan : nil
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
                                if !adjusting && !running, let plan, let start = plan.start {
                                    let area = plan.destination.map { " → " + $0.name } ?? " · " + MapDistance.text(metres: Double(radius))
                                    Text(start.label + area + " · " + ui(focus.rawValue))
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
                    // Keep the pickers available as the stop count or radius changes.
                    if adjusting, let draft, draft.request.profile == play.profile, draft.request.content == ObjectIdentifier(data) {
                        controls(draft.plan)
                    }
                } else {
                    Text("Finish this story sequence to get back to free roam.").foregroundStyle(.inkSecondary)
                }
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, 12)
        } content: {
            if let plan {
                if let start = plan.start, !plan.stops.isEmpty {
                    trip(plan, from: start)
                } else if focus == .saved && play.personalPlaces.isEmpty {
                    EmptyHint(title: ui("No saved places"), text: ui("Open a place on the map and tap Save place to plan a trip there."), symbol: "bookmark")
                        .padding(Space.margin)
                } else if plan.destination != nil {
                    EmptyHint(title: ui("No stops on this route"), text: ui("Increase the detour limit, change the filter or go straight to the mission."), symbol: "map")
                        .padding(Space.margin)
                } else {
                    EmptyHint(title: ui("No stops in range"), text: ui("Choose another starting point, a wider radius or a different filter."), symbol: "map")
                        .padding(Space.margin)
                }
                if let mission = plan.destination, let location = mission.location {
                    destinationRow(mission, location: location, from: plan.stops.last?.marker.position ?? plan.start?.point)
                        .padding(.horizontal, Space.margin)
                }
            } else if request != nil {
                ProgressView().tint(.go).frame(maxWidth: .infinity, minHeight: 100).accessibilityLabel("Loading")
            }
            if !play.deadlines.isEmpty || !play.timelyJobs.isEmpty {
                HomeLink(title: ui("Missable tasks"), icon: "hourglass", id: "plan.deadlines") { router.open(.chapterList(.deadlines)) }
                    .padding(.horizontal, Space.margin)
            }
        } tools: { EmptyView() }
        .task(id: request) {
            guard let request else { draft = nil; return }
            guard draft?.request != request else { return }
            let result = await Task.detached(priority: .userInitiated) {
                ChapterPlan(play: play, from: request.area, focus: request.focus, radius: Double(request.radius),
                            limit: request.limit, missionID: request.destinationID)
            }.value
            // A slower, superseded search must not replace the newer selection.
            guard !Task.isCancelled else { return }
            if request.destinationID != nil && result.destination == nil {
                destinationID = nil
            } else {
                draft = (request, result)
            }
        }
        .onChange(of: startID, initial: true) {
            guard let startID, let marker = data.marker(startID) else { return }
            area = MapSpot(x: marker.point.x, y: marker.point.y, label: marker.point.displayTitle ?? marker.layer.name)
            adjusting = running
        }
        .onChange(of: progress.activeID) { area = nil; destinationID = nil }
        .onChange(of: play.chapter) { area = nil; destinationID = nil }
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
            if !plan.destinations.isEmpty {
                Menu {
                    Button("Nearby only") { destinationID = nil }
                    ForEach(plan.destinations) { mission in
                        Button(ui("Mission %lld, %@", mission.number, mission.name)) { destinationID = mission.id }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text("Destination").foregroundStyle(.ink)
                        Spacer(minLength: 0)
                        Text(plan.destination?.name ?? ui("Nearby only")).multilineTextAlignment(.trailing)
                        Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold))
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("plan.destination")
            }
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
                    Text(plan.destination == nil ? ui("Radius") : ui("Max detour"))
                    Picker(plan.destination == nil ? ui("Search radius") : ui("Max detour"), selection: $radius) {
                        Text("250 m").tag(250)
                        Text("750 m").tag(750)
                        Text("2 km").tag(2000)
                    }
                }
            }
            .pickerStyle(.segmented)
            .foregroundStyle(.ink)
            .font(.subheadline.weight(.semibold))
            if plan.destination != nil {
                Text("The detour limit covers all stops together, measured in straight lines.")
                    .font(.footnote).foregroundStyle(.inkSecondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 14)
        .background(.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func destinationRow(_ mission: Mission, location: MapSpot, from previous: CGPoint?) -> some View {
        let distance = previous.map { MapDistance.text(from: $0, to: location.point) }
        let warn = progress.play(data).lost(byStarting: mission).contains { !$0.isDuringMission }
        return HStack(spacing: 8) {
            Button { router.open(.mission(mission.id)) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Label(mission.name, systemImage: "flag.checkered").font(.headline).foregroundStyle(.go)
                    Text([distance, location.label].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.inkSecondary)
                    if warn { Text("Check before starting").font(.footnote).foregroundStyle(.caution) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            }
            .accessibilityHint("Go to mission")
            Button { router.showOnMap(.mission(mission.id)) } label: {
                Text("Map").font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Show \(mission.name) on map")
        }
        .buttonStyle(.row)
    }

    private func trip(_ plan: ChapterPlan, from start: MapSpot) -> some View {
        let stops = plan.stops, play = progress.play(data)
        let ids = stops.map(\.id)
        let end = plan.destination
        let spots = stops.map(\.marker.position)
        func preview(_ selected: String?) {
            router.showOnMap(.tripPreview(ids, selected: selected, missionID: end?.id, goals: plan.goals))
        }
        return VStack(alignment: .leading, spacing: 12) {
            if !ChapterTrip(play: play).matches(ids, missionID: end?.id, goals: plan.goals) {
                TripStartButton(play: play, ids: ids, missionID: end?.id, goals: plan.goals)
                    .accessibilityIdentifier("plan.start")
            }
            Button { preview(nil) } label: {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Label("Trip preview", systemImage: "map.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                        Spacer(minLength: 0)
                        Text(ui("%@ straight line", MapDistance.text(metres: plan.distance))).font(.footnote).foregroundStyle(.inkSecondary)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.go)
                    }
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    MapPreview(data: data, spots: end?.location.map { [start.point] + spots + [$0.point] } ?? spots).frame(height: 140)
                }
                .background(.surface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.row)
            .accessibilityLabel("Show all stops on the map")
            .accessibilityIdentifier("plan.preview")
            if let detour = plan.detour, let end {
                Text(ui("To %@ · %@ extra", end.name, MapDistance.text(metres: detour)))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
            }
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
                        else { preview(stop.id) }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(index + 1). \(stop.title)").font(.body.weight(.semibold)).foregroundStyle(.ink)
                            Text(distance + " · " + detail).font(.subheadline).foregroundStyle(.inkSecondary)
                            if let end = stop.deadline { Text("Before “\(end.name)”").font(.footnote).foregroundStyle(.caution) }
                            if let item = stop.item, let note = Playthrough.Deadline.quest(item).sourceNote {
                                Text(note).font(.footnote).foregroundStyle(.inkSecondary)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.row)
                    Button { preview(stop.id) } label: {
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
    var missionID: String? = nil
    var goals: [String: String] = [:]
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var replacing = false

    var body: some View {
        let current = ChapterTrip(play: play)
        let resume = current.matches(ids, missionID: missionID, goals: goals)
        let title = ids.count == 1 ? ui("Start trip · 1 stop") : ui("Start trip · %lld stops", ids.count)
        Button {
            if resume {
                router.showOnMap(.trip(current.ids, selected: current.remaining.first))
            } else if current.remaining.isEmpty && current.destination == nil {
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
        progress.startTrip(ids, data: play.data, missionID: missionID, goals: goals)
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
                            let item = trip.goals[id].flatMap(play.data.item) ?? play.data.item(of: pin.point)
                            Text(trip.progressText + " · " + (item?.title ?? pin.point.displayTitle ?? pin.layer.name))
                                .font(.subheadline).foregroundStyle(.ink).lineLimit(2)
                            if let mission = trip.destination {
                                Label(mission.name, systemImage: "flag.checkered")
                                    .font(.footnote).foregroundStyle(.inkSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .multilineTextAlignment(.leading)
                    }
                    .accessibilityHint("Resume on the map")
                    .accessibilityIdentifier("trip.resume")
                } else if let mission = trip.destination {
                    Button { router.open(.mission(mission.id)) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Go to mission", systemImage: "flag.checkered").font(.headline).foregroundStyle(.go)
                            Text(mission.name).font(.subheadline).foregroundStyle(.ink)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .accessibilityIdentifier("trip.destination")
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
