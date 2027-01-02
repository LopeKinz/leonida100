import SwiftUI

/// One search over missions, entries, categories, trophies, missables, choices and places.
struct SearchScreen: View {
    let data: GameData
    @Environment(Router.self) private var router
    @Environment(ProgressStore.self) private var progress
    @AppStorage("recentSearches") private var recentText = ""
    @State private var query = ""
    @State private var index: SearchIndex?
    @State private var results: Results?
    @State private var expanded: Set<SearchKind> = []
    @State private var place: SearchHit?

    private struct Results {
        let query: String
        let groups: [SearchIndex.Group]
    }

    /// A new search is due when the words change or the index is (re)built.
    private struct Request: Equatable {
        let query: String
        let source: ObjectIdentifier?
        let safeCodes: [String: String]
    }

    private static let cap = 5

    private var words: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var recent: [String] { recentText.split(separator: "\n").map(String.init) }

    var body: some View {
        ScrollViewReader { proxy in
            RootPage(tab: .search) {
                if words.isEmpty {
                    SearchStart(data: data, recent: recent) { query = $0 } clear: { recentText = "" }
                } else if let results {
                    if results.groups.isEmpty { NothingFound(query: results.query) } else { list(results.groups) }
                } else {
                    ProgressView().tint(.inkSecondary).frame(maxWidth: .infinity).padding(.top, 80).accessibilityLabel("Searching")
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: results?.query) { proxy.scrollTo("top", anchor: .top) }
        }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(Color.page, for: .navigationBar)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Missions, places, codes").foregroundColor(.inkSecondary))
        .autocorrectionDisabled()
        .onSubmit(of: .search) { remember() }
        .onChange(of: progress.activeID) {
            // Search can display a personal combination even while another tab is open.
            query = ""
            results = nil
            place = nil
        }
        .onChange(of: router.paths[.search]?.isEmpty) { _, isEmpty in if isEmpty == false { remember() } }
        .task(id: ObjectIdentifier(data)) {
            guard index?.source != ObjectIdentifier(data) else { return }
            let fresh = await Task.detached(priority: .userInitiated) { [data] in SearchIndex(data: data) }.value
            if !Task.isCancelled { index = fresh }
        }
        .task(id: Request(query: words, source: index?.source, safeCodes: progress.active.safeCodes)) { await search() }
        .sheet(item: $place) { hit in
            if let index { PlaceSheet(data: data, index: index, name: hit.title) }
        }
    }

    private func search() async {
        let query = words
        guard !query.isEmpty else { results = nil; expanded = []; return }
        guard let index else { return }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let personal = progress.active.safeCodes
        let groups = await Task.detached(priority: .userInitiated) { index.search(query, personal: personal) }.value
        guard !Task.isCancelled else { return }
        if results?.query != query { expanded = [] }
        results = Results(query: query, groups: groups)
    }

    /// Keeps the last six searches that led somewhere.
    private func remember() {
        guard !words.isEmpty, !words.split(whereSeparator: { !$0.isNumber }).contains(where: { $0.count >= 4 }), results?.query != words || results?.groups.isEmpty == false else { return }
        recentText = ([words] + recent.filter { $0.caseInsensitiveCompare(words) != .orderedSame }).prefix(6).joined(separator: "\n")
    }

    private func list(_ groups: [SearchIndex.Group]) -> some View {
        ForEach(groups) { group in
            let isOpen = expanded.contains(group.kind)
            SectionHeader(group.kind.name, detail: "\(group.hits.count)").padding(.top, 26).padding(.bottom, 4)
            ForEach(isOpen ? group.hits : Array(group.hits.prefix(Self.cap))) { hit in
                HitRow(data: data, hit: hit) { open(hit) }
            }
            if !isOpen, group.hits.count > Self.cap {
                Button { expanded.insert(group.kind) } label: {
                    Text("Show all \(group.hits.count)")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.go)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.row)
                .padding(.horizontal, Space.margin)
                .accessibilityHint(group.kind.name)
            }
        }
    }

    private func open(_ hit: SearchHit) {
        if let id = hit.markerID {
            remember()
            router.showOnMap(.stops([id], selected: id))
        } else if let route = hit.route {
            router.open(route)
        } else {
            remember()
            place = hit
        }
    }
}

/// One result: what it is, where, and whether it is done.
struct HitRow: View {
    let data: GameData
    let hit: SearchHit
    let action: () -> Void
    @Environment(ProgressStore.self) private var progress

    private var isDone: Bool {
        let play = progress.play(data)
        if let id = hit.markerID, let marker = data.marker(id) { return play.isFound(marker.point) }
        switch hit.route {
        case .mission(let id): return hit.kind == .missions && play.isDone(id)
        case .item(let id): return play.isDone(id)
        case .missable(let id): return data.missable(id).map { play.isDone($0) } ?? false
        case .trophy(let id): return data.trophy(id).map { play.isEarned($0) } ?? false
        case .category(let id): return data.category(id).map { play.isComplete($0) } ?? false
        default: return false
        }
    }

    private var isMissed: Bool {
        let play = progress.play(data)
        switch hit.route {
        case .item(let id): return data.item(id).map { play.outcome($0) == .missed } ?? false
        case .missable(let id): return data.missable(id).map { play.outcome($0) == .missed } ?? false
        default: return false
        }
    }

    /// What gives away something still ahead stays covered, as on the trophy and choices pages.
    private var cover: String? {
        let play = progress.play(data)
        if let decision = hit.decision {
            return play.hasReached(decision) ? nil : data.mission(decision.missionId).map { ui("Choice in “%@”", $0.name) } ?? ui("Choice in chapter %lld", decision.chapter)
        }
        if case .glitch(let id) = hit.route, let note = data.glitch(id) {
            return play.covers(note) ? ui("Hidden glitch report") : nil
        }
        guard case .trophy(let id) = hit.route else { return nil }
        return data.trophy(id).map { play.state(of: $0).isSpoiler } == true ? ui("Hidden trophy") : nil
    }

    private var detail: String? {
        guard case .category(let id) = hit.route, let category = data.category(id) else { return hit.detail }
        let value = progress.active.counts[id] ?? 0
        return ui("%@ of %@", category.amountText(value), category.amountText(category.required))
    }

    var body: some View {
        let isDone = isDone, isMissed = isMissed, cover = cover, title = cover ?? hit.title
        let detail = cover == nil ? detail : ui("Could spoil the story. Open it to reveal.")
        Button(action: action) {
            HStack(spacing: 14) {
                symbol.frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(isDone || isMissed ? .inkTertiary : .ink)
                    if let detail, !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.inkSecondary) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isDone { Image(systemName: "checkmark").font(.footnote.weight(.heavy)).foregroundStyle(.go) }
                if isMissed { Image(systemName: "xmark").font(.footnote.weight(.heavy)).foregroundStyle(.inkTertiary) }
            }
            .padding(.vertical, 8)
            .frame(minHeight: 60)
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin + 54) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, detail].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(isDone ? ui("Done") : isMissed ? ui("Missed") : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    @ViewBuilder private var symbol: some View {
        switch hit.route {
        case .mission(let id):
            if hit.kind == .missions, let mission = data.mission(id) { MissionShield(number: mission.number, size: 22) } else { disc("arrow.triangle.branch") }
        case .category(let id):
            if let category = data.category(id) { SymbolDisc(category, data: data, size: 40) }
        case .item(let id):
            if let category = data.category(ofItem: id) { SymbolDisc(category, data: data, size: 40) }
        case .trophy: disc("trophy.fill")
        case .missable: disc("hourglass")
        case .codeBook: disc("lock.fill")
        case .glitches, .glitch: disc("ladybug.fill")
        case .flowchart, .roadmap, .chapterPlan, .chapterList, .planFrom, .missionGuide: disc("arrow.triangle.branch")
        case nil: disc(hit.kind == .eggs ? "sparkles" : hit.markerID == nil ? "mappin" : "lock.fill")
        }
    }

    private func disc(_ name: String) -> some View { SymbolDisc(url: nil, fallback: name, size: 40) }
}

private struct NothingFound: View {
    let query: String

    var body: some View {
        VStack(spacing: 8) {
            EmptyHint(title: ui("Nothing found for “%@”", query), text: ui("Check the spelling or use fewer words. If the game has it and the app does not, report it."),
                      symbol: "magnifyingglass")
                .fixedSize(horizontal: false, vertical: true)
            Link(destination: Feedback.missingData) { Label("Report missing data", systemImage: "exclamationmark.bubble") }
                .buttonStyle(.secondary)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Space.margin)
        .padding(.top, 40)
    }
}
