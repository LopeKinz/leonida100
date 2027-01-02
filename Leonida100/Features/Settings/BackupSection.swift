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
    @State private var afterDismiss: Outcome?
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        Color.clear
            .sheet(item: $review.preview, onDismiss: {
                guard let afterDismiss else { return }
                review.outcome = afterDismiss
                self.afterDismiss = nil
                onLoad()
            }) { preview in
                BackupComparison(data: data, preview: preview, date: review.date) { id in
                    let count = progress.importFile(preview, copying: id)
                    guard count > 0 else { return false }
                    let message = id == nil
                        ? ui("“%@” is now active. Your previous progress is in the backup history.", progress.activeName)
                        : ui("“%@” is now active. Your other playthroughs are unchanged.", progress.activeName)
                    afterDismiss = Outcome(title: id == nil ? ui("Backup restored") : ui("Copy opened"), text: message)
                    review.preview = nil
                    return true
                }
            }
            .alert(review.outcome?.title ?? "", isPresented: Binding(get: { review.outcome != nil }, set: { if !$0 { review.outcome = nil } }),
                   presenting: review.outcome) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0.text) }
    }
}

/// A player can inspect one save at a time without importing the rest of the file.
private struct BackupComparison: View {
    let data: GameData
    let preview: ProgressStore.ImportPreview
    let date: Date?
    let load: (UUID?) -> Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(ProgressStore.self) private var progress
    @State private var replacing = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        Text("Open a copy to keep all your current playthroughs. Arrows show the change from your current progress to the backup.")
                            .font(.subheadline)
                            .foregroundStyle(.inkSecondary)
                    } header: {
                        if let date { SettingsHeader(date.formatted(.appDate)) }
                    }
                    ForEach(preview.changes) { change in
                        comparison(change)
                    }
                    Section {
                        Button(role: .destructive) { replacing = true } label: {
                            Label("Restore full backup", systemImage: "clock.arrow.circlepath")
                        }
                    } footer: {
                        SettingsNote(ui("Restoring all playthroughs activates “%@” and replaces matching playthroughs. A recovery copy is saved first.", preview.changes.first { $0.id == preview.active.id }?.name ?? preview.active.displayName))
                    }
                }
                .listRowBackground(Color.surface)
                .listRowSeparatorTint(.hairline)
            }
            .listStyle(.insetGrouped)
            .pageBackground()
            .navigationTitle("Review backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.foregroundStyle(.ink) } }
            .alert("Restore full backup?", isPresented: $replacing) {
                Button("Restore", role: .destructive) { apply(nil) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Matching profiles will be replaced. All other profiles stay. A recovery copy is saved first.")
            }
            .alert("Backup failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
        }
        .presentationBackground(.page)
    }

    private func comparison(_ change: ProgressStore.ImportPreview.Change) -> some View {
        let after = Playthrough(data: data, profile: change.profile)
        let before = change.previous.map { Playthrough(data: data, profile: $0) }
        return Section {
            if let old = change.previousName, old != change.name { LabeledContent("Previous name", value: old) }
            metric(ui("Chapter"), before?.chapter, after.chapter)
            metric(ui("Progress"), before?.percentDone, after.percentDone, unit: "%")
            metric(ui("Missions"), before?.storyDone, after.storyDone)
            SavedMissionProgress(play: after)
            if let before {
                let opportunities = before.missedSince(change.profile)
                if !opportunities.isEmpty {
                    DisclosureGroup(ui("Missed since this backup · %lld", opportunities.count)) {
                        ForEach(opportunities) { entry in
                            Label(entry.title, systemImage: "clock.arrow.circlepath")
                        }
                        Text("Leonida tracks your progress. To replay a moment in GTA VI, load the corresponding save in the game.")
                            .font(.footnote).foregroundStyle(.inkSecondary)
                    }
                    .tint(.go)
                }
                difference(change, before, after)
            }
            DisclosureGroup("More details") {
                metric(ui("Trophies"), before?.earnedTrophies, after.earnedTrophies)
                metric(ui("Safes"), before.map(safeCount), safeCount(after))
                metric(ui("Saved places"), before?.profile.savedPlaces.count, after.profile.savedPlaces.count)
                metric(ui("Trip stops left"), before.map { ChapterTrip(play: $0).remaining.count }, ChapterTrip(play: after).remaining.count)
                if let destination = ChapterTrip(play: after).destination {
                    LabeledContent("Trip destination", value: destination.name)
                }
                LabeledContent("Play goal", value: after.profile.playGoal.title)
                LabeledContent("Next step", value: after.nextTitle)
                metric(ui("Personal safe codes"), before?.profile.safeCodes.count, after.profile.safeCodes.count)
                if !after.profile.glitchMarks.isEmpty || before?.profile.glitchMarks.isEmpty == false {
                    metric(ui("Marked glitches"), before?.profile.glitchMarks.count, after.profile.glitchMarks.count)
                }
                metric(ui("Open deadlines"), before?.deadlines.count, after.deadlines.count)
                if !after.profile.missionStages.isEmpty || before?.profile.missionStages.isEmpty == false {
                    metric(ui("Mission bookmarks"), before?.profile.missionStages.count, after.profile.missionStages.count)
                }
            }
            Button { apply(change.id) } label: { Label("Open as a copy", systemImage: "doc.on.doc") }
                .foregroundStyle(.go)
                .accessibilityHint(ui("Makes a new, active copy of “%@”.", change.name))
        } header: {
            SettingsHeader(change.name)
        } footer: {
            if before == nil { SettingsNote(ui("New playthrough on this iPhone.")) }
        }
    }

    private func safeCount(_ play: Playthrough) -> Int {
        (data.points[MapLayerInfo.safes] ?? []).filter(play.isFound).count
    }

    private func metric(_ title: String, _ previous: Int?, _ value: Int, unit: String = "") -> some View {
        let new = "\(value)" + unit
        let text = previous.flatMap { $0 == value ? nil : "\($0)\(unit) → " + new } ?? new
        return LabeledContent(title, value: text).monospacedDigit()
    }

    @ViewBuilder private func difference(_ change: ProgressStore.ImportPreview.Change, _ before: Playthrough, _ after: Playthrough) -> some View {
        let codes = change.codeChanges, marks = change.glitchChanges, parts = change.partChanges, places = change.removedPlaces
        let closing = before.profile.activeMissionID == after.profile.activeMissionID ? nil : before.settingsGuideName
        if codes.replaced + codes.removed > 0 || marks.replaced + marks.removed > 0 ||
            parts.replaced + parts.removed > 0 || closing != nil || places > 0 || change.changesTrip {
            VStack(alignment: .leading, spacing: 5) {
                Label("Only if you restore the full backup", systemImage: "exclamationmark.triangle.fill")
                    .fontWeight(.semibold).foregroundStyle(.caution)
                if let closing { Text(ui("Current guide closes · %@", closing)) }
                if parts.replaced + parts.removed > 0 {
                    Text(ui("Mission bookmarks · %lld changed · %lld removed", parts.replaced, parts.removed))
                }
                if codes.replaced + codes.removed > 0 {
                    Text(ui("Personal codes · %lld replaced · %lld removed", codes.replaced, codes.removed))
                }
                if marks.replaced + marks.removed > 0 {
                    Text(ui("Glitch marks · %lld changed · %lld removed", marks.replaced, marks.removed))
                }
                if places > 0 { Text(ui("Saved places removed · %lld", places)) }
                if change.changesTrip {
                    Text(change.profile.tripIDs.isEmpty ? ui("Your trip ends.") : ui("Your trip changes."))
                }
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
        }
        let categories = data.checklist.categories.filter { $0.id != "story" && before.count($0) != after.count($0) }
        let label = ui("Ticks added %lld · Removed %lld", change.added, change.removed)
        if categories.isEmpty {
            if change.added > 0 || change.removed > 0 {
                Text(label).foregroundStyle(change.removed > 0 ? Color.caution : .inkSecondary)
            }
        } else {
            DisclosureGroup(label) {
                ForEach(categories) { category in
                    LabeledContent(category.name, value: category.amountText(before.count(category)) + " → " + category.amountText(after.count(category)))
                }
            }.foregroundStyle(change.removed > 0 ? Color.caution : .ink)
        }
    }

    private func apply(_ id: UUID?) {
        guard !load(id) else { return }
        error = progress.backupError ?? ui("Nothing was changed")
        progress.clearBackupError()
    }
}

/// First launch goes straight to the two sources. Both use the same comparison and
/// recovery safeguards as the full settings screen.
struct RestoreBackupSheet: View {
    let data: GameData
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ImportBackupButton(data: data)
                    BackupHistoryLink(data: data)
                } header: {
                    SettingsHeader(ui("Where is your backup?"))
                } footer: {
                    SettingsNote(ui("Choose a Leonida file or a backup on this iPhone. You can compare the playthroughs and open one as a copy."))
                }
                .listRowBackground(Color.surface)
                .listRowSeparatorTint(.hairline)
            }
            .foregroundStyle(.ink)
            .pageBackground()
            .navigationTitle("Backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.foregroundStyle(.ink) } }
        }
    }
}

private struct BackupHistoryLink: View {
    let data: GameData

    var body: some View {
        NavigationLink { BackupsScreen(data: data) } label: { Label("Backup history", systemImage: "clock.arrow.circlepath") }
            .accessibilityIdentifier("backup.browse")
    }
}

private struct ImportBackupButton: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @State private var isImporting = false
    @State private var review = BackupReview()

    var body: some View {
        Button { isImporting = true } label: { Label("Import a backup", systemImage: "square.and.arrow.down") }
            .accessibilityIdentifier("backup.import")
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url): review.open(url, progress: progress)
                case .failure: review.outcome = Outcome(title: ui("Nothing was changed"), text: ui("The file could not be opened."))
                }
            }
            .background { BackupDialogs(data: data, review: $review) }
    }
}

struct BackupSection: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @State private var checkpoint: Outcome?

    var body: some View {
        Section {
            Button {
                if progress.checkpoint() {
                    checkpoint = Outcome(title: ui("Backup created"), text: ui("All playthroughs are saved in the backup history on this iPhone."))
                } else {
                    checkpoint = Outcome(title: ui("Backup failed"), text: progress.backupError ?? ui("Nothing was changed"))
                    progress.clearBackupError()
                }
            } label: { Label("Back up now", systemImage: "internaldrive") }
            .foregroundStyle(.go)
            .accessibilityIdentifier("backup.create")
            .alert(checkpoint?.title ?? "", isPresented: Binding(get: { checkpoint != nil }, set: { if !$0 { checkpoint = nil } }),
                   presenting: checkpoint) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0.text) }
            BackupHistoryLink(data: data)
            ShareLink(item: BackupFile(progress: progress), preview: SharePreview("Leonida 100% backup")) {
                Label("Export a backup", systemImage: "square.and.arrow.up")
            }
            ImportBackupButton(data: data)
        } header: {
            SettingsHeader(ui("Backup"))
        } footer: {
            SettingsNote(ui("Backups include all playthroughs. Export a file before deleting the app or switching phones. You can review it before importing."))
        }
    }
}

/// Manual and automatic copies use the same local history.
private struct BackupsScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @State private var backups: [ProgressStore.Backup]?
    @State private var opportunities: [URL: [String]] = [:]
    @State private var review = BackupReview()

    var body: some View {
        List {
            if let backups, !backups.isEmpty {
                Section {
                    ForEach(backups) { backup in
                        Button { review.open(backup.url, date: backup.date, progress: progress) } label: { row(backup) }
                            .accessibilityIdentifier("backup.review")
                    }
                } header: {
                    SettingsNote(ui("The app keeps the last 8 manual and automatic backups. Tap one to review it."))
                        .textCase(nil)
                } footer: {
                    if !opportunities.isEmpty {
                        SettingsNote(ui("For each missed activity, Leonida highlights the latest backup where it was available. You can open a copy without replacing your progress."))
                        SettingsNote(ui("Leonida tracks your progress. To replay a moment in GTA VI, load the corresponding save in the game."))
                    }
                }
                .listRowBackground(Color.surface)
                .listRowSeparatorTint(.hairline)
            }
        }
        .overlay {
            if backups?.isEmpty == true {
                EmptyHint(title: ui("No backups yet"), text: ui("The app makes one before you reset, delete or import a playthrough or set your position in the story."), symbol: "clock.arrow.circlepath")
            }
        }
        .pageBackground()
        .background { BackupDialogs(data: data, review: $review) { backups = progress.backups() } }
        .navigationTitle("Backup history")
        .navigationBarTitleDisplayMode(.inline)
        .task { backups = progress.backups() }
        .task(id: backups?.map(\.url)) {
            guard let backups else { return }
            opportunities = [:]
            let result = await ProgressStore.recoveryOptions(in: backups, for: progress.active, data: data)
            if !Task.isCancelled { opportunities = result }
        }
    }

    private func row(_ backup: ProgressStore.Backup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(backup.date.formatted(.appDate)).font(.body.weight(.semibold)).foregroundStyle(.ink)
            Text(reason(backup)).font(.subheadline).foregroundStyle(.inkSecondary)
            if let names = opportunities[backup.url] {
                Label(ui("Still available here · %lld", names.count), systemImage: "clock.arrow.circlepath")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.go).padding(.top, 4)
                Text(names.prefix(3).joined(separator: " · ")).font(.footnote).foregroundStyle(.ink)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func reason(_ backup: ProgressStore.Backup) -> String {
        switch backup.reason {
        case "manual": return ui("Saved by you")
        case "before mission": return ui("Before a mission with a deadline")
        case "before new map data": return ui("Before updating progress")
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
