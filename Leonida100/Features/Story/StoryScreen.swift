import SwiftUI

private enum StoryPage: String { case missions, choices, endings }

struct StoryScreen: View {
    let data: GameData
    @AppStorage("storyPage") private var page = StoryPage.missions
    /// nil follows the current chapter. Browsing a different one never changes the save.
    @State private var browsing: Int?
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        let current = progress.play(data).chapter
        let chapter = data.chapter(browsing) ?? data.chapter(current) ?? data.chapters.first
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Text("Story").signFont(34).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if page == .missions, let chapter { chapterPicker(chapter, current: current) }
                }
                SegmentedSwitch(title: ui("Part of the story"), options: [(.missions, ui("Missions")), (.choices, ui("Choices")), (.endings, ui("Endings"))], selection: $page)
            }
            .padding(.horizontal, Space.margin)
            .padding(.vertical, 10)
            Hairline()
            RootPage(tab: .story) {
                switch page {
                case .missions:
                    if let chapter { MissionRoad(data: data, chapter: chapter) }
                case .choices: ChoicesPage(data: data)
                case .endings: EndingsPage(data: data)
                }
            }
            // A different chapter or section starts at its own heading, never halfway down the last list.
            .id(page == .missions ? "missions-\(chapter?.number ?? 0)" : page.rawValue)
        }
        .onChange(of: progress.activeID) { browsing = nil }
        .onChange(of: current) { browsing = nil }
        .onChange(of: router.scrollToTop[.story]) { browsing = nil }
        .pageBackground()
        .navigationTitle("Story")
        .toolbar(.hidden, for: .navigationBar)
    }

    private func chapterPicker(_ chapter: Chapter, current: Int) -> some View {
        Menu {
            ForEach(data.chapters) { option in
                Button {
                    browsing = option.number == current ? nil : option.number
                } label: {
                    if option.number == current {
                        Label(ui("%@ · current", option.label), systemImage: "location.fill")
                    } else {
                        Text(option.label)
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(chapter.shortLabel).font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
            }
            .foregroundStyle(.go)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(.surface, in: Capsule())
        }
        .accessibilityLabel("Choose chapter")
        .accessibilityValue(chapter.label)
    }
}

// MARK: - Missions

private struct MissionRoad: View {
    let data: GameData
    let chapter: Chapter
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsDone = false

    var body: some View {
        let play = progress.play(data), missions = data.missions(in: chapter.number)
        let count = play.progress(ofChapter: chapter.number)
        let visible = showsDone || count.done == count.total ? missions : missions.filter {
            !play.isDone($0.id) || $0.continuation.flatMap(data.item).map(play.isUnlocked) == true
        }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(chapter.name).signFont(30).foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    if let place = chapter.place { Text(place.label).font(.subheadline).foregroundStyle(.inkSecondary) }
                }
                Spacer(minLength: 0)
                ChapterMenu(data: data, chapter: chapter)
            }
            ProgressView(value: Double(count.done), total: Double(max(1, count.total)))
                .tint(.go).accessibilityHidden(true)
            let summary = typeSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 10))
            summary {
                Text(ui("%lld of %lld complete", count.done, count.total))
                    .monospacedDigit().foregroundStyle(.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                if count.done > 0, count.done < count.total {
                    Button {
                        showsDone.toggle()
                    } label: {
                        Label(showsDone ? ui("Only open") : ui("Show all"), systemImage: showsDone ? "line.3.horizontal.decrease.circle" : "list.bullet")
                            .foregroundStyle(.go).frame(minHeight: 44)
                    }
                    .buttonStyle(.row)
                }
            }
            .font(.subheadline.weight(.medium))
            if let active = play.activeMission, active.chapter == chapter.number {
                Button { router.open(.missionGuide) } label: {
                    Label(ui("Continue guide") + " · " + active.name, systemImage: "play.fill")
                        .font(.headline).foregroundStyle(.go).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.row)
            }
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 16)
        .padding(.bottom, 8)
        ForEach(visible) { mission in
            MissionStop(data: data, mission: mission)
        }
    }
}

private struct ChapterMenu: View {
    let data: GameData
    let chapter: Chapter
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var confirmsChapter = false

    var body: some View {
        let hasChart = data.choices.flowcharts.contains { $0.chapter == chapter.number }
        let isDone = progress.play(data).isChapterDone(chapter.number)
        if hasChart || !isDone {
            Menu {
                if hasChart {
                    Button("Flowchart of this chapter", systemImage: "arrow.triangle.branch") { router.open(.flowchart(chapter: chapter.number)) }
                }
                if !isDone {
                    Button("Mark everything up to the end of this chapter", systemImage: "checkmark.circle") { confirmsChapter = true }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.inkSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(chapter.name)")
            .confirmationDialog(chapter.label, isPresented: $confirmsChapter, titleVisibility: .visible) {
                let open = data.missions.filter { $0.chapter <= chapter.number && !progress.active.checked.contains($0.id) }
                Button(open.count == 1 ? ui("Mark done") : ui("Mark all %lld up to here", open.count)) { progress.markDone(open, data: data) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This includes earlier chapters. Open tasks with a deadline may be marked as missed.")
            }
        }
    }
}

extension ProgressStore {
    /// "I am here": every mission up to a point is done, with a way back. Only the ones still open are counted.
    func markDone(_ missions: [Mission], data: GameData) {
        let open = missions.filter { !active.checked.contains($0.id) }
        guard let last = open.last else { return }
        let missed = missed(by: open, data: data)
        withAnimation(.snappy(duration: 0.35)) {
            undoable((open.count == 1 ? ui("%@ done", last.name) : ui("%lld missions done", open.count)) + missed) {
                catchUp(missions, data: data)
            }
        }
    }
}

/// The whole row opens details. A status icon is never a hidden shortcut to complete a mission.
private struct MissionStop: View {
    let data: GameData
    let mission: Mission
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var asksForPath = false

    var body: some View {
        let play = progress.play(data), isDone = play.isDone(mission.id)
        let stage = play.stage(for: mission.id)
        let isReady = play.canStartPart(mission) && stage?.isWaiting != true
        let isActive = isReady && play.activeMission?.id == mission.id
        let continuation = mission.continuation.flatMap(data.item)
        let rest = continuation.flatMap { play.isUnlocked($0) ? play.stage(for: $0.id) : nil }
        let status = rowStatus(play: play, stage: stage, rest: rest, ready: isReady, active: isActive)
        let warning = isReady && play.deservesBackupSave(mission)
        Button {
            if let rest, rest.id == play.activeQuest?.id { router.open(.missionGuide) }
            else { router.open(rest?.route ?? .mission(mission.id)) }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                if isDone {
                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.go).frame(width: 34)
                } else {
                    Text("\(mission.number)").font(.subheadline.bold()).monospacedDigit()
                        .foregroundStyle(isReady ? Color.inkOnColor : .inkSecondary)
                        .frame(minWidth: 34, minHeight: 34)
                        .background(isReady ? Color.go : .well, in: RoundedRectangle(cornerRadius: 10))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(isDone ? "\(mission.number) · \(mission.name)" : mission.name)
                        .font(.body.weight(.semibold)).foregroundStyle(isDone ? .inkSecondary : .ink)
                    if !isDone || rest != nil {
                        Text(status).font(.footnote.weight(.medium)).foregroundStyle(isReady ? .go : .inkSecondary)
                        if warning {
                            Label("Save before starting", systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote.weight(.semibold)).foregroundStyle(.caution)
                        }
                    }
                    if typeSize.isAccessibilitySize { Text(mission.character).font(.footnote).foregroundStyle(.inkSecondary) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize { CharacterDots(character: mission.character, size: 22) }
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.inkSecondary)
            }
            .frame(minHeight: 44)
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) { Hairline() }
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .accessibilityLabel("Mission \(mission.number), \(mission.name), \(mission.character)")
        .accessibilityValue(warning ? status + ", " + ui("Save before starting") : status)
        .accessibilityHint("Opens the mission")
        .contextMenu { actions(isDone) }
        .accessibilityActions { actions(isDone) }
        .confirmationDialog(mission.name, isPresented: $asksForPath, titleVisibility: .visible) {
            let path = play.path(to: mission), open = path.filter { !play.isDone($0.id) }.count
            if open > 1 { Button(ui("Mark all %lld up to here", open)) { progress.markDone(path, data: data) } }
            Button(open > 1 ? ui("Only this one") : ui("Mark done")) { progress.tick(mission, data: data) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Open tasks with a deadline may be marked as missed.")
        }
    }

    private func rowStatus(play: Playthrough, stage: MissionStage?, rest: MissionStage?, ready: Bool, active: Bool) -> String {
        if play.isDone(mission.id) {
            if let rest, rest.id == play.activeQuest?.id { return ui("Guide active") + " · " + rest.partLabel }
            if let rest { return ui("Story done") + " · " + rest.status }
            return ui("Done")
        }
        if mission.chapter < play.chapter { return ui("Earlier chapter") }
        if let stage, play.profile.missionStages[mission.id] != nil, stage.isWaiting { return stage.status }
        guard ready else { return ui("Not open yet") }
        let state = active ? ui("Guide active") : ui("Can start now")
        if let stage, stage.hasParts { return state + " · " + stage.partLabel }
        return state
    }

    @ViewBuilder private func actions(_ isDone: Bool) -> some View {
        if isDone {
            Button("Mark as open", systemImage: "arrow.uturn.backward") { progress.tick(mission, data: data) }
        } else {
            let play = progress.play(data)
            let multiple = play.path(to: mission).filter { !play.isDone($0.id) }.count > 1
            Button(multiple ? ui("Mark everything up to here") : ui("Mark as done"), systemImage: "checkmark.circle") { asksForPath = true }
        }
    }
}
