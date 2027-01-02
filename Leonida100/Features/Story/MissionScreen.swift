import SwiftUI

struct MissionScreen: View {
    let data: GameData
    let mission: Mission
    @Environment(ProgressStore.self) private var progress
    @State private var showsSpoilers = false

    var body: some View {
        let play = progress.play(data), isDone = play.isDone(mission.id), isReady = play.isReady(mission)
        let stage = play.stage(for: mission.id)
        let canGuide = play.canStartPart(mission)
        let started = progress.active.missionStages[mission.id] != nil
        let showPlace = isDone || (!canGuide && !started) || stage?.usesMissionStart != false
        let spot = data.map == nil || !showPlace ? nil : mission.location
        DetailPage(title: mission.name, hasHero: spot != nil) {
            VStack(alignment: .leading, spacing: 0) {
                if let spot { MissionHero(data: data, mission: mission, spot: spot) }
                MissionTitle(mission: mission, chapter: data.chapter(mission.chapter), isDone: isDone)
                    .padding(.top, spot == nil ? 12 : -34)
            }
        } content: {
            if isDone { MissionContinuation(play: play, mission: mission) }
            if let stage, !isDone, (stage.hasParts || stage.isWaiting), canGuide || started {
                MissionPartPanel(play: play, stage: stage)
            }
            MissionFacts(data: data, mission: mission, character: isDone || (!canGuide && !started) ? mission.character : stage?.part?.character ?? mission.character,
                         showsPlace: showPlace, canGuide: canGuide && stage?.hasNext != true && stage?.isWaiting != true,
                         showsStart: isDone || (!canGuide && !started) || (stage?.hasParts != true && stage?.isWaiting != true),
                         needsSave: !isDone && !play.endsChapter(mission) && play.deservesBackupSave(mission))
                .padding(.top, 12)
            if !isDone && !isReady && !canGuide { PrerequisiteSection(play: play, mission: mission) }
            if (isDone || stage?.hasNext != true) && (play.endsChapter(mission) || mission.loses?.isEmpty == false) {
                NoReturnBand(mission: mission, chapter: data.chapter(mission.chapter), isDone: isDone).padding(.top, 16)
            }
            if play.hasReached(mission) || canGuide {
                GlitchLinks(play: play, ids: [mission.id] + (mission.guidePoints ?? []), isCurrent: canGuide)
            }
            PreparationSection(data: data, mission: mission)
            if play.hasReached(mission) || showsSpoilers {
                GuideCodes(codes: codes(play))
            }
            MissionStorySection(mission: mission, decisions: data.decisions(in: mission), isOpen: play.hasReached(mission), isRevealed: $showsSpoilers)
            AfterwardsSection(data: data, mission: mission)
            NeighbourButtons(previous: data.mission(before: mission), next: data.mission(after: mission))
            SourceFooter(sources: sources)
                .padding(.horizontal, Space.margin)
                .padding(.top, 14)
        } actions: {
            MissionActions(data: data, mission: mission, canGuide: canGuide, showsPlace: showPlace)
        } tools: {
            ReportMenu(name: mission.name, id: mission.id)
        }
    }

    /// Some combinations are attached to a door or safe rather than the mission text.
    private func codes(_ play: Playthrough) -> [String] {
        let linked = (mission.guidePoints ?? []).compactMap(data.marker).filter {
            $0.point.code != nil || $0.layer.key == MapLayerInfo.safes
        }
        return distinct((mission.guideCodes ?? []) + linked.map { play.codeText(for: $0) })
    }

    private var sources: [String] {
        distinct(mission.sources + data.decisions(in: mission).flatMap(\.sources))
    }
}

struct MissionGuideButton: View {
    let id: String
    let start: () -> Void
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var replacing = false

    var body: some View {
        let active = progress.active.activeMissionID
        let isActive = active == id
        let isPaused = progress.active.missionStages[id]?.wait != nil
        Button {
            if active != nil && !isActive { replacing = true } else { openGuide() }
        } label: {
            Label(isActive ? ui("Continue guide") : isPaused ? ui("Playable now · Resume") : ui("Start mission guide"),
                  systemImage: isActive ? "book.fill" : "play.fill")
        }
        .buttonStyle(.primary)
        .accessibilityHint(isActive ? ui("Opens the current guide") : ui("Opens the guide without marking the mission as done"))
        .confirmationDialog("Switch guides?", isPresented: $replacing, titleVisibility: .visible) {
            Button("Switch guides") { openGuide() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your previous mission stays open. Your checks are saved.")
        }
    }

    private func openGuide() {
        if progress.active.activeMissionID != id { start() }
        guard progress.active.activeMissionID == id else { return }
        // A decision in the guide can open the same mission's details.
        if let path = router.paths[router.tab], path.dropLast().last == .missionGuide {
            router.paths[router.tab] = Array(path.dropLast())
        } else {
            router.open(.missionGuide)
        }
    }
}

extension Router {
    /// Return to the list or page that opened the guide. Keep the current screen if the backup failed.
    func returnAfterCompleting(_ id: String, progress: ProgressStore) {
        guard progress.active.checked.contains(id), var path = paths[tab] else { return }
        while let last = path.last, last == .mission(id) || last == .item(id) || (last == .missionGuide && progress.active.activeMissionID == nil) {
            path.removeLast()
        }
        paths[tab] = path
    }
}

/// Completing a mission can close unfinished side jobs. Never do that silently.
struct MissionFinishButton: View {
    let data: GameData
    let mission: Mission
    let title: String
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var confirms = false

    private var followUp: MissionPart? {
        guard let id = mission.continuation, let quest = data.item(id),
              progress.play(data).outcome(quest) == .open else { return nil }
        return quest.parts?.first
    }

    private var question: String { followUp?.question ?? ui("Finish with open tasks?") }

    private var warning: String? {
        let play = progress.play(data)
        let names = play.lost(byStarting: mission).map(\.title)
        let reminders = play.guideChecks(mission).filter { $0.pickup == nil && $0.outcome == .open }
        var paragraphs: [String] = []
        if !names.isEmpty {
            let examples = names.count > 2 ? ui("%@, %@, plus %lld more", names[0], names[1], names.count - 2) : names.joined(separator: ui(" and "))
            paragraphs.append(ui("Open tasks with a deadline may be marked as missed.") + "\n" + examples)
        }
        if !reminders.isEmpty {
            paragraphs.append(ui("Before you finish") + "\n" + reminders.map(\.text).joined(separator: "\n"))
        }
        return paragraphs.isEmpty ? nil : paragraphs.joined(separator: "\n\n")
    }

    private func finish(pathID: String? = nil) {
        progress.tick(mission, data: data, pathID: pathID)
        if let id = mission.continuation, progress.active.activeMissionID == id, progress.active.checked.contains(mission.id) {
            if router.paths[router.tab]?.last != .missionGuide { router.open(.missionGuide) }
            return
        }
        router.returnAfterCompleting(mission.id, progress: progress)
        if let id = mission.continuation, progress.active.checked.contains(mission.id), progress.active.missionStages[id] != nil {
            router.select(.now)
        }
    }

    var body: some View {
        Button {
            if warning == nil && followUp?.paths == nil { finish() } else { confirms = true }
        } label: {
            Label(title, systemImage: "checkmark").frame(minHeight: 44)
        }
        .confirmationDialog(question, isPresented: $confirms, titleVisibility: .visible) {
            if let paths = followUp?.paths {
                ForEach(paths) { path in
                    Button(path.title) { finish(pathID: path.id) }
                }
                Button("Decide later") { finish() }
            } else {
                Button("Complete mission") { finish() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(warning ?? ui("This part counts for the story. The rest is optional."))
        }
    }
}

/// The real map around the start. Tapping it opens the big one.
private struct MissionHero: View {
    let data: GameData
    let mission: Mission
    let spot: MapSpot
    @Environment(Router.self) private var router

    private let height: CGFloat = 230
    /// Taller than what is visible, so that the pin sits below the navigation bar.
    private let mapHeight: CGFloat = 280

    var body: some View {
        Button { router.showOnMap(.mission(mission.id)) } label: {
            MapPreview(data: data, spots: [spot.point], above: Space.pull)
                .overlay { name }
                .frame(height: mapHeight)
                .frame(height: height, alignment: .top)
                .clipShape(OpenTop())
                .overlay { HeroScrim() }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Map around \(spot.label)")
        .accessibilityHint("Opens the map")
    }

    /// Next to the pin in the middle of the map; long names wrap instead of leaving the screen.
    private var name: some View {
        HStack(spacing: 0) {
            Color.clear
            Text(spot.label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.ink)
                .shadow(color: .page, radius: 2)
                .shadow(color: .page, radius: 4)
                .multilineTextAlignment(.leading)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .padding(.leading, 22)
                .padding(.trailing, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct MissionTitle: View {
    let mission: Mission
    let chapter: Chapter?
    let isDone: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Names run from "VC Baby" to 54 characters; a word must never break in the middle.
    private var size: CGFloat {
        let longestWord = mission.name.split(separator: " ").map(\.count).max() ?? 0
        let size = min(mission.name.count <= 14 ? 40 : mission.name.count <= 26 ? 34 : 29, 410 / CGFloat(max(longestWord, 1)))
        return typeSize.isAccessibilitySize ? size * 0.7 : size
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 14))
        VStack(alignment: .leading, spacing: 8) {
            layout {
                MissionShield(number: mission.number, size: 28)
                Text(mission.name).signFont(size).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let chapter { chapterLine(chapter) }
            if isDone { DoneLabel(word: ui("Done")) }
        }
        .padding(.horizontal, Space.margin)
    }

    private func chapterLine(_ chapter: Chapter) -> some View {
        Text(chapter.label).font(.subheadline.weight(.medium)).foregroundStyle(.inkSecondary)
    }
}

/// Who, where, how it starts and what it takes.
private struct MissionFacts: View {
    let data: GameData
    let mission: Mission
    let character: String
    let showsPlace: Bool
    let canGuide: Bool
    let showsStart: Bool
    let needsSave: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var who: String { character.replacingOccurrences(of: " & ", with: ui(" and ")) }

    private var place: String {
        guard let area = mission.area, !mission.region.localizedCaseInsensitiveContains(area) else { return mission.region }
        return "\(mission.region), \(area)"
    }

    private var startSymbol: String {
        switch mission.triggerType {
        case "call": return "phone.fill"
        case "text": return "message.fill"
        case "auto": return "play.fill"
        case "time": return "clock.fill"
        default: return "flag.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                HStack(spacing: 8) {
                    CharacterDots(character: character, size: 24)
                    Text(who).font(.body.weight(.semibold)).foregroundStyle(.ink)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("You play \(who)")
                if canGuide {
                    MissionFinishButton(data: data, mission: mission, title: mission.continuation == nil ? ui("Mark done") : ui("Part %lld done", 1))
                        .buttonStyle(.row)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.go)
                }
            }
            if showsPlace { row("mappin.and.ellipse") { Text(place).placeFont(.body) } }
            if showsStart {
                row(startSymbol) { Text(mission.trigger) }
                if let wait = mission.wait { row("hourglass") { Text(wait) } }
            }
            if let needs = mission.needs, showsStart || canGuide {
                row("key.fill") {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("You need").font(.footnote.weight(.medium)).foregroundStyle(.inkTertiary)
                        Text(needs)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if needsSave {
                row("square.and.arrow.down.fill", color: .caution) { Text("Save in a new slot before you start. Something is lost for good.") }
            }
        }
        .padding(.horizontal, Space.margin)
    }

    private func row<Content: View>(_ symbol: String, color: Color = .inkSecondary, @ViewBuilder content: () -> Content) -> some View {
        FactRow {
            Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(color).accessibilityHidden(true)
        } content: {
            content().font(.callout.weight(.medium)).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
        }
        .overlay(alignment: .top) { Hairline() }
    }
}

private struct MissionActions: View {
    let data: GameData
    let mission: Mission
    let canGuide: Bool
    let showsPlace: Bool
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var asksForPath = false

    var body: some View {
        let play = progress.play(data), isDone = play.isDone(mission.id)
        HStack(spacing: 12) {
            if isDone {
                Button { progress.tick(mission, data: data) } label: {
                    Label("Mark as open", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.secondary)
            } else if canGuide {
                MissionGuideButton(id: mission.id) { progress.startMission(mission, data: data) }
            } else if let pending = play.waitingMissions.first(where: { $0.id == mission.id }),
                      let required = pending.blockedBy.first {
                Button { router.open(.mission(required.id)) } label: {
                    Label(ui("Complete first · %@", required.name), systemImage: "arrow.right")
                }.buttonStyle(.primary)
            } else {
                Button { asksForPath = true } label: {
                    Label("Mark done", systemImage: "checkmark")
                }
                .buttonStyle(.secondary)
            }
            if showsPlace, let focus = data.mapFocus(mission) {
                GlassButton(title: mission.location == nil ? ui("Show the area on the map") : ui("Show on map"), symbol: "map.fill", size: 54) { router.showOnMap(focus) }
            }
        }
        .confirmationDialog(mission.name, isPresented: $asksForPath, titleVisibility: .visible) {
            let path = play.path(to: mission), open = path.filter { !play.isDone($0.id) }.count
            if open > 1 {
                Button("Mark all \(open) up to here") {
                    progress.markDone(path, data: data)
                    router.returnAfterCompleting(mission.id, progress: progress)
                }
            }
            Button(open > 1 ? ui("Only this one") : ui("Mark done")) {
                progress.tick(mission, data: data)
                router.returnAfterCompleting(mission.id, progress: progress)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Open tasks with a deadline may be marked as missed.")
        }
    }
}
