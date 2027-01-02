import SwiftUI

/// One current action. Longer lists stay one level down so their order never competes with it.
struct NowScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        let play = progress.play(data)
        let step = play.nextStep
        let fresh = play.chapter == 0 && play.storyDone == 0 && play.activeMission == nil
        RootPage(tab: .now) {
            controls
            if progress.saveError != nil {
                Button { router.sheet = .playthroughs } label: {
                    Label("Your progress is not being saved. Tap for details.", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout.weight(.semibold)).foregroundStyle(.caution)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.row).padding(.horizontal, Space.margin)
            }
            ChapterHeading(play: play, fresh: fresh)
            VStack(alignment: .leading, spacing: 14) {
                if fresh, let first = data.missions.first {
                    welcome(first)
                } else {
                    action(step, play: play)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, Space.margin - 4)
            if !fresh { links(play, step: step) }
        }
        .navigationTitle("Home")
        .toolbar(.hidden, for: .navigationBar)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button { router.sheet = .playthroughs } label: {
                ViewThatFits(in: .horizontal) {
                    Label("Save and settings", systemImage: "gearshape.fill").fixedSize()
                    Label("Playthrough", systemImage: "gearshape.fill")
                }
                .frame(minHeight: 44)
            }
            .accessibilityLabel("Save and settings")
            .accessibilityInputLabels([Text("Save and settings"), Text("Playthrough"), Text("Settings")])
            .accessibilityIdentifier("now.settings")
            .accessibilityValue(progress.activeName)
            .accessibilityHint("Opens playthroughs and settings")
            .layoutPriority(1)
            Spacer(minLength: 0)
            Button { router.sheet = .ask } label: {
                Label("Ask", systemImage: "bubble.left.fill")
                    .frame(minHeight: 44)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .font(.callout.weight(.semibold))
        .foregroundStyle(.ink)
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .padding(.top, 4)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    @ViewBuilder private func welcome(_ first: Mission) -> some View {
        Text("Where are you in the story?").headingFont(25).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
        Text("Pick your current mission or the last one you finished. Review the changes before saving.")
            .foregroundStyle(.inkSecondary).fixedSize(horizontal: false, vertical: true)
        Button { router.sheet = .position } label: { Label("Choose a mission", systemImage: "list.bullet") }
            .buttonStyle(.primary).accessibilityIdentifier("now.position")
        Button {
            progress.startMission(first, data: data)
            if progress.active.activeMissionID == first.id { router.open(.missionGuide) }
        } label: { Label("Start with the Prologue", systemImage: "play.fill") }
        .buttonStyle(.secondary).accessibilityIdentifier("now.prologue")
        Button { router.sheet = .backups } label: {
            Label("I have a Leonida backup", systemImage: "square.and.arrow.down")
                .font(.callout.weight(.semibold)).foregroundStyle(.go)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.row)
        .accessibilityIdentifier("now.backup")
    }

    @ViewBuilder private func action(_ step: Playthrough.NextStep, play: Playthrough) -> some View {
        switch step {
        case .guide:
            if let guide = MissionGuide(play) { ActiveGuidePanel(play: play, guide: guide) }
        case .trip(let trip):
            if let id = trip.remaining.first, let pin = data.marker(id) {
                Label("Next stop", systemImage: "location.north.fill").font(.headline).foregroundStyle(.go)
                Text(trip.goals[id].flatMap(data.item)?.title ?? data.item(of: pin.point)?.title ?? pin.point.displayTitle ?? pin.layer.name)
                    .signFont(32).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                Text(trip.progressText).foregroundStyle(.inkSecondary)
                if let end = trip.destination {
                    Label(end.name, systemImage: "flag.checkered").font(.subheadline.weight(.semibold)).foregroundStyle(.ink)
                }
                Button { router.showOnMap(.trip(trip.ids, selected: id)) } label: {
                    Label("Resume trip", systemImage: "map.fill")
                }
                .buttonStyle(.primary).accessibilityIdentifier("now.trip")
                Button("End trip") { progress.undoable(ui("Trip ended")) { progress.endTrip() } }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        case .before(let task, let mission):
            DeadlineAction(play: play, task: task, mission: mission)
        case .story(let option):
            NextMissionCard(play: play, option: option)
        case .activity(let target):
            ActivityCard(play: play, target: target)
        case .checklist(let category):
            let amount = category.amountText(play.count(category)), goal = category.amountText(category.required)
            Label("Next for 100%", systemImage: "checklist").font(.headline).foregroundStyle(.go)
            Text(category.name).signFont(34).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            Text(ui("%@ of %@", amount, goal)).foregroundStyle(.inkSecondary)
            CountBar(value: play.count(category), needed: category.required, total: category.total)
            Button { router.open(.category(category.id)) } label: { Label("Continue checklist", systemImage: "arrow.right") }
                .buttonStyle(.primary)
        case .trophies, .complete:
            Text("100%").signFont(52, weight: .black).foregroundStyle(.go)
            Text("Everything on the list is done.").font(.headline).foregroundStyle(.ink)
            Text(ui("%lld of %lld trophies earned.", play.earnedTrophies, data.trophies.trophies.count)).foregroundStyle(.inkSecondary)
            if case .trophies = step {
                Button("Show the way to platinum") { router.open(.roadmap) }.buttonStyle(.primary)
            }
        }
    }

    @ViewBuilder private func links(_ play: Playthrough, step: Playthrough.NextStep) -> some View {
        let missions = play.nextMissions
        let deadlines = play.deadlines
        VStack(spacing: 0) {
            if case .before(_, let gate) = step {
                HomeLink(title: ui("Then · %@", gate.name), detail: play.endsChapter(gate) ? ui("Save in a new slot first.") : ui("Next story mission"),
                         icon: "flag.fill", id: "now.nextStory") { router.open(.mission(gate.id)) }
            }
            if case .activity = step, let option = play.missionOptions.first {
                HomeLink(title: ui("Story · %@", option.mission.name), detail: ui("Next story mission"),
                         icon: "flag.fill", id: "now.nextStory") { router.open(.mission(option.id)) }
            }
            if !deadlines.isEmpty || !play.timelyJobs.isEmpty {
                HomeLink(title: ui("Missable tasks"), icon: "hourglass", id: "now.deadlines") { router.open(.chapterList(.deadlines)) }
            }
            if play.canRoam {
                HomeLink(title: ui("Chapter plan"), detail: ui("Plan a trip with up to 12 stops"), icon: "map.fill", id: "now.plan") {
                    router.open(.chapterPlan)
                }
            }
            HomeLink(title: ui("Safe codes"), icon: "key.fill", id: "now.codes") { router.open(.codeBook("")) }
            if !missions.isEmpty {
                HomeLink(title: ui("Missions and choices"), icon: "arrow.triangle.branch", id: "now.branches") {
                    router.open(.chapterList(.missions))
                }
            }
            if play.canRoam || play.storyFinished {
                HomeLink(title: ui("Side quests and progress"), icon: "list.bullet", id: "now.activities") {
                    router.open(.chapterList(.activities))
                }
            }
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 10)
    }
}

private struct ChapterHeading: View {
    let play: Playthrough
    let fresh: Bool
    @Environment(Router.self) private var router
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let chapter = play.data.chapter(play.chapter)
        let stats = play.progress(ofChapter: play.chapter)
        VStack(alignment: .leading, spacing: 1) {
            if progress.profiles.count > 1 {
                Label(progress.activeName, systemImage: "person.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.inkSecondary)
                    .lineLimit(2)
                    .padding(.bottom, 3)
            }
            if fresh {
                Text("Leonida 100%").signFont(38).foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
            } else {
                let part = chapter?.shortLabel ?? ui("Chapter %lld", play.chapter)
                let progressText = play.storyFinished ? ui("%lld%% complete", play.percentDone) : ui("%lld of %lld missions", stats.done, stats.total)
                Text((play.storyFinished ? ui("Story done") : part) + " · " + progressText)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary)
                if play.chapter > 0 && !play.storyFinished {
                    Text(chapter?.name ?? "").signFont(29).foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                }
                let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 14))
                layout {
                    Button { router.sheet = .goal } label: {
                        Label(ui("Goal · %@", play.profile.playGoal.shortLabel), systemImage: "target")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.row)
                    .accessibilityLabel("Play goal")
                    .accessibilityValue(play.profile.playGoal.title)
                    .accessibilityIdentifier("now.goal")
                    Button { router.sheet = .position } label: {
                        Label("Change mission", systemImage: "pencil")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.row)
                    .accessibilityIdentifier("now.position")
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: fresh ? 108 : 98, alignment: .leading)
        .padding(.horizontal, Space.margin)
        .padding(.top, 6)
        .padding(.bottom, fresh ? 14 : 4)
        .background(alignment: .trailing) {
            RouteMap(data: play.data, progress: play.roadProgress, insets: EdgeInsets(top: 18, leading: 90, bottom: 20, trailing: 36))
                .frame(width: 212, height: 128)
                .clipped()
                .mask {
                    LinearGradient(colors: [.clear, .white.opacity(0.35), .white], startPoint: .leading, endPoint: .trailing)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.23),
                                                      .init(color: .white, location: 0.64), .init(color: .clear, location: 1)],
                                             startPoint: .top, endPoint: .bottom))
                }
                .opacity(typeSize >= .xxLarge ? 0.18 : 0.75)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

struct HomeLink: View {
    let title: String
    var detail: String?
    let icon: String
    let id: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: icon).foregroundStyle(.go).frame(width: 24).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.ink)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(.inkSecondary) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.road)
            }
            .frame(minHeight: 44)
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) { Hairline().padding(.leading, 38) }
        }
        .buttonStyle(.row)
        .accessibilityIdentifier(id)
    }
}
