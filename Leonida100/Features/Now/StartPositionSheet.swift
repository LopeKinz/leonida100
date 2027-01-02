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
    @State private var partNumber: Int?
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
        .onChange(of: last?.id) { partNumber = nil }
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
            let continuation = starting && play.isDone(mission.id) ? PositionPlan.followUp(mission, in: play) : nil
            PositionRow(mission: mission, isSelected: mission.id == last?.id, isDone: play.isDone(mission.id),
                        nextPart: continuation.flatMap { play.stage(for: $0.id)?.number }) {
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
            if !typeSize.isAccessibilitySize && last == nil {
                Text(instruction).foregroundStyle(.inkSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Space.margin)
    }

    private var instruction: String {
        starting ? ui("Choose your mission and current part. Only the required earlier missions are ticked.")
            : ui("Choose the last mission you finished. Only that mission and its prerequisites are ticked.")
    }

    private func finish() {
        dismiss()
        if starting, let id = progress.active.activeMissionID, let last, id == last.id || id == last.continuation {
            router.open(.missionGuide)
        }
    }

    private func confirm(_ play: Playthrough) -> some View {
        let plan = PositionPlan(last, in: play, starting: starting, choice: partNumber)
        let count = plan.preview.storyDone - play.storyDone
        let missions = count == 1 ? ui("1 mission") : ui("%lld missions", count)
        let unavailable = starting && last != nil && plan.preview.profile.activeMissionID != (plan.quest?.id ?? last?.id)
        let known = last == nil ? Set<String>() : Set(play.leftBehind(in: 0...play.chapter).map(\.id))
        let changes = last == nil ? [] : plan.preview
            .leftBehind(in: 0...plan.preview.chapter).filter { !known.contains($0.id) }
        return VStack(alignment: .leading, spacing: 6) {
            if let selected = plan.selected, plan.parts.count > 1 {
                SegmentedSwitch(title: ui("Current part"), options: plan.parts.map { ($0.number, $0.label) },
                                selection: Binding(get: { selected.number }, set: { partNumber = $0 }))
                    .accessibilityIdentifier("position.parts")
            }
            if unavailable {
                Text("This playthrough is already past that mission. Use another playthrough to start there.")
                    .font(.footnote).foregroundStyle(.caution)
            } else if let last {
                let part = plan.parts.count == 1 ? plan.selected?.label : nil
                let name = [last.name, part].compactMap { $0 }.joined(separator: " · ")
                Text(ui("%@ · New %lld · To review %lld", name, count, changes.count))
                    .font(.footnote.weight(.medium)).foregroundStyle(.inkSecondary)
            }
            Button(last == nil ? ui("Pick a mission") : starting ? ui("Start mission guide") : count == 0 ? ui("Already ticked") : ui("Tick %@", missions)) {
                progress.undoable(starting ? ui("Mission guide started") : ui("%@ done", missions)) {
                    progress.catchUp(plan.path, data: data, starting: plan.current,
                                     part: plan.selected?.save, startingQuest: plan.quest)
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

/// Display numbers continue across an optional job. Bookmarks always use the local index of their owner.
private struct PositionPlan {
    struct Part {
        let number: Int
        let save: MissionStageSave
        let quest: Item?
        let isCurrent: Bool

        var label: String { quest == nil ? ui("Part %lld", number) : ui("Part %lld · optional", number) }
    }

    let parts: [Part]
    let selected: Part?
    let path: [Mission]
    let current: Mission?
    var quest: Item? { selected?.quest }
    let preview: Playthrough

    static func followUp(_ mission: Mission, in play: Playthrough) -> Item? {
        guard let job = mission.continuation.flatMap(play.data.item), play.outcome(job) == .open else { return nil }
        return job
    }

    init(_ mission: Mission?, in play: Playthrough, starting: Bool, choice: Int?) {
        var options: [Part] = []
        func append(_ stage: MissionStage?, quest: Item? = nil) {
            guard let stage else { return }
            for index in stage.parts.indices {
                options.append(Part(number: stage.offset + index + 1, save: stage.bookmark(at: index, pause: nil),
                                    quest: quest, isCurrent: index == stage.index))
            }
        }
        if starting, let mission {
            if !play.hasPassed(mission) { append(play.stage(for: mission.id)) }
            if let quest = Self.followUp(mission, in: play) { append(play.stage(for: quest.id), quest: quest) }
        }
        parts = options
        selected = options.first { $0.number == choice } ?? options.first { $0.isCurrent }
        current = starting && selected?.quest == nil ? mission : nil
        if let current {
            path = play.pathToStart(current, partIndex: selected?.save.index)
        } else if let mission {
            // An optional part proves completion of the story visit, but never of the side job.
            path = play.path(to: mission)
        } else {
            path = []
        }
        preview = play.projectedPosition(path, starting: current, part: selected?.save, startingQuest: selected?.quest)
    }
}

private struct PositionRow: View {
    let mission: Mission
    let isSelected: Bool
    let isDone: Bool
    let nextPart: Int?
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                Text("\(mission.number)").signFont(24).foregroundStyle(.inkSecondary).frame(minWidth: 32, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mission.name).font(.body.weight(.semibold)).foregroundStyle(.ink).multilineTextAlignment(.leading)
                    if let nextPart, !isSelected {
                        Text(ui("Part %lld · optional", nextPart)).font(.footnote.weight(.medium)).foregroundStyle(.go)
                    }
                }
                Spacer(minLength: 0)
                if isDone, !isSelected, nextPart == nil { Text("Done").font(.subheadline).foregroundStyle(.go) }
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
        .accessibilityValue(isSelected ? "" : (nextPart.map { ui("Part %lld · optional", $0) } ?? (isDone ? ui("Done") : "")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
