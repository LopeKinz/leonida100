import SwiftUI

/// Playthroughs, backups and everything about the app itself.
struct PlaythroughsSheet: View {
    let data: GameData
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appLanguage") private var language = AppLanguage.preferred
    @AppStorage("keepAwake") private var keepAwake = false
    /// The name being typed.
    @State private var draft = ""
    @State private var renaming: Profile?
    @State private var deleting: Profile?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    SaveProblems()
                    PlaythroughsSection(data: data, draft: $draft, renaming: $renaming, deleting: $deleting)
                    StorySection(data: data)
                    Section {
                        Picker("Language", selection: $language) {
                            ForEach(AppLanguage.allCases, id: \.self) { Text(verbatim: $0.name).tag($0) }
                        }
                        Toggle("Keep screen on", isOn: $keepAwake)
                    } footer: {
                        if language == .de {
                            SettingsNote(ui("Some German guide titles are editorial translations. Search also understands the original names."))
                        }
                        SettingsNote(ui("The phone stays awake next to your TV while the app is open."))
                    }
                    BackupSection(data: data)
                    GameDataSection(data: data)
                    StorageSection()
                    Section {
                        Link(destination: Feedback.feature) { Label("Suggest a feature", systemImage: "lightbulb") }
                        Link(destination: Feedback.missingData) { Label("Report missing data", systemImage: "exclamationmark.bubble") }
                    } header: {
                        SettingsHeader(ui("Feedback"))
                    } footer: {
                        SettingsNote(ui("Opens a form on GitHub. You need a free GitHub account to send it."))
                    }
                    Section {
                        NavigationLink { AboutScreen(data: data) } label: { Label("About, sources and privacy", systemImage: "info.circle") }
                    }
                    ResetSection()
                }
                .listRowBackground(Color.surface)
                .listRowSeparatorTint(.hairline)
            }
            .foregroundStyle(.ink)
            .pageBackground()
            // Not on a row: rows outside the screen do not exist and could not show a dialog.
            .background { PlaythroughDialogs(draft: $draft, renaming: $renaming, deleting: $deleting) }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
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

    var body: some View { Text(text).font(.footnote).foregroundStyle(.inkTertiary) }
}

/// Something is wrong with the progress file: first thing on the page.
private struct SaveProblems: View {
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        if let error = progress.backupError {
            warning(ui("Backup failed"), text: error)
        }
        if let error = progress.saveError {
            warning(ui("Your progress is not being saved"), text: ui("%@ Free some space on the iPhone, then tick something to save again.", error))
        }
        if let file = progress.rescuedFile {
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
                PlaythroughRow(data: data, profile: profile, isActive: profile.id == progress.activeID, canDelete: progress.profiles.count > 1) {
                    withAnimation(.snappy) { progress.select(profile.id) }
                } rename: {
                    draft = profile.name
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
            SettingsHeader(ui("Playthroughs"))
        } footer: {
            SettingsNote(ui("Each playthrough has its own ticks, counters and chapter."))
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
                Button("Cancel", role: .cancel) {}
            }
            Color.clear.alert("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { profile in
                Button("Delete", role: .destructive) { withAnimation(.snappy) { progress.delete(profile.id) } }
                Button("Cancel", role: .cancel) {}
            } message: { profile in
                Text("This removes \(tickCount(profile.checked.count)). A copy is kept under Automatic backups.")
            }
        }
    }
}

/// "1 tick" or "19 ticks".
func tickCount(_ count: Int) -> String { count == 1 ? ui("1 tick") : ui("%lld ticks", count) }

private struct PlaythroughRow: View {
    let data: GameData
    let profile: Profile
    let isActive: Bool
    let canDelete: Bool
    let select: () -> Void
    let rename: () -> Void
    let delete: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let percent = Playthrough(data: data, profile: profile).percentDone
        let chapter = data.chapter(profile.currentChapter)?.label ?? ui("Chapter %lld", profile.currentChapter)
        let number = Text("\(percent)%").signFont(24).foregroundStyle(isActive ? Color.go : .ink).lineLimit(1).fixedSize()
        HStack(spacing: 8) {
            Button(action: select) {
                HStack(spacing: 12) {
                    Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isActive ? Color.go : .road)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name).font(.body.weight(.semibold)).foregroundStyle(.ink)
                        Text(chapter).font(.subheadline).foregroundStyle(.inkSecondary)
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
            .accessibilityLabel(profile.name)
            .accessibilityValue("\(chapter), \(percent)%")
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
            .accessibilityLabel("Options for \(profile.name)")
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 6))
    }
}

private struct StorySection: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        Section {
            Button { router.sheet = .position } label: { Label("Set your position in the story", systemImage: "location.north.fill") }
                .foregroundStyle(.go)
            Picker("Chapter", selection: Binding(get: { progress.currentChapter }, set: { progress.currentChapter = $0 })) {
                ForEach(data.chapters) { Text($0.number == 0 ? $0.name : "\($0.number) \($0.name)").tag($0.number) }
            }
            .tint(.inkSecondary)
        } header: {
            SettingsHeader(ui("Story"))
        } footer: {
            SettingsNote(ui("Setting your position ticks the missions before it. Changing only the chapter ticks nothing. The app moves on by itself when you finish a chapter."))
        }
    }
}

private struct ResetSection: View {
    @Environment(ProgressStore.self) private var progress
    @State private var isAsking = false

    var body: some View {
        let profile = progress.active
        let isUntouched = profile.activeMissionID == nil && profile.safeCodes.isEmpty && profile.savedPlaces.isEmpty && profile.checked.isEmpty && profile.missed.isEmpty && profile.counts.isEmpty && profile.currentChapter == 0
        Section {
            Button("Reset this playthrough", role: .destructive) { isAsking = true }
                .foregroundStyle(isUntouched ? Color.inkTertiary : .caution)
                .disabled(isUntouched)
                .alert("Reset “\(profile.name)”?", isPresented: $isAsking) {
                    Button("Reset", role: .destructive) { progress.reset() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This clears \(tickCount(profile.checked.count)) and all counters and goes back to the Prologue. A copy is kept under Automatic backups.")
                }
        } footer: {
            SettingsNote(ui("Only “%@” is cleared. Other playthroughs stay as they are.", profile.name))
        }
    }
}
