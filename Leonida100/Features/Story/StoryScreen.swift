import SwiftUI

private enum StoryPage: String { case missions, choices, endings }

/// The whole story as one road, plus what the decisions change and how it can end.
struct StoryScreen: View {
    let data: GameData
    @AppStorage("storyPage") private var page = StoryPage.missions
    /// Chapters that stay unfolded; finished ones that are not in here shrink to one line.
    @State private var unfolded: Set<Int> = []
    /// The mission the road was last scrolled to.
    @State private var focused: String?
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        ScrollViewReader { proxy in
            RootPage(tab: .story) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Story").signFont(46).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                    SegmentedSwitch(title: ui("Part of the story"), options: [(.missions, ui("Missions")), (.choices, ui("Choices")), (.endings, ui("Endings"))], selection: $page)
                }
                .padding(.horizontal, Space.margin)
                .padding(.top, 12)
                switch page {
                case .missions: MissionRoad(data: data, unfolded: $unfolded)
                case .choices: ChoicesPage(data: data)
                case .endings: EndingsPage(data: data)
                }
            }
            .onAppear { if current != focused { focus(proxy) } }
            .onChange(of: progress.activeID) { focus(proxy) }
            .onChange(of: page) { if current != focused { focus(proxy) } }
            // Ticking on this page must not move the list the next time it appears.
            .onChange(of: current) { if page == .missions, router.tab == .story, router.paths[.story]?.isEmpty != false { focused = current } }
        }
        .navigationTitle("Story")
        .toolbar(.hidden, for: .navigationBar)
    }

    private var current: String? { progress.play(data).nextMissions.first?.id }

    /// Folds what is finished and brings the current mission into the upper third; without one the page starts at its top.
    private func focus(_ proxy: ScrollViewProxy) {
        guard page == .missions else { return }
        let play = progress.play(data)
        unfolded = Set(data.chapters.map(\.number).filter { !play.isChapterDone($0) })
        focused = current
        let target = play.storyDone > 0 ? focused : nil
        Task {
            if let target { proxy.scrollTo(target, anchor: UnitPoint(x: 0.5, y: 0.3)) } else { proxy.scrollTo("top", anchor: .top) }
        }
    }
}

// MARK: - Missions

/// Chapters and missions as one flat list, so any mission can be scrolled to before it was drawn.
private struct MissionRoad: View {
    let data: GameData
    @Binding var unfolded: Set<Int>
    @Environment(ProgressStore.self) private var progress
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Row: Identifiable {
        case chapter(Chapter, isFolded: Bool)
        case mission(Mission)

        var id: String {
            switch self {
            case .chapter(let chapter, _): return "chapter-\(chapter.number)"
            case .mission(let mission): return mission.id
            }
        }
    }

    private var rows: [Row] {
        let play = progress.play(data)
        return data.chapters.flatMap { chapter -> [Row] in
            let missions = data.missions(in: chapter.number)
            if missions.isEmpty { return [] }
            let isFolded = play.isChapterDone(chapter.number) && !unfolded.contains(chapter.number)
            return [.chapter(chapter, isFolded: isFolded)] + (isFolded ? [] : missions.map(Row.mission))
        }
    }

    var body: some View {
        ForEach(rows) { row in
            switch row {
            case .chapter(let chapter, let isFolded):
                ChapterHeader(data: data, chapter: chapter, isFolded: isFolded) {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { unfolded.formSymmetricDifference([chapter.number]) }
                }
            case .mission(let mission):
                MissionStop(data: data, mission: mission)
            }
        }
    }
}

private struct ChapterHeader: View {
    let data: GameData
    let chapter: Chapter
    let isFolded: Bool
    let toggle: () -> Void
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = progress.play(data).progress(ofChapter: chapter.number)
        if isFolded {
            Button(action: toggle) { folded(total: count.total) }
                .buttonStyle(.row)
                .padding(.horizontal, Space.margin)
                .accessibilityLabel(spokenName)
                .accessibilityValue("Done, \(missions(count.total))")
                .accessibilityHint("Shows the missions")
                .accessibilityAddTraits(.isHeader)
        } else {
            HStack(alignment: .bottom, spacing: 8) {
                Group {
                    if count.done == count.total {
                        Button(action: toggle) { name }.buttonStyle(.row).accessibilityHint("Hides the missions")
                    } else {
                        name.accessibilityElement(children: .ignore)
                    }
                }
                .accessibilityLabel(spokenName)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    ChapterMenu(data: data, chapter: chapter)
                    CountLabel(value: "\(count.done)", needed: "\(count.total)", size: 30, isDone: true)
                }
                .fixedSize()
            }
            .padding(.top, Space.section - 10)
            .padding(.bottom, 12)
            .padding(.horizontal, Space.margin)
        }
    }

    private func missions(_ count: Int) -> String { count == 1 ? ui("1 mission") : ui("%lld missions", count) }
    private var spokenName: String { [chapter.label, chapter.place?.label].compactMap { $0 }.joined(separator: ", ") }

    private var name: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(chapter.name).signFont(36).foregroundStyle(.ink)
            if let place = chapter.place { Text(place.label).placeFont(.body).foregroundStyle(.inkSecondary) }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func folded(total: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.inkOnColor, .go).frame(width: 30)
            Text(chapter.name).signFont(25).foregroundStyle(.inkSecondary).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize {
                Text(missions(total)).font(.subheadline).foregroundStyle(.inkTertiary).fixedSize()
            }
            Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.road)
        }
        .frame(minHeight: 56)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, 42) }
        .padding(.top, 4)
    }
}

private struct ChapterMenu: View {
    let data: GameData
    let chapter: Chapter
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        let hasChart = data.choices.flowcharts.contains { $0.chapter == chapter.number }
        let isDone = progress.play(data).isChapterDone(chapter.number)
        if hasChart || !isDone {
            Menu {
                if hasChart {
                    Button("Flowchart of this chapter", systemImage: "arrow.triangle.branch") { router.open(.flowchart(chapter: chapter.number)) }
                }
                if !isDone {
                    Button("Mark everything up to the end of this chapter", systemImage: "checkmark.circle") {
                        progress.markDone(data.missions.filter { $0.chapter <= chapter.number }, data: data)
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.inkSecondary)
                    .frame(width: 44, height: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(chapter.name)")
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

/// One mission on the road. The ones that can start now carry the sand arrow.
private struct MissionStop: View {
    let data: GameData
    let mission: Mission
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let play = progress.play(data), isDone = play.isDone(mission.id), isNext = !isDone && play.isReady(mission)
        RoadStop(above: above(isDone, play), below: data.mission(after: mission) == nil ? .none : isDone ? .lit : .open) {
            TickButton(isOn: isDone, label: mission.name, size: 30, onRoad: true, action: tick)
                .overlay { NextMark().opacity(isNext ? 1 : 0).allowsHitTesting(false) }
        } content: {
            Button { router.open(.mission(mission.id)) } label: { sign(isDone: isDone, isNext: isNext) }.buttonStyle(.row)
        }
        .contextMenu { if !isDone { catchUpButton } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mission \(mission.number), \(mission.name), \(mission.character)")
        .accessibilityValue(isDone ? ui("Done") : isNext ? ui("Can start now") : ui("Not done"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.open(.mission(mission.id)) }
        .accessibilityActions {
            Button(isDone ? ui("Mark as open") : ui("Mark as done"), action: tick)
            if !isDone { catchUpButton }
        }
    }

    private func sign(isDone: Bool, isNext: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(mission.number)").font(.body.weight(.bold).width(.condensed)).monospacedDigit().foregroundStyle(.inkTertiary)
                Text(mission.name).font(.body.weight(isNext || isDone ? .semibold : .medium)).foregroundStyle(isNext ? .ink : .inkTertiary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            CharacterDots(character: mission.character, size: 22)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 52)
    }

    private var catchUpButton: some View {
        Button("Mark everything up to here", systemImage: "checkmark.circle") { progress.markDone(progress.play(data).path(to: mission), data: data) }
    }

    private func above(_ isDone: Bool, _ play: Playthrough) -> RoadPiece {
        guard let before = data.mission(before: mission), before.chapter == mission.chapter else { return .none }
        return isDone && play.isDone(before.id) ? .lit : .open
    }

    private func tick() { progress.tick(mission, data: data) }
}

private struct NextMark: View {
    var body: some View {
        Image(systemName: "location.north.fill")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.inkOnColor)
            .frame(width: 30, height: 30)
            .background(.caution, in: Circle())
            .accessibilityHidden(true)
    }
}
