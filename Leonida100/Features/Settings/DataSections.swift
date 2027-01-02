import Accessibility
import SwiftUI

struct GameDataSettings: View {
    let data: GameData

    var body: some View {
        Form {
            Group {
                GameDataSection(data: data)
                StorageSection()
            }
            .listRowBackground(Color.surface)
            .listRowSeparatorTint(.hairline)
        }
        .foregroundStyle(.ink)
        .pageBackground()
        .navigationTitle("Game data and storage")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Version of the game data and the way to a newer one.
struct GameDataSection: View {
    let data: GameData
    @Environment(DataStore.self) private var store

    var body: some View {
        Section {
            LabeledContent("Version", value: (try? Date(data.manifest.updated, strategy: .iso8601))?.formatted(.appDate) ?? data.manifest.updated)
            LabeledContent("Last check", value: store.lastCheck?.formatted(.appDate) ?? ui("Not since you opened the app"))
            if !data.glitches.isEmpty {
                LabeledContent("Glitches & fixes", value: String(data.glitches.count))
            }
            if let last = store.lastDownload {
                LabeledContent("Last download", value: ui("%lld of %lld files", last.changed, last.total))
            }
            Button { Task { await store.refresh() } } label: {
                HStack {
                    Label(store.refreshing ? ui("Checking") : ui("Check now"), systemImage: "arrow.clockwise")
                    Spacer()
                    if store.refreshing { ProgressView().tint(.inkSecondary) }
                }
            }
            .foregroundStyle(store.refreshing ? Color.inkSecondary : .go)
            .disabled(store.refreshing)
            .onChange(of: store.refreshing) { _, refreshing in
                guard !refreshing else { return }
                AccessibilityNotification.Announcement(store.problem ?? (store.needsNewerApp ? ui("New data needs a newer app") : ui("Game data is up to date"))).post()
            }
            if store.needsNewerApp {
                note(ui("New game data is out, but this version of the app cannot read it."))
                Link(destination: URL(string: Feedback.appRepo + "/releases")!) { Label("Get the new app version", systemImage: "arrow.down.circle") }
            } else if let problem = store.problem {
                note(problem)
            }
        } header: {
            SettingsHeader(ui("Game data"))
        } footer: {
            SettingsNote(ui("The app looks for corrections when you open it. Your ticks are never touched."))
        }
    }

    private func note(_ text: String) -> some View {
        Label { Text(text).font(.subheadline) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.caution) }
    }
}

struct StorageSection: View {
    @State private var size: Int?
    @State private var confirmClear = false
    @State private var clearing = false

    var body: some View {
        let isEmpty = (size ?? 0) == 0
        Section {
            LabeledContent("Saved map areas", value: text)
                .task { await measure() }
            Button("Clear saved map areas", role: .destructive) { confirmClear = true }
                .foregroundStyle(isEmpty || clearing ? Color.inkTertiary : .caution)
                .disabled(isEmpty || clearing)
                .alert("Clear saved map areas?", isPresented: $confirmClear) {
                    Button("Clear saved map areas", role: .destructive) {
                        clearing = true
                        Task {
                            await TileStore.clearAll()
                            await measure()
                            clearing = false
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("You’ll need an internet connection to reload these areas. Your progress and saved places stay.")
                }
        } header: {
            SettingsHeader(ui("Storage"))
        } footer: {
            SettingsNote(ui("Areas you have looked at work offline. After clearing, they load again the next time you see them. The app keeps about %lld MB of them. Photos and symbols are saved separately and are not counted here.", DiskCache.tileBudget / 1_000_000))
        }
    }

    private var text: String {
        guard let size else { return ui("Measuring") }
        return size == 0 ? ui("None") : Int64(size).formatted(.byteCount(style: .file).locale(AppLanguage.current.locale))
    }

    private func measure() async {
        let folder = TileStore.root
        size = await Task.detached(priority: .utility) { DiskCache.size(of: folder) }.value
    }
}
