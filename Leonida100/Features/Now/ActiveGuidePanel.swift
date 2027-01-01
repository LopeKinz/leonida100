import SwiftUI

/// A glance while playing should give the code and the next useful clue without leaving Now.
struct ActiveGuidePanel: View {
    let play: Playthrough
    let guide: MissionGuide
    @Environment(Router.self) private var router

    var body: some View {
        let linked = guide.linked.filter { !play.isFound($0.point) }
        let useful = linked.first { $0.point.code != nil || $0.layer.key == MapLayerInfo.safes }
        let warning = play.activeMission.flatMap { play.lost(byStarting: $0).first }
        VStack(alignment: .leading, spacing: 12) {
            Label("In progress", systemImage: "play.fill")
                .font(.subheadline.weight(.bold)).foregroundStyle(.go)
            HStack(spacing: 12) {
                if let mission = play.activeMission { MissionShield(number: mission.number) }
                Text(guide.name).signFont(38).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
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
                    Label(warning.title, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.caution).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.row)
            }
            if let text = play.activeQuest?.goal ?? guide.facts.first ?? play.activeMission?.trigger {
                Text(text).font(.callout).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            }
            if !linked.isEmpty {
                Text(ui("%lld linked places still open", linked.count))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.inkSecondary)
            }
            Button { router.open(.missionGuide) } label: { Label("Continue guide", systemImage: "book.fill") }
                .buttonStyle(.primary)
                .accessibilityIdentifier("now.resume")
        }
        .padding(.horizontal, Space.margin).padding(.vertical, 16)
        .background(.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

struct TimelyJobs: View {
    let play: Playthrough
    @Environment(Router.self) private var router

    var body: some View {
        let jobs = play.timelyJobs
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
