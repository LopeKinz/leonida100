import SwiftUI
import UniformTypeIdentifiers

/// Playthrough profiles plus backup export/import.
struct ProfilesView: View {
    let data: GameData
    @EnvironmentObject var progress: ProgressStore
    @Environment(\.dismiss) private var dismiss

    @State private var nameDraft = ""
    @State private var renaming: Profile?
    @State private var adding = false
    @State private var deleting: Profile?
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(progress.profiles) { profile in
                        Button {
                            progress.select(profile.id)
                        } label: {
                            HStack {
                                Image(systemName: profile.id == progress.activeID ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(profile.id == progress.activeID ? Theme.cyan : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(profile.name).font(.headline).foregroundStyle(.white)
                                    Text(summary(profile)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .swipeActions {
                            if progress.profiles.count > 1 {
                                Button("Delete", role: .destructive) { deleting = profile }
                            }
                            Button("Rename") {
                                nameDraft = profile.name
                                renaming = profile
                            }
                            .tint(Theme.cyan)
                        }
                    }
                    Button {
                        nameDraft = ""
                        adding = true
                    } label: {
                        Label("New playthrough", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("Playthroughs")
                } footer: {
                    Text("Tap to switch. Swipe left to rename or delete. Every profile has its own ticks, counters and chapter.")
                }

                Section {
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Share backup file", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Button {
                            do { exportURL = try progress.exportFile() } catch { message = error.localizedDescription }
                        } label: {
                            Label("Export all profiles", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        importing = true
                    } label: {
                        Label("Import backup", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("Backup")
                } footer: {
                    Text("Progress is saved automatically to “progress.json” in this app's folder in the Files app. Export a copy before reinstalling the app.")
                }

                if let error = progress.saveError {
                    Section { Text(error).foregroundStyle(.orange) }
                }
            }
            .screenBackground()
            .navigationTitle("Profiles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .alert("New playthrough", isPresented: $adding) {
                TextField("Name", text: $nameDraft)
                Button("Create") { progress.addProfile(named: nameDraft) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $nameDraft)
                Button("Save") { if let renaming { progress.rename(renaming.id, to: nameDraft) } }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Delete “\(deleting?.name ?? "")” and all its progress?",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let deleting { progress.delete(deleting.id) } }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    do {
                        let n = try progress.importFile(url)
                        message = "Imported \(n) profile(s)."
                    } catch {
                        message = "Import failed: \(error.localizedDescription)"
                    }
                case .failure(let error):
                    message = error.localizedDescription
                }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func summary(_ profile: Profile) -> String {
        let percent = data.checklist.categories.reduce(0.0) { sum, cat in
            sum + Double(cat.weight) * min(1, Double(profile.counts[cat.id] ?? 0) / Double(max(cat.required, 1)))
        }
        return String(format: "%.1f%% · ", percent) + data.chapterName(profile.currentChapter) + " · \(profile.checked.count) ticks"
    }
}
