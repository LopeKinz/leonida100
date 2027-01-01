import SwiftUI

struct MissionGuideScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let play = progress.play(data)
        if let guide = MissionGuide(play) {
            DetailPage(title: guide.name) {
                VStack(alignment: .leading, spacing: 8) {
                    Label(ui("In progress · ") + play.profile.name, systemImage: "play.fill")
                        .font(.subheadline.weight(.bold)).foregroundStyle(.go)
                    Text(guide.name).signFont(40).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                    if let m = play.activeMission {
                        Text(m.character + " · " + m.region).foregroundStyle(.inkSecondary)
                        if let needs = m.needs { Fact(label: ui("You need"), symbol: "backpack.fill", text: needs) }
                    } else if let quest = play.activeQuest {
                        StatusNote(status: quest.status)
                        if let timing = quest.timing { Label(timing, systemImage: "hourglass").foregroundStyle(.caution) }
                        if let goal = quest.goal { Text(goal).foregroundStyle(.ink) }
                        if let tip = quest.tip { Text(tip).foregroundStyle(.inkSecondary) }
                    }
                    if let start = guide.start {
                        Button {
                            if let mission = play.activeMission { router.showOnMap(.mission(mission.id)) }
                            else if let quest = play.activeQuest { router.showOnMap(.item(quest.id)) }
                        } label: { Label(start.label, systemImage: "mappin.circle.fill").frame(minHeight: 44) }
                        .buttonStyle(.row).foregroundStyle(.go)
                    }
                }
                .padding(.horizontal, Space.margin).padding(.top, 12)
            } content: {
                details(guide, play)
            } actions: {
                Button("Mark done") {
                    if let m = play.activeMission { progress.tick(m, data: data) }
                    else if let quest = play.activeQuest { progress.tick(quest, data: data) }
                    if progress.active.activeMissionID == nil { dismiss() }
                }
                .buttonStyle(.primary)
            } tools: {
                Button("Stop guide") {
                    progress.undoable(ui("Guide stopped")) { progress.stopMission() }
                    dismiss()
                }
                    .accessibilityHint("Leaves this mission unfinished")
            }
        } else {
            EmptyHint(title: ui("No active mission"), text: ui("Start a guide from Now or an open side quest."), symbol: "flag")
                .padding(Space.margin).pageBackground()
        }
    }

    @ViewBuilder private func details(_ guide: MissionGuide, _ play: Playthrough) -> some View {
        if !guide.codes.isEmpty {
            PageSection(ui("Mission codes")) {
                ForEach(guide.codes, id: \.self) { code in
                    Label(code, systemImage: "key.fill")
                        .font(.headline.monospacedDigit()).foregroundStyle(.go).textSelection(.enabled)
                        .padding(.horizontal, Space.margin)
                }
            }
        }
        if !guide.linked.isEmpty {
            let done = guide.linked.filter { play.isFound($0.point) }.count
            PageSection(ui("Mission locations"), detail: ui("%lld of %lld", done, guide.linked.count)) {
                GuidePins(data: data, markers: guide.linked)
            }
        }
        if let m = play.activeMission {
            PreparationSection(data: data, mission: m)
            if let text = m.description {
                PageSection(ui("What you do")) {
                    Text(text).font(.body).lineSpacing(3).foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, Space.margin)
                }
            }
            ChoicesAhead(data: data, missions: [m])
        }
        if !guide.facts.isEmpty {
            PageSection(ui("Did you know?")) {
                ForEach(guide.facts, id: \.self) { fact in
                    FactRow(symbol: "lightbulb.fill") { Text(fact).foregroundStyle(.ink) }.padding(.horizontal, Space.margin)
                }
            }
        }
        if let origin = guide.start, !guide.nearby.isEmpty {
            PageSection(ui("Around the start")) {
                Text("Unfound places within 300 m of \(origin.label). These are optional and may only be accessible in free roam.")
                    .font(.subheadline).foregroundStyle(.inkSecondary).padding(.horizontal, Space.margin)
                ForEach(guide.nearby) { group in
                    SectionHeader(ui(group.id), detail: "\(group.markers.count)")
                    GuidePins(data: data, markers: group.markers, origin: origin)
                }
            }
        }
        if let m = play.activeMission {
            AfterwardsSection(data: data, mission: m)
        } else if let reward = play.activeQuest?.reward {
            PageSection(ui("Reward")) { Text(reward).foregroundStyle(.ink).padding(.horizontal, Space.margin) }
        }
        SourceFooter(sources: play.activeMission?.sources ?? play.activeQuest?.sources ?? [])
            .padding(.horizontal, Space.margin).padding(.top, 14)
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
            if showTools { PlaceTools(data: data, marker: marker, id: id) }
        }
        .padding(.vertical, 10)
    }
}
