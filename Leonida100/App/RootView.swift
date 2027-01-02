import Accessibility
import SwiftUI

struct RootView: View {
    @Environment(DataStore.self) private var store

    var body: some View {
        ZStack {
            Color.page.ignoresSafeArea()
            if let data = store.data {
                MainTabs(data: data)
            } else if let problem = store.problem {
                VStack(spacing: 20) {
                    EmptyHint(title: ui("No game data"), text: problem, symbol: "exclamationmark.triangle.fill").fixedSize(horizontal: false, vertical: true)
                    Button("Try again") { Task { await store.refresh() } }
                        .buttonStyle(.primary)
                        .disabled(store.refreshing)
                        .frame(maxWidth: 240)
                }
                .padding(Space.margin)
            } else {
                ProgressView().tint(.inkSecondary).accessibilityLabel("Loading")
            }
        }
    }
}

private struct MainTabs: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        tabs
            .sheet(item: $router.sheet) { sheet in
                switch sheet {
                case .playthroughs: PlaythroughsSheet(data: data)
                case .backups: RestoreBackupSheet(data: data)
                case .ask: AskSheet(data: data)
                case .goal: PlayGoalSheet(data: data)
                case .position: StartPositionSheet(data: data)
                case .recap(let chapter): ChapterRecapSheet(data: data, chapter: chapter)
                }
            }
            .onChange(of: ObjectIdentifier(data), initial: true) { progress.adoptMarkerTicks(data) }
            .onChange(of: progress.navigationID) { router.changedPlaythrough() }
            .onChange(of: progress.completedChapter) { _, finished in
                guard let finished else { return }
                progress.dismissChapterNotice()
                router.sheet = .recap(chapter: finished)
            }
            .alert("Backup failed", isPresented: Binding(get: { progress.backupError != nil && router.sheet == nil }, set: { if !$0 { progress.clearBackupError() } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(progress.backupError ?? "") }
            .sensoryFeedback(.selection, trigger: router.tab)
            .modifier(MarkFeedback())
    }

    @ViewBuilder private var tabs: some View {
        let selection = Binding(get: { router.tab }, set: { router.select($0) })
        if #available(iOS 18.0, *) {
            TabView(selection: selection) {
                Tab("Home", systemImage: "house.fill", value: AppTab.now) { page(.now) }
                Tab("Map", systemImage: "map.fill", value: AppTab.map) { page(.map) }
                Tab("Story", systemImage: "book.fill", value: AppTab.story) { page(.story) }
                Tab("Progress", systemImage: "chart.pie.fill", value: AppTab.progress) { page(.progress) }
                Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) { page(.search) }
            }
            .stableTabBar()
        } else {
            TabView(selection: selection) {
                page(.now).tabItem { Label("Home", systemImage: "house.fill") }.tag(AppTab.now)
                page(.map).tabItem { Label("Map", systemImage: "map.fill") }.tag(AppTab.map)
                page(.story).tabItem { Label("Story", systemImage: "book.fill") }.tag(AppTab.story)
                page(.progress).tabItem { Label("Progress", systemImage: "chart.pie.fill") }.tag(AppTab.progress)
                page(.search).tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(AppTab.search)
            }
        }
    }

    private func page(_ tab: AppTab) -> some View {
        NavigationStack(path: router.path(tab)) {
            Group {
                switch tab {
                case .now: NowScreen(data: data)
                case .map: MapScreen(data: data)
                case .progress: ProgressScreen(data: data)
                case .story: StoryScreen(data: data)
                case .search: SearchScreen(data: data)
                }
            }
            .navigationDestination(for: Route.self) { RouteScreen(route: $0, data: data) }
            .toolbarBackground(Color.page, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
        }
        .id(progress.navigationID)
    }
}

/// The screen behind a route; entries that a data update removed say so instead of crashing.
private struct RouteScreen: View {
    let route: Route
    let data: GameData

    var body: some View {
        switch route {
        case .mission(let id): if let mission = data.mission(id) { MissionScreen(data: data, mission: mission) } else { gone }
        case .category(let id): if let category = data.category(id) { CategoryScreen(data: data, category: category) } else { gone }
        case .item(let id): if let item = data.item(id) { EntryScreen(data: data, item: item) } else { gone }
        case .missable(let id): if let missable = data.missable(id) { MissableScreen(data: data, missable: missable) } else { gone }
        case .trophy(let id): if let trophy = data.trophy(id) { TrophyScreen(data: data, trophy: trophy) } else { gone }
        case .missionGuide: MissionGuideScreen(data: data)
        case .codeBook(let filter): CodeBookScreen(data: data, filter: filter)
        case .glitches: GlitchesScreen(data: data)
        case .glitch(let id): if let note = data.glitch(id) { GlitchScreen(data: data, note: note) } else { gone }
        case .chapterPlan: ChapterPlanScreen(data: data)
        case .chapterList(let list): ChapterListScreen(data: data, list: list)
        case .planFrom(let id): ChapterPlanScreen(data: data, startID: id)
        case .roadmap: RoadmapScreen(data: data)
        case .flowchart(let chapter): if let chart = data.choices.flowcharts.first(where: { $0.chapter == chapter }) { FlowchartScreen(data: data, chart: chart) } else { gone }
        }
    }

    private var gone: some View {
        EmptyHint(title: ui("Not in the data any more"), text: ui("This entry was removed or renamed in an update."), symbol: "questionmark.folder.fill")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.page.ignoresSafeArea())
    }
}

/// Haptics for every tick and every "missed" in the app: the button itself may be gone by the time they would play.
private struct MarkFeedback: ViewModifier {
    @Environment(ProgressStore.self) private var progress

    /// Another playthrough with more of them is not a mark.
    private struct Missed: Equatable {
        let player: UUID
        let count: Int
    }

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(trigger: Missed(player: progress.activeID, count: progress.active.checked.count)) { old, new -> SensoryFeedback? in
                guard new.player == old.player, abs(new.count - old.count) <= 3 else { return nil }
                return new.count > old.count ? .success : .impact(weight: .light)
            }
            .sensoryFeedback(trigger: Missed(player: progress.activeID, count: progress.active.missed.count)) { old, new -> SensoryFeedback? in
                if old.player != new.player { return nil }
                return new.count > old.count ? .impact(weight: .medium) : nil
            }
    }
}

/// "Tourist Trap done", with a way back for a few seconds.
struct UndoToast: View {
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isSpeaking
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitching

    var body: some View {
        ZStack {
            if let undo = progress.undo {
                HStack(spacing: 4) {
                    Text(undo.message).font(.subheadline.weight(.medium)).foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 10)
                    Button("Undo") { withAnimation(.snappy(duration: 0.3)) { progress.undoLast() } }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.go)
                        .buttonStyle(.plain)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .padding(.leading, 18)
                .padding(.trailing, 6)
                .background(.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.hairline))
                .padding(.horizontal, Space.margin)
                .padding(.vertical, 4)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                // The time runs while the notice can be seen: the chapter recap covers it at first.
                .task(id: router.sheet == nil) {
                    guard router.sheet == nil else { return }
                    AccessibilityNotification.Announcement(undo.message).post()
                    try? await Task.sleep(for: .seconds(isSpeaking || isSwitching ? 30 : 10))
                    guard !Task.isCancelled else { return }
                    progress.dismissUndo(undo.id)
                }
                .id(undo.id)
            }
        }
        .animation(.snappy(duration: 0.3), value: progress.undo?.id)
    }
}

private extension View {
    @ViewBuilder func stableTabBar() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { tabBarMinimizeBehavior(.never) } else { self }
        #else
        self
        #endif
    }
}
