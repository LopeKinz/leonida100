import SwiftUI

/// One checklist category: the count, where to go next, how it works, every entry.
struct CategoryScreen: View {
    let data: GameData
    let category: ChecklistCategory
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("fastest100") private var isFastest = false
    @State private var filter = CategoryFilter.open
    @State private var query = ""
    /// Built when the choice changes, not on every tick: a ticked row stays where it is.
    @State private var groups: [CategoryEntryGroup]?
    @FocusState private var isSearching: Bool

    private struct Choice: Equatable {
        let filter: CategoryFilter
        let query: String
        let isFastest: Bool
        let player: UUID
        let chapter: Int
        let data: ObjectIdentifier
        let pending: Set<String>
    }

    private var isStory: Bool { category.id == "story" }
    private var items: [Item] { data.items(in: category.id) }
    private var entryCount: Int { isStory ? data.missions.count : items.count }
    private var placedCount: Int { data.map == nil ? 0 : items.filter { $0.points?.isEmpty == false }.count }
    private var isOnMap: Bool { placedCount > 0 || data.map?.layers.contains { $0.category == category.id } == true }

    var body: some View {
        ScrollViewReader { proxy in
            DetailPage(title: category.name, isLong: true) {
                CategoryHeader(data: data, category: category)
            } content: {
                CategoryCounter(category: category, isComplete: progress.play(data).isComplete(category)).padding(.top, 22)
                // With only a few placed entries the card would point past all the others.
                if placedCount * 2 >= max(entryCount, 1) { CategoryNearestCard(data: data, category: category).id(progress.activeID) }
                CategoryGuide(data: data, category: category)
                GlitchLinks(play: progress.play(data), ids: [category.id])
                if category.isMoney { CategoryFences(data: data, category: category) }
                if entryCount > 0 { list }
                SourceFooter(sources: category.sources, video: category.video)
                    .padding(.horizontal, Space.margin)
                    .padding(.top, 28)
                // Room to keep the field at the top while the keyboard covers the lower half.
                if isSearching { Color.clear.frame(height: 480) }
            } tools: {
                if isOnMap {
                    Button { router.showOnMap(.category(category.id)) } label: { Label("Show on map", systemImage: "map.fill") }
                } else {
                    ReportMenu(name: category.name, id: category.id)
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .background { CategoryChanges(data: data, category: category, onBulkChange: refresh) }
            .onChange(of: Choice(filter: filter, query: query, isFastest: isFastest, player: progress.activeID,
                                 chapter: progress.currentChapter, data: ObjectIdentifier(data), pending: pending),
                      initial: true) { refresh() }
            .task(id: isSearching) {
                guard isSearching, (try? await Task.sleep(for: .milliseconds(80))) != nil else { return }
                withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo("entries", anchor: .top) }
            }
        }
    }

    private var pending: Set<String> {
        guard isFastest, !isStory, query.isEmpty else { return [] }
        return CategoryLister(play: progress.play(data), category: category).pendingIDs
    }

    @ViewBuilder private var list: some View {
        CategoryListHeader(data: data, category: category, filter: $filter, query: $query, isSearching: $isSearching).id("entries")
        if let groups {
            let lister = CategoryLister(play: progress.play(data), category: category)
            ForEach(groups) { group in
                if let name = group.name { CategoryGroupHeading(name: name, count: group.entries.count) }
                ForEach(group.entries) { entry in
                    switch entry.kind {
                    case .item(let item): EntryRow(data: data, item: item, detail: lister.detail(item))
                    case .mission(let mission): CategoryMissionRow(data: data, mission: mission)
                    }
                }
            }
            if groups.isEmpty { empty.padding(.top, 24) }
        }
        CategoryListNote(data: data, category: category)
    }

    @ViewBuilder private var empty: some View {
        let word = category.doneWord.lowercased()
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            EmptyHint(title: ui("No match for “%@”", query), text: ui("Try another name or place."), symbol: "magnifyingglass")
        } else if isFastest && !isStory && progress.play(data).isComplete(category) {
            EmptyHint(title: ui("No more needed"), text: ui("The checklist has what it counts. Everything left is spare."), symbol: "checkmark.circle.fill")
        } else if isFastest && !isStory {
            EmptyHint(title: ui("Nothing left to do here"), text: ui("The category needs more than this list has open."), symbol: "checkmark.circle.fill")
        } else if filter == .done {
            EmptyHint(title: ui("Nothing %@ yet", word), text: ui("What you tick shows up here."), symbol: "circle.dashed")
        } else if filter == .missed {
            EmptyHint(title: ui("Nothing missed"), text: ui("What you mark as missed shows up here."), symbol: "circle.dashed")
        } else {
            let hasMissed = items.contains { progress.play(data).outcome($0) == .missed }
            EmptyHint(title: ui("Nothing open"), text: ui("Everything in this list is %@%@.", word, hasMissed ? ui(" or missed") : ""), symbol: "checkmark.circle.fill")
        }
    }

    private func refresh() {
        let lister = CategoryLister(play: progress.play(data), category: category)
        let text = query.trimmingCharacters(in: .whitespaces)
        let here = CategoryTrail.shared.lastSpot(in: category.id, profile: progress.active, data: data)
        let new = isFastest && !isStory && text.isEmpty ? lister.fastest(from: here) : lister.groups(filter: filter, query: text)
        withTransaction(\.disablesAnimations, true) { groups = new }
    }
}

private struct CategoryHeader: View {
    let data: GameData
    let category: ChecklistCategory
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
        VStack(alignment: .leading, spacing: 14) {
            layout {
                SymbolDisc(category, data: data, size: 62)
                Text(category.name)
                    .signFont(46)
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            if let summary = category.summary { Text(summary).font(.body).foregroundStyle(.ink) }
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 12)
    }
}
