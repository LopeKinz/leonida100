import SwiftUI

/// Playthroughs, backups and everything about the app itself.
struct PlaythroughsSheet: View {
    let data: GameData
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appLanguage") private var language = AppLanguage.preferred
    @AppStorage("keepAwake") private var keepAwake = false
    @Environment(DataStore.self) private var store
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    SaveProblems()
                    Section {
                        if typeSize.isAccessibilitySize {
                            Picker("Language", selection: $language) {
                                ForEach(AppLanguage.allCases, id: \.self) { Text(verbatim: $0.name).tag($0) }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                        } else {
                            SegmentedSwitch(title: ui("Language"), options: AppLanguage.allCases.map { ($0, $0.name) }, selection: $language)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                        }
                    } header: {
                        SettingsHeader(ui("Language"))
                    }
                    Section {
                        NavigationLink { ManagePlaythroughs(data: data) } label: { currentPlaythrough }
                    } header: {
                        SettingsHeader(ui("Current playthrough"))
                    }
                    BackupSection(data: data)
                    Section {
                        Toggle(isOn: $keepAwake) { Label("Keep screen on", systemImage: "sun.max") }
                            .accessibilityHint("The phone stays awake next to your TV while the app is open.")
                        NavigationLink { GameDataSettings(data: data) } label: {
                            if store.needsNewerApp || store.problem != nil {
                                Label("Game data and storage", systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.caution)
                            } else {
                                Label("Game data and storage", systemImage: "externaldrive")
                            }
                        }
                        NavigationLink { AboutScreen(data: data) } label: { Label("About, sources and privacy", systemImage: "info.circle") }
                    } header: {
                        SettingsHeader(ui("App"))
                    }
                    Section {
                        Link(destination: Feedback.feature) { Label("Suggest a feature", systemImage: "lightbulb") }
                        Link(destination: Feedback.missingData) { Label("Report missing data", systemImage: "exclamationmark.bubble") }
                    } header: {
                        SettingsHeader(ui("Feedback"))
                    } footer: {
                        SettingsNote(ui("Opens a form on GitHub. You need a free GitHub account to send it."))
                    }
                }
                .listRowBackground(Color.surface)
                .listRowSeparatorTint(.hairline)
            }
            .foregroundStyle(.ink)
            .pageBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.foregroundStyle(.ink) } }
        }
    }

    private var currentPlaythrough: some View {
        let play = progress.play(data)
        let chapter = data.chapter(play.chapter)?.shortLabel ?? ui("Chapter %lld", play.chapter)
        return VStack(alignment: .leading, spacing: 4) {
            Text(progress.activeName).font(.headline)
            Text(ui("%@, %lld%%", chapter, play.percentDone)).font(.subheadline).monospacedDigit().foregroundStyle(.inkSecondary)
            if let mission = play.settingsMissionSummary {
                Text(mission).font(.subheadline).foregroundStyle(.ink)
            }
            Text("Manage playthroughs").font(.subheadline.weight(.semibold)).foregroundStyle(.go)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

extension Playthrough {
    var settingsGuideName: String? {
        if let stage = activeStage, stage.hasParts { return stage.name + " · " + stage.partLabel }
        return activeMission?.name ?? activeQuest?.title
    }

    /// Closing a guide keeps the current part, even without a wait reason.
    fileprivate var settingsBookmarks: [MissionStage] {
        let ready = profile.missionStages.keys.sorted().compactMap { id -> MissionStage? in
            guard id != profile.activeMissionID, profile.missionStages[id]?.wait == nil,
                  let saved = stage(for: id), !saved.isWaiting, canResume(id) else { return nil }
            return saved
        }
        return waitingMissions + ready
    }

    fileprivate var settingsMissionSummary: String? {
        if let active = settingsGuideName { return active }
        let saved = settingsBookmarks
        guard let first = saved.first else { return nil }
        if saved.count > 1 { return SavedMissionProgress.title(for: saved) }
        return first.name + " · " + first.status
    }
}

/// Show the backup's own guide and locks, even when a different playthrough is active.
struct SavedMissionProgress: View {
    let play: Playthrough

    nonisolated static func title(for saved: [MissionStage]) -> String {
        saved.allSatisfy(\.isWaiting) ? ui("Paused missions · %lld", saved.count) : ui("Mission bookmarks") + " · \(saved.count)"
    }

    var body: some View {
        if let guide = play.settingsGuideName {
            LabeledContent(ui("Active mission")) {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(guide)
                    if let title = play.activeStage?.part?.title { Text(title).font(.footnote) }
                }
                .multilineTextAlignment(.trailing)
            }
        }
        let saved = play.settingsBookmarks
        if !saved.isEmpty {
            DisclosureGroup(Self.title(for: saved)) {
                ForEach(saved) { stage in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(stage.name).font(.subheadline.weight(.semibold))
                        if stage.hasParts {
                            Text([stage.status, stage.blockedBy.isEmpty ? stage.part?.title : nil].compactMap { $0 }.joined(separator: " · "))
                                .font(.subheadline)
                        }
                        if stage.isWaiting, let condition = stage.condition {
                            Text(condition).font(.footnote).foregroundStyle(.inkSecondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
            .tint(.go)
        }
    }
}

/// Keep switching, editing and resetting saves separate from everyday settings.
private struct ManagePlaythroughs: View {
    let data: GameData
    @State private var draft = ""
    @State private var renaming: Profile?
    @State private var deleting: Profile?

    var body: some View {
        Form {
            Group {
                SaveProblems(showRecovery: false)
                PlaythroughsSection(data: data, draft: $draft, renaming: $renaming, deleting: $deleting)
                StorySection(data: data)
                ResetSection()
            }
            .listRowBackground(Color.surface)
            .listRowSeparatorTint(.hairline)
        }
        .foregroundStyle(.ink)
        .pageBackground()
        // Rows outside the screen do not exist and could not show a dialog.
        .background { PlaythroughDialogs(draft: $draft, renaming: $renaming, deleting: $deleting) }
        .navigationTitle("Playthroughs")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SettingsHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).headingFont(22).foregroundStyle(.ink).textCase(nil).accessibilityAddTraits(.isHeader)
    }
}

struct SettingsNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View { Text(text).font(.footnote).foregroundStyle(.inkSecondary) }
}

/// Something is wrong with the progress file: first thing on the page.
private struct SaveProblems: View {
    var showRecovery = true
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        if let error = progress.backupError {
            warning(ui("Backup failed"), text: error)
        }
        if let error = progress.saveError {
            warning(ui("Your progress is not being saved"), text: ui("%@ Free some space on the iPhone, then tick something to save again.", error))
        }
        if showRecovery, let file = progress.rescuedFile {
            warning(ui("Your old progress could not be read"),
                    text: ui("The app started a new playthrough. The old file is kept in this app's folder in the Files app as “%@”. If there is an automatic backup below, restore it.", file))
        }
    }

    private func warning(_ title: String, text: String) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(.caution)
                    Text(text).font(.subheadline).foregroundStyle(.ink)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.caution)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct PlaythroughsSection: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @State private var isAdding = false
    @Binding var draft: String
    @Binding var renaming: Profile?
    @Binding var deleting: Profile?

    var body: some View {
        Section {
            ForEach(progress.profiles) { profile in
                PlaythroughRow(data: data, profile: profile, name: progress.displayName(for: profile), isActive: profile.id == progress.activeID, canDelete: progress.profiles.count > 1) {
                    withAnimation(.snappy) { progress.select(profile.id) }
                } rename: {
                    draft = profile.displayName
                    renaming = profile
                } delete: {
                    deleting = profile
                }
            }
            Button {
                draft = ""
                isAdding = true
            } label: {
                Label("New playthrough", systemImage: "plus")
            }
            .foregroundStyle(.go)
            .sensoryFeedback(.selection, trigger: progress.activeID)
            .alert("New playthrough", isPresented: $isAdding) {
                TextField("Name", text: $draft)
                Button("Create") { progress.addProfile(named: draft) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It starts at the Prologue with nothing ticked.")
            }
        } header: {
            SettingsHeader(ui("Choose a playthrough"))
        } footer: {
            SettingsNote(ui("Each playthrough keeps its own mission parts, pauses, saved glitches and test results."))
        }
    }
}

/// One view can present one alert, so each hangs on a view of its own.
private struct PlaythroughDialogs: View {
    @Binding var draft: String
    @Binding var renaming: Profile?
    @Binding var deleting: Profile?
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        ZStack {
            Color.clear.alert("Rename playthrough", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { profile in
                TextField("Name", text: $draft)
                Button("Save") { progress.rename(profile.id, to: draft) }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) {}
            }
            Color.clear.alert("Delete “\(deleting.map { progress.displayName(for: $0) } ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { profile in
                Button("Delete", role: .destructive) { withAnimation(.snappy) { progress.delete(profile.id) } }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(ui("This deletes the playthrough, including mission progress, safe codes, saved places and glitch marks. A backup is made first."))
            }
        }
    }
}

/// "1 tick" or "19 ticks".
func tickCount(_ count: Int) -> String { count == 1 ? ui("1 tick") : ui("%lld ticks", count) }

private struct PlaythroughRow: View {
    let data: GameData
    let profile: Profile
    let name: String
    let isActive: Bool
    let canDelete: Bool
    let select: () -> Void
    let rename: () -> Void
    let delete: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let play = Playthrough(data: data, profile: profile)
        let percent = play.percentDone
        let mission = play.settingsMissionSummary
        let chapter = data.chapter(profile.currentChapter)?.label ?? ui("Chapter %lld", profile.currentChapter)
        let number = Text("\(percent)%").signFont(24).foregroundStyle(isActive ? Color.go : .ink).lineLimit(1).fixedSize()
        HStack(spacing: 8) {
            Button(action: select) {
                HStack(spacing: 12) {
                    Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isActive ? Color.go : .road)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.body.weight(.semibold)).foregroundStyle(.ink)
                        Text(chapter).font(.subheadline).foregroundStyle(.inkSecondary)
                        if let mission { Text(mission).font(.footnote).foregroundStyle(.inkSecondary) }
                        if typeSize.isAccessibilitySize { number }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if !typeSize.isAccessibilitySize { number }
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue([chapter, "\(percent)%", mission].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, select)
            Menu {
                Button(action: rename) { Label("Rename", systemImage: "pencil") }
                if canDelete { Button(role: .destructive, action: delete) { Label("Delete", systemImage: "trash") } }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(.inkSecondary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Options for \(name)")
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 6))
    }
}

private struct StorySection: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var pendingChapter: Int?

    var body: some View {
        Section {
            SavedMissionProgress(play: progress.play(data))
            Button { router.sheet = .position } label: { Label("Set your position in the story", systemImage: "location.north.fill") }
                .foregroundStyle(.go)
            Menu {
                Picker("Chapter", selection: Binding(get: { progress.currentChapter }, set: chooseChapter)) {
                    ForEach(data.chapters) { Text($0.label).tag($0.number) }
                }
            } label: {
                Label("Change chapter", systemImage: "book").foregroundStyle(.go)
            }
            .alert("Change chapter?", isPresented: Binding(get: { pendingChapter != nil }, set: { if !$0 { pendingChapter = nil } }),
                   presenting: pendingChapter) { chapter in
                Button("Change chapter") { progress.currentChapter = chapter }
                Button("Cancel", role: .cancel) {}
            } message: { chapter in
                let name = data.chapter(chapter)?.shortLabel ?? ui("Chapter %lld", chapter)
                Text(ui("Switching to %@ can end the current trip or close the mission guide. Your ticks and saved places stay.", name))
            }
        } header: {
            SettingsHeader(ui("Story"))
        } footer: {
            SettingsNote(ui("Setting your position marks earlier missions as done. Choosing a chapter leaves your ticks unchanged."))
        }
    }

    private func chooseChapter(_ number: Int) {
        guard number != progress.currentChapter else { return }
        if !progress.active.tripIDs.isEmpty || progress.active.activeMissionID != nil {
            pendingChapter = number
        } else {
            progress.currentChapter = number
        }
    }
}

private struct ResetSection: View {
    @Environment(ProgressStore.self) private var progress
    @State private var isAsking = false

    var body: some View {
        let profile = progress.active, name = progress.activeName
        let isUntouched = profile.activeMissionID == nil && profile.safeCodes.isEmpty && profile.savedPlaces.isEmpty && profile.tripIDs.isEmpty
            && profile.missionStages.isEmpty && profile.glitchMarks.isEmpty && profile.playGoal == .story && profile.later.isEmpty
            && profile.checked.isEmpty && profile.missed.isEmpty && profile.counts.isEmpty && profile.currentChapter == 0
        Section {
            Button("Reset this playthrough", role: .destructive) { isAsking = true }
                .foregroundStyle(isUntouched ? Color.inkTertiary : .caution)
                .disabled(isUntouched)
                .alert("Reset “\(name)”?", isPresented: $isAsking) {
                    Button("Reset", role: .destructive) { progress.reset() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(ui("You’ll restart at the Prologue. This clears ticks, mission parts, pauses, saved places, the trip, safe codes and glitch marks for this playthrough. A backup is made first."))
                }
        } footer: {
            SettingsNote(ui("Only “%@” is cleared. Other playthroughs stay as they are.", name))
        }
    }
}
