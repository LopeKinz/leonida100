import SwiftUI

/// How far you are: the whole checklist or the trophies.
struct ProgressScreen: View {
    let data: GameData
    @AppStorage("progressPage") private var page = Page.checklist

    private enum Page: String { case checklist, trophies }

    var body: some View {
        RootPage(tab: .progress, hasHero: page == .checklist) {
            if page == .checklist {
                ProgressHero(data: data)
            } else {
                Text("Progress")
                    .signFont(48)
                    .foregroundStyle(.ink)
                    .padding(.horizontal, Space.margin)
                    .padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)
            }
            SegmentedSwitch(title: ui("Show"), options: [(.checklist, ui("Checklist")), (.trophies, ui("Trophies"))], selection: $page)
                .padding(.horizontal, Space.margin)
                .padding(.vertical, 14)
            if page == .checklist { ChecklistPage(data: data) } else { TrophiesPage(data: data) }
        }
        .navigationTitle("Progress")
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: - Hero

private struct ProgressHero: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Height of the numbers at the bottom; the road and all names stay above them.
    @State private var covered: CGFloat = 115

    var body: some View {
        let play = progress.play(data)
        VStack(alignment: .leading, spacing: 12) {
            // Only the status bar is at the top; its text ends above 62 points on every iPhone.
            RouteMap(data: data, progress: play.roadProgress, framing: .state, insets: EdgeInsets(top: 62, leading: 40, bottom: covered, trailing: 40))
                .frame(height: 430)
                .overlay { HeroScrim() }
                .overlay(alignment: .bottom) {
                    HStack(alignment: .bottom, spacing: 12) {
                        OverallPercent(play: play)
                        Spacer(minLength: 0)
                        if !typeSize.isAccessibilitySize { stats(play, alignment: .trailing).fixedSize().layoutPriority(1) }
                    }
                    .padding(.horizontal, Space.margin)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { covered = $0 }
                }
            if typeSize.isAccessibilitySize { stats(play, alignment: .leading).padding(.horizontal, Space.margin) }
        }
    }

    private func stats(_ play: Playthrough, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 8) {
            stat(ui("%lld h", play.hoursToGo), ui("to go"), alignment)
            stat(ui("%lld of %lld", play.earnedTrophies, data.trophies.trophies.count), "trophies", alignment)
        }
    }

    private func stat(_ value: String, _ name: String, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: -2) {
            Text(value).signFont(30).foregroundStyle(.ink).contentTransition(.numericText())
            Text(name).font(.subheadline).foregroundStyle(.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct OverallPercent: View {
    let play: Playthrough

    /// Rounded down, and 100.0 only once every category is complete.
    private var percent: Double {
        play.isFinished ? 100 : min(99.9, (play.overall * 1000 + 1e-6).rounded(.down) / 10)
    }

    var body: some View {
        let text = String(format: "%.1f", percent)
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(text)
                .signFont(132, weight: .black)
                .foregroundStyle(.ink)
                .minimumScaleFactor(0.4)
                .contentTransition(.numericText(value: percent))
            Text("%").signFont(60, weight: .black).foregroundStyle(.go).layoutPriority(1)
        }
        .lineLimit(1)
        // Digits have no descenders: take the empty part of the line away.
        .padding(.top, -20)
        .padding(.bottom, -26)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Overall progress")
        .accessibilityValue("\(text) percent")
    }
}

// MARK: - Checklist

private struct ChecklistPage: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @AppStorage("fastest100") private var isFastest = false
    @State private var filter = Filter.all

    private enum Filter: Hashable { case all, open, noSpares, done }

    /// The fastest way has no finished categories, so those filters fall away.
    private var filters: [(value: Filter, name: String)] {
        isFastest ? [(.open, ui("Open")), (.noSpares, ui("No spares"))] : [(.all, ui("All")), (.open, ui("Open")), (.noSpares, ui("No spares")), (.done, ui("Done"))]
    }

    private var activeFilter: Filter { isFastest && filter != .noSpares ? .open : filter }

    private func categories(_ filter: Filter, _ play: Playthrough) -> [ChecklistCategory] {
        data.checklist.categories.filter { category in
            switch filter {
            case .all: return true
            case .open: return !play.isComplete(category)
            case .noSpares: return category.spare == 0 && !(isFastest && play.isComplete(category))
            case .done: return play.isComplete(category)
            }
        }
    }

    /// What can be done now first, then by how much of the total an hour brings.
    private func quickestFirst(_ list: [ChecklistCategory], _ play: Playthrough) -> [ChecklistCategory] {
        func rank(_ category: ChecklistCategory) -> (Int, Double) {
            ((category.unlockChapter ?? 0) <= play.chapter ? 0 : 1, -Double(category.weight) / max(category.hours, 0.1))
        }
        return list.sorted { rank($0) < rank($1) }
    }

    var body: some View {
        let play = progress.play(data), shown = categories(activeFilter, play)
        FilterBar(options: filters.map { (value: $0.value, name: $0.name, count: categories($0.value, play).count) },
                  selection: Binding(get: { activeFilter }, set: { filter = $0 }))
        FastestToggle(text: ui("Quickest gains first. Finished categories and entries you do not need are hidden."))
            .padding(.top, 14)
        if shown.isEmpty {
            empty.padding(.top, Space.section)
        } else if isFastest {
            ChecklistHeading(title: ui("Quickest first"), detail: ui("%lld h to go", play.hoursToGo))
            ForEach(quickestFirst(shown, play)) { CategoryRow(data: data, category: $0) }
        } else {
            ForEach(data.checklist.groups) { group in
                let list = shown.filter { $0.group == group.id }
                if !list.isEmpty {
                    ChecklistHeading(title: group.name, detail: share(of: group, play))
                    ForEach(list) { CategoryRow(data: data, category: $0) }
                }
            }
        }
    }

    private func share(of group: CategoryGroup, _ play: Playthrough) -> String {
        let weight = data.checklist.categories.reduce(0) { $0 + ($1.group == group.id ? $1.weight : 0) }
        return ui("%lld%% done, %lld%% of the total", Int(play.fraction(ofGroup: group.id) * 100 + 1e-6), weight)
    }

    @ViewBuilder private var empty: some View {
        if activeFilter == .done {
            EmptyHint(title: ui("Nothing complete yet"), text: ui("A category moves here once you have as many as it needs."), symbol: "flag.checkered")
        } else {
            EmptyHint(title: ui("Nothing open"), text: ui("Every category here is complete."), symbol: "checkmark.circle.fill")
        }
    }
}

private struct ChecklistHeading: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).headingFont().foregroundStyle(.ink)
            Text(detail).font(.subheadline).foregroundStyle(.inkTertiary).monospacedDigit()
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, Space.section)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The same option on the checklist and in every category.
struct FastestToggle: View {
    let text: String
    @AppStorage("fastest100") private var isFastest = false

    var body: some View {
        Toggle(isOn: $isFastest.animation(.snappy(duration: 0.3))) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Fastest 100%").font(.body.weight(.semibold)).foregroundStyle(.ink)
                Text(text).font(.subheadline).foregroundStyle(.inkTertiary)
            }
        }
        .tint(.go)
        .padding(.horizontal, Space.margin)
    }
}
