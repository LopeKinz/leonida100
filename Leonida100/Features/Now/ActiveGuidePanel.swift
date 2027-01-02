import SwiftUI

/// A glance while playing should give the code and the next useful clue without leaving Now.
struct ActiveGuidePanel: View {
    let play: Playthrough
    let guide: MissionGuide
    @Environment(Router.self) private var router

    var body: some View {
        let linked = guide.openLinked
        let check = guide.checks.first { $0.outcome == .open }
        let warnings = play.activeMission.map { play.lost(byStarting: $0) } ?? []
        let warning = warnings.first { !$0.isDuringMission }
        VStack(alignment: .leading, spacing: 12) {
            Label("Guide active", systemImage: "play.fill")
                .font(.subheadline.weight(.bold)).foregroundStyle(.go)
            HStack(spacing: 12) {
                if let mission = play.activeMission { MissionShield(number: mission.number, size: 26) }
                Text(guide.name).signFont(guide.name.count > 23 ? 28 : 33).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let stage = play.activeStage, stage.hasParts {
                Label([stage.partLabel, stage.part?.title].compactMap { $0 }.joined(separator: " · "), systemImage: "list.number")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                Text(stage.instruction).font(.callout).foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let id = play.activeMission?.id ?? play.activeQuest?.id {
                NowGlitchWarning(play: play, target: id)
            }
            if let pin = guide.focus, let id = pin.point.id {
                let coded = pin.point.code != nil || pin.layer.key == MapLayerInfo.safes
                Button { router.showOnMap(.guide(linked.compactMap(\.point.id), selected: id)) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: coded ? "key.fill" : "mappin.circle.fill")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(pin.point.displayTitle ?? pin.layer.name).font(.subheadline.weight(.semibold)).foregroundStyle(.ink)
                            if coded { Text(play.codeText(for: pin)).font(.title3.bold().monospacedDigit()) }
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
            }
            if let code = guide.codes.first, !guide.linked.contains(where: { $0.point.code != nil }) {
                Label(code, systemImage: "key.fill")
                    .font(.headline.monospacedDigit()).foregroundStyle(.go).textSelection(.enabled)
            }
            if let check {
                Label(check.text, systemImage: "hourglass").font(.callout.weight(.medium)).foregroundStyle(.caution)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let warning {
                Button { router.open(warning.route) } label: {
                    Label(ui("Check this task: %@", warning.title), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.caution).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.row)
            } else if play.activeStage?.hasParts != true, let text = play.activeQuest?.goal ?? guide.openHints.first ?? (guide.checks.isEmpty ? guide.facts.first : nil) {
                Text(text).font(.callout).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            }
            if linked.count > 1 {
                Text(ui("%lld linked places still open", linked.count))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.inkSecondary)
            }
            Button { router.open(.missionGuide) } label: { Label("Continue guide", systemImage: "book.fill") }
                .buttonStyle(.primary)
                .accessibilityIdentifier("now.resume")
        }
    }
}

struct NowGlitchWarning: View {
    let play: Playthrough
    let target: String
    @Environment(Router.self) private var router

    var body: some View {
        if let note = play.firstGlitchWarning(for: target) {
            Button { router.open(.glitch(note.id)) } label: {
                Label(note.status.title + " · " + note.title, systemImage: note.symbol)
                    .font(.callout.weight(.semibold)).foregroundStyle(.caution)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.row)
            .accessibilityIdentifier("now.glitch.\(note.id)")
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
