import SwiftUI

@main
struct Leonida100App: App {
    @StateObject private var dataStore = DataStore()
    @StateObject private var progress = ProgressStore()

    init() {
        // Map screenshots come from a CDN with long cache headers; keep them on disk.
        URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 500_000_000)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(dataStore)
                .environmentObject(progress)
                .preferredColorScheme(.dark)
                .tint(Theme.magenta)
                .task { await dataStore.start() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var dataStore: DataStore
    @EnvironmentObject var progress: ProgressStore
    @State private var recap: ChapterRecap?

    var body: some View {
        if let data = dataStore.data {
            TabView {
                DashboardView(data: data)
                    .tabItem { Label("Dashboard", systemImage: "gauge.with.dots.needle.67percent") }
                NowView(data: data)
                    .tabItem { Label("Now", systemImage: "location.fill") }
                MapTab(data: data)
                    .tabItem { Label("Map", systemImage: "map.fill") }
                ChecklistView(data: data)
                    .tabItem { Label("Checklist", systemImage: "checklist") }
                StoryView(data: data)
                    .tabItem { Label("Story", systemImage: "book.fill") }
            }
            .minimizingTabBar()
            .onChange(of: progress.checked) { old, new in advanceIfChapterDone(data, old, new) }
            .sheet(item: $recap) { r in ChapterRecapView(data: data, recap: r) }
            .sensoryFeedback(.success, trigger: recap?.chapter)
        } else {
            VStack(spacing: 12) {
                ProgressView()
                Text(dataStore.lastError ?? "Loading data…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg.ignoresSafeArea())
        }
    }

    /// Ticking the last open mission of a chapter moves "Now" on to the next chapter and
    /// shows a recap of what that chapter still had to offer.
    private func advanceIfChapterDone(_ data: GameData, _ old: Set<String>, _ new: Set<String>) {
        func done(_ chapter: Int, _ ticks: Set<String>) -> Bool {
            let ids = data.missions.missions.filter { $0.chapter == chapter }.map(\.id)
            return !ids.isEmpty && ids.allSatisfy { ticks.contains($0) }
        }
        // Only a single new tick counts; switching or importing profiles changes many at once.
        guard new.subtracting(old).count == 1, new.count == old.count + 1 else { return }
        let chapters = data.chapters.chapters.map(\.number)
        guard let finished = chapters.filter({ done($0, new) && !done($0, old) }).max(),
              finished >= progress.currentChapter else { return }
        let next = chapters.filter { $0 > finished }.min()
        if let next { progress.currentChapter = next }
        recap = ChapterRecap(chapter: finished, next: next)
    }
}
