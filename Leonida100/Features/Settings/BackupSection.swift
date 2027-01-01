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

private struct BackupReview {
    var preview: ProgressStore.ImportPreview?
    var date: Date?
    var outcome: Outcome?

    @MainActor mutating func open(_ url: URL, date: Date? = nil, progress: ProgressStore) {
        self.date = date
        do {
            preview = try progress.previewImport(url)
        } catch {
            let code = (error as? CocoaError)?.code
            let text = error is DecodingError || code == .fileReadCorruptFile ? ui("This is not a backup from this app, or a newer version of the app made it.")
                : code == .fileReadTooLarge ? ui("The file is too large to be a backup from this app.") : ui("The file could not be opened.")
            outcome = Outcome(title: ui("Nothing was changed"), text: text)
        }
    }
}

private struct BackupDialogs: View {
    let data: GameData
    @Binding var review: BackupReview
    var onLoad: () -> Void = {}
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        let title = review.date.map { ui("Restore backup from %@?", $0.formatted(.appDate)) } ?? ui("Import this backup?")
        ZStack {
            Color.clear.alert(title, isPresented: Binding(get: { review.preview != nil }, set: { if !$0 { review.preview = nil } }),
                              presenting: review.preview) { preview in
                Button(review.date == nil ? ui("Import") : ui("Restore"), role: .destructive) {
                    let count = progress.importFile(preview)
                    review.outcome = Outcome(title: review.date == nil ? ui("Backup imported") : ui("Backup restored"),
                                             text: ui("%@ loaded. Your previous progress is under Automatic backups.", count == 1 ? ui("1 playthrough was") : ui("%lld playthroughs were", count)))
                    onLoad()
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text(verbatim: summary($0)) }
            Color.clear.alert(review.outcome?.title ?? "", isPresented: Binding(get: { review.outcome != nil }, set: { if !$0 { review.outcome = nil } }),
                              presenting: review.outcome) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0.text) }
        }
    }

    private func summary(_ preview: ProgressStore.ImportPreview) -> String {
        let play = Playthrough(data: data, profile: preview.active)
        let chapter = data.chapter(play.chapter)?.shortLabel ?? ui("Chapter %lld", play.chapter)
        let safes = data.points[MapLayerInfo.safes] ?? []
        let changes = preview.changes.map { change in
            guard let old = change.previousName else { return ui("New playthrough “%@” with %@.", change.name, tickCount(change.added)) }
            let name = old == change.name ? old : "\(old) → \(change.name)"
            return ui("“%@” gains %@ and loses %lld.", name, tickCount(change.added), change.removed)
        }
        let deadlines = play.deadlines.count
        let guide = play.activeMission?.name ?? play.activeQuest?.title
        return ui("Active afterwards\n%@ · %@ · %lld%%\n", play.profile.name, chapter, play.percentDone)
            + ui("%lld/%lld missions · %lld/%lld safes\n", play.storyDone, data.missions.count, safes.filter(play.isFound).count, safes.count)
            + (guide.map { ui("In progress · ") + $0 + "\n" } ?? "")
            + (deadlines == 1 ? ui("1 open deadline") : ui("%lld open deadlines", deadlines))
            + "\n\n" + changes.joined(separator: "\n")
            + ui("\n\nThis replaces matching playthroughs and keeps all others. Your progress is backed up first.")
    }
}

struct BackupSection: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @State private var isImporting = false
    @State private var review = BackupReview()

    var body: some View {
        Section {
            ShareLink(item: BackupFile(progress: progress), preview: SharePreview("Leonida 100% backup")) {
                Label("Export a backup", systemImage: "square.and.arrow.up")
            }
            Button { isImporting = true } label: { Label("Import a backup", systemImage: "square.and.arrow.down") }
                .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
                    switch result {
                    case .success(let url): review.open(url, progress: progress)
                    case .failure: review.outcome = Outcome(title: ui("Nothing was changed"), text: ui("The file could not be opened."))
                    }
                }
                .background { BackupDialogs(data: data, review: $review) }
            NavigationLink { BackupsScreen(data: data) } label: { Label("Automatic backups", systemImage: "clock.arrow.circlepath") }
        } header: {
            SettingsHeader(ui("Backup"))
        } footer: {
            SettingsNote(ui("A backup holds all playthroughs. Importing one replaces the playthroughs it contains and keeps the others. Export one before you delete or reinstall the app."))
        }
    }
}

/// Copies the app made by itself before a big change.
private struct BackupsScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @State private var backups: [ProgressStore.Backup]?
    @State private var review = BackupReview()

    var body: some View {
        List {
            if let backups, !backups.isEmpty {
                Section {
                    ForEach(backups) { backup in
                        Button { review.open(backup.url, date: backup.date, progress: progress) } label: { row(backup) }
                    }
                } footer: {
                    SettingsNote(ui("The app keeps the newest 8 copies. Tap one to review it before restoring."))
                }
                .listRowBackground(Color.surface)
                .listRowSeparatorTint(.hairline)
            }
        }
        .overlay {
            if backups?.isEmpty == true {
                EmptyHint(title: ui("No automatic backups yet"), text: ui("The app makes one before you reset, delete or import a playthrough or set your position in the story."), symbol: "clock.arrow.circlepath")
            }
        }
        .pageBackground()
        .background { BackupDialogs(data: data, review: $review) { backups = progress.backups() } }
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
        case "before catch up": return ui("Before you set your position in the story")
        case "before reset": return ui("Before a reset")
        case "before delete": return ui("Before you deleted a playthrough")
        case "before import": return ui("Before an import or restore")
        default: return ui("Made by the app")
        }
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    static var appDate: Date.FormatStyle { Date.FormatStyle(date: .abbreviated, time: .shortened, locale: AppLanguage.current.locale) }
}
