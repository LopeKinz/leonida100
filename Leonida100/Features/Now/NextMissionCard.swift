import SwiftUI

struct NextMissionCard: View {
    let play: Playthrough
    let option: ChapterPlan.Option
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    private var mission: Mission { option.mission }

    var body: some View {
        let data = play.data
        let stage = play.stage(for: mission.id)
        Label("Next story mission", systemImage: "flag.fill").font(.headline).foregroundStyle(.go)
        HStack(spacing: 12) {
            MissionShield(number: mission.number, size: 26)
            VStack(alignment: .leading, spacing: 4) {
                Text(mission.name).signFont(mission.name.count > 25 ? 28 : 33).foregroundStyle(.ink)
                Text([stage?.part?.character ?? mission.character, stage?.usesMissionStart == false ? nil : mission.region].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.inkSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        if let stage, stage.hasParts {
            Text([stage.partLabel, stage.part?.title].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
        }
        Text(stage?.instruction ?? mission.trigger).font(.body).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
        if let wait = mission.wait, stage?.hasParts != true {
            Label(wait, systemImage: "clock").font(.subheadline).foregroundStyle(.inkSecondary)
        }
        if let needs = mission.needs, stage?.hasNext != true {
            Label(needs, systemImage: "backpack.fill").font(.subheadline).foregroundStyle(.ink)
        }
        if play.endsChapter(mission), stage?.hasNext != true {
            Label("Point of no return. Save in a separate slot in GTA VI first.", systemImage: "exclamationmark.triangle.fill")
                .font(.callout.weight(.semibold)).foregroundStyle(.caution)
        } else if stage?.hasNext != true && (option.opens > 0 || option.lost > 0) {
            Label(option.explanation, systemImage: "arrow.triangle.branch")
                .font(.subheadline).foregroundStyle(option.lost == 0 ? Color.inkSecondary : .caution)
        }
        if let pickup = play.lost(byStarting: mission).first(where: { $0.isDuringMission }) {
            Button { router.open(pickup.route) } label: {
                Label(ui("During the mission: %@", pickup.title), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout.weight(.medium)).multilineTextAlignment(.leading)
                    .foregroundStyle(.caution).frame(minHeight: 44)
            }.buttonStyle(.row)
        }
        NowGlitchWarning(play: play, target: mission.id)
        MissionGuideButton(id: mission.id) { progress.startMission(mission, data: data) }
            .accessibilityIdentifier("now.start")
        HomeActions(title: ui("Details"), symbol: "info.circle", focus: stage?.usesMissionStart == false ? nil : data.mapFocus(mission)) {
            router.open(.mission(mission.id))
        }
    }
}

struct ActivityCard: View {
    let play: Playthrough
    let target: ActivitySuggestion
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        let category = target.category
        let job = category.id == "optional"
        Label(job ? ui("Side quest") : ui("Next for 100%"), systemImage: job ? "flag.fill" : "checklist")
            .font(.headline).foregroundStyle(.go)
        Text(target.title).signFont(target.title.count > 25 ? 28 : 33).foregroundStyle(.ink)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
        if !play.isComplete(category) {
            Text(category.name + " · " + ui("%@ of %@", category.amountText(play.count(category)), category.amountText(category.required)))
                .font(.subheadline.weight(.medium)).foregroundStyle(.inkSecondary)
        }
        Text(target.reason).font(.body).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
        if job, let item = target.item {
            if let trigger = item.trigger, trigger != target.reason && item.timing == nil {
                Text(trigger).font(.callout).foregroundStyle(.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            NowGlitchWarning(play: play, target: item.id)
            MissionGuideButton(id: item.id) { progress.startMission(item, data: play.data) }
        } else {
            Button { router.open(target.route) } label: { Label("View task", systemImage: "arrow.right") }
                .buttonStyle(.primary)
        }
        if play.canPostpone(target) {
            HomeActions(title: job ? ui("Later") : ui("Another category"), symbol: "arrow.uturn.right", focus: target.mapFocus) {
                progress.undoable(ui("Set aside for this chapter")) { progress.suggestLater(target.laterID) }
            }
        } else if let focus = target.mapFocus {
            Button { router.showOnMap(focus) } label: { Label("Map", systemImage: "map") }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("now.map")
        }
    }
}

struct DeadlineAction: View {
    let play: Playthrough
    let task: Playthrough.Deadline
    let mission: Mission
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    private var hint: String? {
        switch task {
        case .missable(let warning):
            if warning.status == "unverified" { return warning.note ?? warning.trigger }
            return warning.trigger
        case .quest(let quest): return quest.timing ?? quest.trigger ?? quest.goal
        }
    }

    var body: some View {
        Label(task.priorityLabel, systemImage: "hourglass").font(.headline).foregroundStyle(.caution)
        Text(task.title).signFont(task.title.count > 30 ? 28 : 32).foregroundStyle(.ink)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
        Text(task.timingLabel(before: mission))
            .font(.callout.weight(.semibold)).foregroundStyle(.caution)
        if let hint, hint != task.title {
            Text(hint).font(.callout).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
        }
        Button { router.open(task.route) } label: { Label("View task", systemImage: "arrow.right") }
            .buttonStyle(.primary).accessibilityIdentifier("now.task")
        HomeActions(title: ui("Update status"), symbol: "checkmark.circle", focus: task.mapFocus(play.data)) {
            changes = true
        }
        .confirmationDialog(task.title, isPresented: $changes, titleVisibility: .visible) {
            Button("Done") { progress.press(task, data: play.data) }
            Button("Missed") { progress.miss(task, data: play.data) }
            Button("Cancel", role: .cancel) {}
        }
    }

    @State private var changes = false
}

private struct HomeActions: View {
    let title: String
    let symbol: String
    let focus: MapFocus?
    let action: () -> Void
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button(action: action) {
                Label(title, systemImage: symbol).frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("now.secondary")
            if let focus {
                Button { router.showOnMap(focus) } label: {
                    Label(mapLabel(focus), systemImage: "map").frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("now.map")
            }
        }
        .buttonStyle(.row)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.ink)
        .padding(.bottom, -6)
    }

    private func mapLabel(_ focus: MapFocus) -> String {
        if case .place = focus { return ui("Area") }
        return ui("Map")
    }
}
