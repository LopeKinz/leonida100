import SwiftUI

/// How far you are: the whole checklist or the trophies.
struct ProgressScreen: View {
    let data: GameData
    @AppStorage("progressPage") private var page = Page.checklist
    @State private var showsRoute = false

    private enum Page: String { case checklist, trophies }

    var body: some View {
        RootPage(tab: .progress) {
            HStack(spacing: 12) {
                Text("Progress")
                    .signFont(34)
                    .foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if page == .checklist {
                    Button { showsRoute.toggle() } label: {
                        ViewThatFits(in: .horizontal) {
                            Label("Story map", systemImage: showsRoute ? "map.fill" : "map").fixedSize()
                            Image(systemName: showsRoute ? "map.fill" : "map")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.go)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showsRoute ? ui("Hide story map") : ui("Show story map"))
                }
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, 12)
            .frame(minHeight: 56)

            SegmentedSwitch(title: ui("Show"), options: [(.checklist, ui("Checklist")), (.trophies, ui("Trophies"))], selection: $page)
                .padding(.horizontal, Space.margin)
                .padding(.top, 12)
            if page == .checklist {
                ChecklistSummary(data: data, showsRoute: showsRoute)
                ChecklistPage(data: data)
            } else {
                TrophiesPage(data: data)
            }
        }
        .navigationTitle("Progress")
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct ChecklistSummary: View {
    let data: GameData
    let showsRoute: Bool
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let play = progress.play(data)
        // Keep 100% for a fully completed checklist, even when only a tiny fraction remains.
        let tenths = play.isFinished ? 1000 : min(999, Int(play.overall * 1000 + 1e-6))
        let percent = (Double(tenths) / 1000).formatted(.percent.precision(.fractionLength(1)).locale(AppLanguage.current.locale))
        let layout = typeSize > .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 12) {
            if showsRoute {
                RouteMap(data: data, progress: play.roadProgress, framing: .state, insets: EdgeInsets(top: 18, leading: 32, bottom: 18, trailing: 32))
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            layout {
                Text(percent)
                    .signFont(44)
                    .foregroundStyle(.go)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
                    .accessibilityLabel("Overall progress")
                    .accessibilityValue(percent)
                if typeSize <= .xxLarge { Spacer(minLength: 0) }
                VStack(alignment: .leading, spacing: 4) {
                    if !play.isFinished {
                        Label(ui("About %lld h left", play.hoursToGo), systemImage: "clock")
                    } else {
                        Label("Checklist complete", systemImage: "checkmark.circle.fill")
                    }
                    Label(ui("%lld of %lld trophies", play.earnedTrophies, data.trophies.trophies.count), systemImage: "trophy")
                }
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.inkSecondary)
            }
            CountBar(value: tenths, needed: 1000)
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 18)
        .padding(.bottom, 12)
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
        let open: [(value: Filter, name: String)] = [(.open, ui("Open")), (.noSpares, ui("Every entry required"))]
        return isFastest ? open : [(.all, ui("All"))] + open + [(.done, ui("Done"))]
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

    @ViewBuilder private func quickestFirst(_ list: [ChecklistCategory], _ play: Playthrough) -> some View {
        let ready = Set(list.filter { CategoryLister(play: play, category: $0).canAdvance }.map(\.id))
        let now = list.filter { ready.contains($0.id) }.sorted {
            Double($0.weight) / max($0.hours, 0.1) > Double($1.weight) / max($1.hours, 0.1)
        }
        let later = list.filter { !ready.contains($0.id) }
        if !now.isEmpty {
            ChecklistHeading(title: ui("Open now"), detail: ui("Quickest first"))
            ForEach(now) { CategoryRow(data: data, category: $0) }
        }
        if !later.isEmpty {
            ChecklistHeading(title: ui("Unlock or check first"), detail: ui("Open a category to see what’s missing."))
            ForEach(later) { CategoryRow(data: data, category: $0) }
        }
    }

    var body: some View {
        let play = progress.play(data), shown = categories(activeFilter, play)
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    filterMenu(play).fixedSize()
                    Spacer(minLength: 0)
                    fastestSwitch.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    filterMenu(play)
                    fastestSwitch
                }
            }
            if isFastest {
                Text("Quickest gains first. Finished categories and entries you do not need are hidden.")
                    .font(.footnote).foregroundStyle(.inkSecondary)
            }
        }
        .padding(.horizontal, Space.margin)
        if shown.isEmpty {
            empty.padding(.top, Space.section)
        } else if isFastest {
            quickestFirst(shown, play)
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

    private var fastestSwitch: some View {
        Toggle("Fastest 100%", isOn: $isFastest.animation(.snappy(duration: 0.3)))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.ink)
            .tint(.go)
            .frame(minHeight: 44)
            .accessibilityHint("Quickest gains first. Finished categories and entries you do not need are hidden.")
    }

    private func filterMenu(_ play: Playthrough) -> some View {
        let selection = Binding(get: { activeFilter }, set: { filter = $0 })
        let labels = filters.map { (id: $0.value, title: ui("%@ (%lld)", $0.name, categories($0.value, play).count)) }
        let current = labels.first { $0.id == activeFilter }?.title ?? ui("All")
        return Menu {
            Picker("Categories", selection: selection) {
                ForEach(labels, id: \.id) { option in Text(option.title).tag(option.id) }
            }
        } label: {
            Label(current, systemImage: "line.3.horizontal.decrease.circle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.go)
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
        }
        .accessibilityLabel("Categories")
        .accessibilityValue(current)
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
            Text(title).headingFont(23).foregroundStyle(.ink)
            Text(detail).font(.subheadline).foregroundStyle(.inkTertiary).monospacedDigit()
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 20)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The category screen uses the same setting as the checklist, with its own explanation.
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
