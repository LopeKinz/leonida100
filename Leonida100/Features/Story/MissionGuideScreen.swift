import SwiftUI

struct MissionGuideScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var asksToStop = false
    @State private var showsNearby = false

    var body: some View {
        let play = progress.play(data)
        if let guide = MissionGuide(play) {
            DetailPage(title: guide.name) {
                header(guide, play)
            } content: {
                details(guide, play)
            } actions: {
                if let mission = play.activeMission {
                    MissionFinishButton(data: data, mission: mission, title: ui("Complete mission"))
                        .buttonStyle(.primary)
                } else if let quest = play.activeQuest {
                    Button("Complete side quest", systemImage: "checkmark") {
                        progress.tick(quest, data: data)
                        router.returnAfterCompleting(quest.id, progress: progress)
                    }
                    .buttonStyle(.primary)
                }
            } tools: {
                Button("Stop guide") { asksToStop = true }
                    .accessibilityHint("Leaves this mission unfinished")
                    .confirmationDialog("Stop this guide?", isPresented: $asksToStop, titleVisibility: .visible) {
                        Button("Stop guide") {
                            progress.undoable(ui("Guide stopped")) { progress.stopMission() }
                            dismiss()
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("The mission stays open. Your checks are saved.")
                    }
            }
        } else {
            EmptyHint(title: ui("No active mission"), text: ui("Open a mission or side quest to start a guide."), symbol: "flag")
                .padding(Space.margin).pageBackground()
                .navigationTitle("Mission guide")
        }
    }

    private func header(_ guide: MissionGuide, _ play: Playthrough) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(ui("Guide active") + " · " + progress.activeName, systemImage: "play.fill")
                .font(.subheadline.weight(.bold)).foregroundStyle(.go)
            Text(guide.name).signFont(guide.name.count > 23 ? 28 : 34).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if let m = play.activeMission {
                let chapter = data.chapter(m.chapter)?.shortLabel
                Text([chapter, ui("Mission %lld", m.number), m.character, m.region].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.inkSecondary)
            } else if let quest = play.activeQuest {
                Text([ui("Side quest"), quest.character, quest.region].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.inkSecondary)
                StatusNote(status: quest.status)
            }
            if let start = guide.start {
                Button {
                    if let m = play.activeMission { router.showOnMap(.mission(m.id)) }
                    else if let quest = play.activeQuest { router.showOnMap(.item(quest.id)) }
                } label: {
                    Label(start.label, systemImage: "mappin.circle.fill")
                        .font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading).frame(minHeight: 44)
                }
                .buttonStyle(.row).foregroundStyle(.go)
                .accessibilityHint("Opens the map")
            }
        }
        .padding(.horizontal, Space.margin).padding(.top, 12)
    }

    @ViewBuilder private func details(_ guide: MissionGuide, _ play: Playthrough) -> some View {
        if let m = play.activeMission {
            if play.endsChapter(m) || m.loses?.isEmpty == false {
                NoReturnBand(mission: m, chapter: data.chapter(m.chapter), isDone: false).padding(.top, 12)
            }
            if let needs = m.needs {
                Fact(label: ui("You need"), symbol: "backpack.fill", text: needs).padding(.horizontal, Space.margin)
            }
            PreparationSection(data: data, mission: m)
        } else if let quest = play.activeQuest {
            VStack(alignment: .leading, spacing: 8) {
                if let timing = quest.timing { Label(timing, systemImage: "hourglass").foregroundStyle(.caution) }
                if let goal = quest.goal { Text(goal).foregroundStyle(.ink) }
                if let tip = quest.tip { Text(tip).foregroundStyle(.inkSecondary) }
            }
            .padding(.horizontal, Space.margin)
        }
        GuideCodes(codes: guide.codes)
        if !guide.linked.isEmpty {
            let done = guide.linked.filter { play.isFound($0.point) }.count
            PageSection(ui("Mission locations"), detail: ui("%lld of %lld", done, guide.linked.count)) {
                GuidePins(data: data, markers: guide.linked)
            }
        }
        if let trigger = play.activeMission?.trigger ?? play.activeQuest?.trigger {
            DisclosureGroup {
                Text(trigger).font(.callout).foregroundStyle(.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Label("How to start", systemImage: "flag.fill").font(.subheadline.bold()).foregroundStyle(.ink)
                    .frame(minHeight: 44)
            }
            .tint(.go).padding(.horizontal, Space.margin).padding(.top, 8)
        }
        if let m = play.activeMission {
            if let text = m.description {
                PageSection(ui("What you do")) {
                    Text(text).font(.body).lineSpacing(3).foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, Space.margin)
                }
            }
            ChoicesAhead(data: data, missions: [m])
        }
        if !guide.facts.isEmpty {
            PageSection(ui("Mission tips")) {
                ForEach(guide.facts, id: \.self) { fact in
                    FactRow(symbol: "lightbulb.fill") { Text(fact).foregroundStyle(.ink) }.padding(.horizontal, Space.margin)
                }
            }
        }
        if let m = play.activeMission {
            AfterwardsSection(data: data, mission: m)
        } else if let reward = play.activeQuest?.reward {
            PageSection(ui("Reward")) { Text(reward).foregroundStyle(.ink).padding(.horizontal, Space.margin) }
        }
        if let origin = guide.start, !guide.nearby.isEmpty {
            nearby(guide, origin: origin)
        }
        SourceFooter(sources: play.activeMission?.sources ?? play.activeQuest?.sources ?? [])
            .padding(.horizontal, Space.margin).padding(.top, 14)
    }

    @ViewBuilder private func nearby(_ guide: MissionGuide, origin: MapSpot) -> some View {
        let count = guide.nearby.reduce(0) { $0 + $1.markers.count }
        Button { showsNearby.toggle() } label: {
            HStack(spacing: 10) {
                Label("Around the start", systemImage: "map.fill")
                Spacer(minLength: 0)
                Text("\(count)").monospacedDigit()
                Image(systemName: showsNearby ? "chevron.up" : "chevron.down").font(.caption.bold())
            }
            .font(.headline).foregroundStyle(.go).frame(minHeight: 48)
        }
        .buttonStyle(.row)
        .accessibilityValue(showsNearby ? ui("Expanded") : ui("Collapsed"))
        .padding(.horizontal, Space.margin).padding(.top, Space.section)
        if showsNearby {
            Text("Unfound places within 300 m of \(origin.label). These are optional and may only be accessible in free roam.")
                .font(.subheadline).foregroundStyle(.inkSecondary).padding(.horizontal, Space.margin)
            ForEach(guide.nearby) { group in
                PageSection(ui(group.id), detail: "\(group.markers.count)") {
                    GuidePins(data: data, markers: group.markers, origin: origin)
                }
            }
        }
    }
}

struct GuideCodes: View {
    let codes: [String]

    var body: some View {
        if !codes.isEmpty {
            PageSection(ui("Mission codes")) {
                ForEach(codes, id: \.self) { code in
                    Label(code, systemImage: "key.fill")
                        .font(.headline.monospacedDigit()).foregroundStyle(.go).textSelection(.enabled)
                        .padding(.horizontal, Space.margin)
                }
            }
        }
    }
}

struct GuidePins: View {
    let data: GameData
    let markers: [GameData.PlacedMarker]
    var origin: MapSpot?
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var expanded = false

    var body: some View {
        let shown = expanded ? markers : Array(markers.prefix(origin == nil ? 6 : 4))
        let ids = markers.compactMap(\.point.id)
        VStack(alignment: .leading, spacing: 0) {
            if ids.count > 1 {
                Button { router.showOnMap(.stops(ids, selected: nil)) } label: {
                    Label("Show all stops on the map", systemImage: "map.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.row)
            }
            ForEach(shown, id: \.point.id) { marker in
                if let id = marker.point.id {
                    GuidePinRow(data: data, marker: marker, id: id, ids: ids, origin: origin)
                    Hairline()
                }
            }
            if shown.count < markers.count {
                Button("Show all \(markers.count)") { expanded = true }.buttonStyle(.secondary)
            }
        }
        .padding(.horizontal, Space.margin)
    }
}

struct GuidePinRow: View {
    let data: GameData
    let marker: GameData.PlacedMarker
    let id: String
    let ids: [String]
    let origin: MapSpot?
    var district: String? = nil
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var showTools = false
    @State private var editingSafe: SafeCodeEditor.Target?

    var body: some View {
        let point = marker.point
        let play = progress.play(data)
        let name = MapMarker(point, layer: marker.layer).name(data)
        let isSafe = marker.layer.key == MapLayerInfo.safes
        let mine = play.profile.safeCodes[id]
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                if data.items(at: point).isEmpty {
                    TickButton(isOn: play.isFound(point), label: name) { progress.tick(point, layer: marker.layer, data: data) }
                }
                Button { router.showOnMap(.stops(ids, selected: id)) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.headline).foregroundStyle(.ink)
                        if let district { Text(district).font(.footnote).foregroundStyle(.inkSecondary) }
                        if let mine {
                            Text(ui("My code · %@", mine)).font(.body.weight(.bold).monospacedDigit()).foregroundStyle(.go)
                        }
                        if isSafe {
                            Text(point.safeCodeSummary).font(.body.weight(.semibold).monospacedDigit())
                                .foregroundStyle(point.code == nil ? Color.inkSecondary : .go)
                        } else if let code = point.code {
                            Text(ui("Door code · ") + code).font(.body.bold().monospacedDigit()).foregroundStyle(.go)
                        }
                        if let note = point.desc { Text(note).font(.subheadline).foregroundStyle(.inkSecondary) }
                        if let origin { Text(MapDistance.text(from: origin.point, to: marker.position)).font(.footnote).foregroundStyle(.inkSecondary) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.row)
                .accessibilityHint("Opens this marker on the map")
                Button { showTools.toggle() } label: {
                    Image(systemName: showTools ? "chevron.up" : play.profile.savedPlaces.contains(id) ? "bookmark.fill" : "ellipsis")
                        .foregroundStyle(.go).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Place actions")
            }
            if showTools { PlaceTools(data: data, marker: marker, id: id, editingSafe: $editingSafe) }
        }
        .padding(.vertical, 10)
        .sheet(item: $editingSafe) { target in
            SafeCodeEditor(data: data, target: target).id(progress.activeID)
        }
    }
}
