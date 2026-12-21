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
}
