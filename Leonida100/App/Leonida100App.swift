import SwiftUI
import UIKit

@main
struct Leonida100App: App {
    @State private var store = DataStore()
    @State private var progress = Self.openProgress()
    @State private var router = Router()
    @AppStorage("appLanguage") private var language = AppLanguage.preferred
    @AppStorage("keepAwake") private var keepAwake = false
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(progress)
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(.go)
                .environment(\.locale, language.locale)
                .task { router.restore() }
                .task(id: language) {
                    await store.load(language: language)
                    // The first screen comes first; updates and housekeeping can wait.
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    await store.refreshIfStale()
                    let tiles = TileStore.root
                    Task.detached(priority: .utility) { DiskCache.trim(tiles, to: DiskCache.tileBudget) }
                }
                .onChange(of: keepAwake, initial: true) { UIApplication.shared.isIdleTimerDisabled = keepAwake }
        }
        .onChange(of: phase) {
            switch phase {
            case .active: if store.data != nil { Task { await store.refreshIfStale() } }
            case .background:
                progress.flush()
                router.save()
            default: break
            }
        }
    }

    private static func openProgress() -> ProgressStore {
        #if DEBUG
        // The preview run in the simulator (tools/preview) starts with a prepared playthrough.
        if let path = ProcessInfo.processInfo.environment["PREVIEW_PROGRESS"] { return ProgressStore(fileURL: URL(fileURLWithPath: path)) }
        #endif
        return ProgressStore()
    }
}
