import SwiftUI

/// After the last mission of a chapter: the road just driven, what opens next, what stayed behind.
struct ChapterRecapSheet: View {
    let data: GameData
    let chapter: Int
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var road: Double
    /// Taken once, so that something ticked here does not jump away.
    @State private var leftBehind: [Playthrough.Deadline] = []

    private var next: Chapter? { data.chapter(chapter + 1) }
    /// A hair before the next stop: on it, the map would already turn to the one after.
    private var end: Double { next == nil ? data.route.length : Double(chapter) + 0.999 }

    init(data: GameData, chapter: Int) {
        self.data = data
        self.chapter = chapter
        _road = State(initialValue: data.chapter(chapter + 1) == nil ? 0 : Double(chapter))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                if let next { news(next) } else { afterStory }
                if !leftBehind.isEmpty { LeftBehindSection(data: data, deadlines: leftBehind) }
            }
            .padding(.bottom, 24)
        }
        .pageBackground()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ActionBar { Button("Continue") { dismiss() }.buttonStyle(.primary) }
        }
        .presentationDragIndicator(.visible)
        .presentationBackground(.page)
        .sensoryFeedback(.success, trigger: road)
        .task {
            leftBehind = progress.play(data).leftBehind(in: chapter...chapter)
            try? await Task.sleep(for: .seconds(0.4))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .smooth(duration: 1.6)) { road = end }
        }
    }

    private var header: some View {
        let missions = data.missions(in: chapter).count
        return ZStack(alignment: .bottomLeading) {
            RouteMap(data: data, progress: reduceMotion ? end : road, framing: next == nil ? .state : .nextStop,
                     insets: EdgeInsets(top: 60, leading: 50, bottom: typeSize.isAccessibilitySize ? 150 : 110, trailing: 50))
            HeroScrim()
            VStack(alignment: .leading, spacing: 2) {
                Text(next == nil ? ui("Story done") : ui("%@ done", data.chapter(chapter)?.shortLabel ?? "Chapter \(chapter)")).signFont(50).foregroundStyle(.ink)
                Text(missions == 1 ? ui("1 mission finished") : ui("%lld missions finished", missions)).font(.callout.weight(.medium)).foregroundStyle(.go)
            }
            .padding(.horizontal, Space.margin)
            .padding(.bottom, 10)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
        .frame(height: 340)
    }

    private func news(_ next: Chapter) -> some View {
        let opens = data.checklist.categories.filter { $0.unlockChapter == next.number }
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Next: \(next.name)").headingFont().foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                if let place = next.place { Text(place.label).placeFont(.body).foregroundStyle(.inkSecondary) }
            }
            if let note = next.note { Text(note).foregroundStyle(.ink) }
            if !opens.isEmpty {
                Text("New on the list").font(.headline).foregroundStyle(.ink).padding(.top, 6).accessibilityAddTraits(.isHeader)
                ForEach(opens) { category in
                    HStack(spacing: 12) {
                        SymbolDisc(category, data: data, size: 36)
                        Text(category.name).foregroundStyle(.ink)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Space.margin)
        .padding(.top, 20)
    }

    private var afterStory: some View {
        let play = progress.play(data)
        return Text(play.isFinished ? ui("Everything on the list is done too. That is 100%.")
                        : ui("You are at %lld%% of the full list. Home shows what is left.", Int(play.overall * 100)))
            .foregroundStyle(.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.margin)
            .padding(.top, 20)
    }
}

/// What the story has closed, with the chance to tick what was done in time. Also after setting the position.
struct LeftBehindSection: View {
    let data: GameData
    let deadlines: [Playthrough.Deadline]

    var body: some View {
        PageSection(ui("Left behind")) {
            Text("These are closed now. Tick the ones you did, the rest counts as missed.")
                .foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Space.margin)
            VStack(spacing: 0) {
                ForEach(deadlines) { LeftBehindRow(data: data, deadline: $0) }
            }
        }
    }
}

private struct LeftBehindRow: View {
    let data: GameData
    let deadline: Playthrough.Deadline
    @Environment(ProgressStore.self) private var progress

    private var detail: String {
        switch deadline {
        case .missable(let missable): return missable.consequence
        case .quest(let quest): return data.mission(quest.availableUntil).map { ui("Side quest. Closed when “%@” started.", $0.name) } ?? ui("Side quest.")
        }
    }

    private func toggle() { progress.press(deadline, data: data) }

    var body: some View {
        // All of them are too late, but only what the player has marked is settled.
        let play = progress.play(data), isDone = play.outcome(deadline) == .done, isMissed = play.isMarkedMissed(deadline)
        HStack(spacing: 6) {
            TickButton(isOn: isDone, isMissed: isMissed, label: deadline.title, action: toggle)
            VStack(alignment: .leading, spacing: 2) {
                Text(deadline.title).font(.body.weight(.semibold)).foregroundStyle(isDone || isMissed ? .inkTertiary : .ink)
                Text(detail).font(.subheadline).foregroundStyle(.inkSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
        }
        .padding(.leading, Space.margin - 8)
        .padding(.trailing, Space.margin)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin + 42) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(deadline.title), \(detail)")
        .accessibilityValue(isDone ? ui("Done") : isMissed ? ui("Missed") : ui("Not done"))
        .accessibilityAddTraits(.isToggle)
        .accessibilityAction { toggle() }
    }
}
