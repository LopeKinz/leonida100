import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// The file is only written once a target is chosen in the share sheet.
private struct BackupFile: Transferable {
    let progress: ProgressStore

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { SentTransferredFile(try await $0.progress.exportFile()) }
    }
}

/// What came of an import or a restore.
private struct Outcome {
    let title: String
    let text: String
}

private extension ProgressStore {
    func load(backup url: URL, success: String) -> Outcome {
        do {
            let count = try importFile(url)
            return Outcome(title: success, text: "\(count == 1 ? "1 playthrough was" : "\(count) playthroughs were") loaded. How it was before is kept under Automatic backups.")
        } catch {
            let code = (error as? CocoaError)?.code
            let text = error is DecodingError || code == .fileReadCorruptFile ? "This is not a backup from this app, or a newer version of the app made it."
                : code == .fileReadTooLarge ? "The file is too large to be a backup from this app." : "The file could not be opened."
            return Outcome(title: "Nothing was changed", text: text)
        }
    }
}

private extension View {
    func outcomeAlert(_ outcome: Binding<Outcome?>) -> some View {
        alert(outcome.wrappedValue?.title ?? "", isPresented: Binding(get: { outcome.wrappedValue != nil }, set: { if !$0 { outcome.wrappedValue = nil } }),
              presenting: outcome.wrappedValue) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0.text) }
    }
}

struct BackupSection: View {
    @Environment(ProgressStore.self) private var progress
    @State private var isImporting = false
    @State private var outcome: Outcome?

    var body: some View {
        Section {
            ShareLink(item: BackupFile(progress: progress), preview: SharePreview("Leonida 100% backup")) {
                Label("Export a backup", systemImage: "square.and.arrow.up")
            }
            Button { isImporting = true } label: { Label("Import a backup", systemImage: "square.and.arrow.down") }
                .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
                    switch result {
                    case .success(let url): outcome = progress.load(backup: url, success: "Backup imported")
                    case .failure: outcome = Outcome(title: "Nothing was changed", text: "The file could not be opened.")
                    }
                }
                .outcomeAlert($outcome)
            NavigationLink { BackupsScreen() } label: { Label("Automatic backups", systemImage: "clock.arrow.circlepath") }
        } header: {
            SettingsHeader("Backup")
        } footer: {
            SettingsNote("A backup holds all playthroughs. Importing one replaces the playthroughs it contains and keeps the others. Export one before you delete or reinstall the app.")
        }
    }
}

/// Copies the app made by itself before a big change.
private struct BackupsScreen: View {
    @Environment(ProgressStore.self) private var progress
    @State private var backups: [ProgressStore.Backup]?
    @State private var restoring: ProgressStore.Backup?
    @State private var outcome: Outcome?

    var body: some View {
        List {
            if let backups, !backups.isEmpty {
                Section {
                    ForEach(backups) { backup in
                        Button { restoring = backup } label: { row(backup) }
                    }
                } footer: {
                    SettingsNote("The app keeps the newest 8 copies. Tap one to restore it.")
                }
                .listRowBackground(Color.surface)
                .listRowSeparatorTint(.hairline)
            }
        }
        .overlay {
            if backups?.isEmpty == true {
                EmptyHint(title: "No automatic backups yet", text: "The app makes one before you reset, delete or import a playthrough or set your position in the story.", symbol: "clock.arrow.circlepath")
            }
        }
        .pageBackground()
        .outcomeAlert($outcome)
        .background {
            Color.clear.alert("Restore this backup?", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }), presenting: restoring) { backup in
                Button("Restore") {
                    outcome = progress.load(backup: backup.url, success: "Backup restored")
                    backups = progress.backups()
                }
                Button("Cancel", role: .cancel) {}
            } message: { backup in
                Text("Its playthroughs go back to \(backup.date.formatted(.appDate)). Playthroughs you made later stay. Your current state is saved as a backup first.")
            }
        }
        .navigationTitle("Automatic backups")
        .navigationBarTitleDisplayMode(.inline)
        .task { backups = progress.backups() }
    }

    private func row(_ backup: ProgressStore.Backup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(backup.date.formatted(.appDate)).font(.body.weight(.semibold)).foregroundStyle(.ink)
            Text(reason(backup)).font(.subheadline).foregroundStyle(.inkSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func reason(_ backup: ProgressStore.Backup) -> String {
        switch backup.reason {
        case "before catch up": return "Before you set your position in the story"
        case "before reset": return "Before a reset"
        case "before delete": return "Before you deleted a playthrough"
        case "before import": return "Before an import or restore"
        default: return "Made by the app"
        }
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    /// "21 Dec 2026 at 22:31": the app is in English whatever the phone is set to.
    static var appDate: Date.FormatStyle { Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: "en_GB")) }
}
