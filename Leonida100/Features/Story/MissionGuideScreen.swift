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
                    dismiss()
                }
                .buttonStyle(.primary)
            } tools: {
                Button("Stop guide") { progress.stopMission(); dismiss() }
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
            PageSection(ui("Mission locations")) { GuidePins(data: data, markers: guide.linked) }
        }
        if let m = play.activeMission {
            PreparationSection(data: data, mission: m)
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

private struct GuidePins: View {
    let data: GameData
    let markers: [GameData.PlacedMarker]
    var origin: MapSpot?
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let shown = origin == nil || expanded ? markers : Array(markers.prefix(4))
            ForEach(shown, id: \.point.id) { marker in
                let point = marker.point
                if let id = point.id {
                    Button { router.showOnMap(.stops([id], selected: id)) } label: {
                        HStack(spacing: 10) {
                            SymbolDisc(url: data.iconURL(marker.layer), fallback: "mappin")
                            VStack(alignment: .leading, spacing: 4) {
                                Text(MapMarker(point, layer: marker.layer).name(data)).font(.headline).foregroundStyle(.ink)
                                if marker.layer.key == MapLayerInfo.safes {
                                    Text(point.safeCodeSummary).font(.body.weight(.semibold).monospacedDigit()).foregroundStyle(.go)
                                } else if let code = point.code {
                                    Text(ui("Door code · ") + code).font(.body.bold().monospacedDigit()).foregroundStyle(.go)
                                }
                                if let note = point.desc { Text(note).font(.subheadline).foregroundStyle(.inkSecondary) }
                                if let origin { Text(MapDistance.text(from: origin.point, to: marker.position)).font(.footnote).foregroundStyle(.inkSecondary) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                            if progress.play(data).isFound(point) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.go).accessibilityLabel("Found")
                            }
                            Image(systemName: "map").foregroundStyle(.inkSecondary).accessibilityHidden(true)
                        }
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.row)
                    .accessibilityHint("Opens this marker on the map")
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
