import SwiftUI

/// A glance while playing should give the code and the next useful clue without leaving Now.
struct ActiveGuidePanel: View {
    let play: Playthrough
    let guide: MissionGuide
    @Environment(Router.self) private var router

    var body: some View {
        let linked = guide.linked.filter { !play.isFound($0.point) }
        let useful = linked.first { $0.point.code != nil || $0.layer.key == MapLayerInfo.safes }
        let warnings = play.activeMission.map { play.lost(byStarting: $0) } ?? []
        let warning = warnings.first(where: \.isDuringMission) ?? warnings.first
        VStack(alignment: .leading, spacing: 12) {
            Label("Guide active", systemImage: "play.fill")
                .font(.subheadline.weight(.bold)).foregroundStyle(.go)
            HStack(spacing: 12) {
                if let mission = play.activeMission { MissionShield(number: mission.number, size: 26) }
                Text(guide.name).signFont(guide.name.count > 23 ? 28 : 33).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let pin = useful, let id = pin.point.id {
                Button { router.showOnMap(.stops(guide.linked.compactMap(\.point.id), selected: id)) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "key.fill")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(pin.point.displayTitle ?? pin.layer.name).font(.subheadline).foregroundStyle(.ink)
                            Text(play.codeText(for: pin)).font(.title3.bold().monospacedDigit())
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "map.fill")
                    }
                    .foregroundStyle(.go)
                    .padding(12)
                    .multilineTextAlignment(.leading)
                    .background(.well, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.row)
            } else if let code = guide.codes.first {
                Label(code, systemImage: "key.fill")
                    .font(.headline.monospacedDigit()).foregroundStyle(.go).textSelection(.enabled)
            }
            if let warning {
                Button { router.open(warning.route) } label: {
                    Label(warning.isDuringMission ? ui("During the mission: %@", warning.title) : ui("Check this task: %@", warning.title), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.caution).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.row)
            }
            if let text = play.activeQuest?.goal ?? guide.facts.first ?? play.activeMission?.trigger, warning == nil {
                Text(text).font(.callout).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            }
            if !linked.isEmpty {
                Text(linked.count == 1 ? ui("One linked place left") : ui("%lld linked places still open", linked.count))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.inkSecondary)
            }
            Button { router.open(.missionGuide) } label: { Label("Continue guide", systemImage: "book.fill") }
                .buttonStyle(.primary)
                .accessibilityIdentifier("now.resume")
        }
    }
}

struct TimelyJobs: View {
    let jobs: [Item]
    @Environment(Router.self) private var router

    var body: some View {
        if !jobs.isEmpty {
            PageSection(ui("Watch for these signals")) {
                ForEach(jobs) { job in
                    FactLink(label: job.title, symbol: "hourglass", text: job.timing ?? "") { router.open(.item(job.id)) }
                        .padding(.horizontal, Space.margin)
                }
            }
        }
    }
}
