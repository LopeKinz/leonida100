import SwiftUI

/// Catch up a returning player. A current mission is left open and its guide starts immediately.
struct StartPositionSheet: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(Router.self) private var router
    @State private var chapter = 0
    @State private var starting = true
    @State private var explainsChoice = false
    @State private var query = ""
    @FocusState private var isSearching: Bool
    @State private var last: Mission?
    /// What the skipped part of the story has closed: asked once the position is set.
    @State private var leftBehind: [Playthrough.Deadline] = []

    var body: some View {
        let play = progress.play(data)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if leftBehind.isEmpty { picker(play) } else { LeftBehindSection(data: data, deadlines: leftBehind) }
                }
                .padding(.bottom, 24)
            }
            .id(leftBehind.isEmpty)  // the second page starts at its top
            .scrollDismissesKeyboard(.interactively)
            .pageBackground()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !isSearching {
                    ActionBar {
                        if leftBehind.isEmpty { confirm(play) } else { Button("Continue") { finish() }.buttonStyle(.primary) }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { if leftBehind.isEmpty { Button("Cancel") { dismiss() } } }
                if typeSize.isAccessibilitySize && leftBehind.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { explainsChoice = true } label: { Label("How it works", systemImage: "info.circle") }
                            .alert("How it works", isPresented: $explainsChoice) {
                                Button("OK", role: .cancel) {}
                            } message: { Text(instruction) }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationBackground(.page)
        .sensoryFeedback(.selection, trigger: last?.id)
        .onAppear { chapter = progress.currentChapter }
        .onChange(of: chapter) { last = nil }
        .onChange(of: query) { last = nil }
        .alert("Backup failed", isPresented: Binding(get: { progress.backupError != nil }, set: { if !$0 { progress.clearBackupError() } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(progress.backupError ?? "") }
    }

    @ViewBuilder private func picker(_ play: Playthrough) -> some View {
        // On compact phones, leave space for the matching rows above the keyboard.
        if !isSearching { intro }
        SegmentedSwitch(title: ui("Story position"), options: [(true, ui("Playing now")), (false, ui("Last finished"))], selection: $starting)
        .padding(.horizontal, Space.margin)
        .padding(.top, 14)
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.inkSecondary)
            TextField("Mission name or number", text: $query, prompt: Text("Mission name or number").foregroundColor(.inkSecondary))
                .foregroundStyle(.ink).autocorrectionDisabled()
                .focused($isSearching)
                .submitLabel(.done)
                .onSubmit {
                    if !query.isEmpty {
                        let matches = matchingMissions
                        if matches.count == 1 { last = matches.first }
                    }
                    isSearching = false
                }
                .accessibilityIdentifier("position.search")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                    .accessibilityLabel("Clear")
            }
        }
        .frame(minHeight: 46).padding(.horizontal, 12).background(.well, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, Space.margin).padding(.top, 12)
        if query.isEmpty {
            FilterBar(options: data.chapters.map { (value: $0.number, name: $0.shortLabel, count: nil) }, selection: $chapter)
                .padding(.top, 16)
        }
        if query.isEmpty, chapter > 0, let name = data.chapter(chapter)?.name {
            Text(name)
                .headingFont(22)
                .foregroundStyle(.ink)
                .padding(.horizontal, Space.margin)
                .padding(.top, 16)
                .accessibilityAddTraits(.isHeader)
        }
        let rows = matchingMissions
        if rows.isEmpty { Text("No matching missions").padding(Space.margin).foregroundStyle(.inkSecondary) }
        ForEach(rows) { mission in
            PositionRow(mission: mission, isSelected: mission.id == last?.id, isDone: play.isDone(mission.id)) {
                last = mission
                isSearching = false
            }
        }
    }

    private var matchingMissions: [Mission] {
        let term = query.replacingOccurrences(of: "#", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        if term.isEmpty { return data.missions(in: chapter) }
        if let number = Int(term) { return data.missions.filter { $0.number == number } }
        return data.missions.filter { mission in
            mission.name.localizedStandardContains(term) || data.text.alias(mission.name)?.localizedStandardContains(term) == true
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Where are you in the story?").headingFont(typeSize.isAccessibilitySize ? 23 : 32)
                .foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            if !typeSize.isAccessibilitySize {
                Text(instruction).foregroundStyle(.inkSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Space.margin)
    }

    private var instruction: String {
        starting ? ui("Choose your current mission. Only its prerequisites are ticked. Your mission stays open in the guide.")
            : ui("Choose the last mission you finished. Only that mission and its prerequisites are ticked.")
    }

    private func finish() {
        dismiss()
        if starting, progress.active.activeMissionID == last?.id { router.open(.missionGuide) }
    }

    private func confirm(_ play: Playthrough) -> some View {
        let path = last.map { play.path(to: $0) }?.filter { !starting || $0.id != last?.id } ?? []
        let pending = path.filter { !play.isDone($0.id) }, count = pending.count
        let missions = count == 1 ? ui("1 mission") : ui("%lld missions", count)
        let unavailable = starting && last.map { play.isDone($0.id) || $0.chapter < play.chapter } == true
        let known = Set(play.leftBehind(in: 0...play.chapter).map(\.id))
        let changes = last == nil ? [] : play.projectedPosition(path, starting: starting ? last : nil)
            .leftBehind(in: 0...5).filter { !known.contains($0.id) }
        return VStack(alignment: .leading, spacing: 8) {
            if unavailable {
                Text("This playthrough is already past that mission. Use another playthrough to start there.")
                    .font(.footnote).foregroundStyle(.caution)
            } else if let last {
                Text(ui("%@ · New %lld · To review %lld", last.name, count, changes.count))
                    .font(.footnote.weight(.medium)).foregroundStyle(.inkSecondary)
            }
            Button(last == nil ? ui("Pick a mission") : starting ? ui("Start mission guide") : count == 0 ? ui("Already ticked") : ui("Tick %@", missions)) {
                let current = starting ? last : nil
                progress.undoable(starting ? ui("Mission guide started") : ui("%@ done", missions)) {
                    progress.catchUp(path, data: data, starting: current)
                }
                guard progress.backupError == nil else { return }
                leftBehind = progress.play(data).leftBehind(in: 0...progress.currentChapter).filter { !known.contains($0.id) }
                if leftBehind.isEmpty { finish() }
            }
            .buttonStyle(.primary)
            .disabled(last == nil || unavailable || (!starting && count == 0))
            .accessibilityIdentifier("position.confirm")
            .accessibilityHint(instruction)
        }
    }
}

private struct PositionRow: View {
    let mission: Mission
    let isSelected: Bool
    let isDone: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                Text("\(mission.number)").signFont(24).foregroundStyle(.inkSecondary).frame(minWidth: 32, alignment: .leading)
                Text(mission.name).font(.body.weight(.semibold)).foregroundStyle(.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isDone, !isSelected { Text("Done").font(.subheadline).foregroundStyle(.go) }
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.go : .road)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 54)
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin + 44) }
        .accessibilityLabel("Mission \(mission.number), \(mission.name)")
        .accessibilityIdentifier("position.mission.\(mission.number)")
        .accessibilityValue(isDone ? ui("Done") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
