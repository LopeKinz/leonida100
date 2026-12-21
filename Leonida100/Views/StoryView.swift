import SwiftUI

struct StoryView: View {
    let data: GameData
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Section", selection: $tab) {
                        Text("Missions").tag(0)
                        Text("Choices").tag(1)
                        Text("Endings").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Color.clear)
                switch tab {
                case 0: MissionsList(data: data)
                case 1: ChoicesList(data: data)
                default: EndingsList(data: data)
                }
            }
            .screenBackground()
            .navigationTitle("Story")
        }
    }
}

struct MissionsList: View {
    let data: GameData

    var body: some View {
        if let story = data.category("story") {
            ForEach(data.chapters.chapters) { chapter in
                Section(chapter.label) {
                    ForEach(data.missions.missions.filter { $0.chapter == chapter.number }) { mission in
                        MissionRow(data: data, mission: mission, story: story)
                    }
                }
            }
            Section {
                Text(data.missions.countNote).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct MissionRow: View {
    let data: GameData
    let mission: Mission
    let story: ChecklistCategory
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            CheckButton(checked: progress.isChecked(mission.id)) {
                progress.toggle(mission.id, category: story)
            }
            NavigationLink {
                MissionDetailView(data: data, mission: mission, story: story)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(mission.number). \(mission.name)")
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(progress.isChecked(mission.id))
                    Text("\(mission.character) · \(mission.region)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if saveReasons(mission, data) != nil && !progress.isChecked(mission.id) {
                        Label("Save before starting", systemImage: "externaldrive.fill.badge.plus")
                            .font(.caption2.bold()).foregroundStyle(Theme.magenta)
                    }
                }
            }
        }
    }
}

struct MissionDetailView: View {
    let data: GameData
    let mission: Mission
    let story: ChecklistCategory
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("\(mission.number). \(mission.name)").font(.title3.bold())
                    Spacer()
                    CheckButton(checked: progress.isChecked(mission.id)) {
                        progress.toggle(mission.id, category: story)
                    }
                }
                InfoLine(label: "Chapter", text: data.chapterName(mission.chapter))
                InfoLine(label: "What you do", text: mission.description)
                InfoLine(label: "Character", text: mission.character)
                InfoLine(label: "Location", text: mission.region)
                mapLink
                InfoLine(label: "Mission giver", text: mission.giver)
                InfoLine(label: "How it starts", text: mission.trigger)
                InfoLine(label: "Unlocks", text: mission.unlocks?.joined(separator: "\n"))
                InfoLine(label: "Missable", text: mission.missables?.joined(separator: "\n"), color: Theme.magenta)
                InfoLine(label: "Unlocked after this mission", text: unlockedSummary)
                InfoLine(label: "Side quests gone once this starts", text: closedSideQuests, color: Theme.magenta)
                ForEach(Array(data.choices.decisions.filter { $0.mission == mission.name }.enumerated()), id: \.offset) { _, decision in
                    DecisionCard(decision: decision)
                }
                SourceLinks(sources: mission.sources)
            }
            .card()
            .padding()
        }
        .screenBackground()
        .navigationTitle("Mission")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var unlocked: [Item] { data.itemsUnlocked(by: mission) }

    private var closedSideQuests: String? {
        let gone = (data.itemsByCategory["optional"]?.items ?? []).filter { $0.availableUntil == mission.id && !progress.isChecked($0.id) }
        return gone.isEmpty ? nil : gone.map(\.title).joined(separator: "\n")
    }

    private var unlockedSummary: String? {
        let byCategory = Dictionary(grouping: unlocked) { item in
            data.checklist.categories.first { data.itemsByCategory[$0.id]?.items.contains { $0.id == item.id } ?? false }?.name ?? "Other"
        }
        guard !byCategory.isEmpty else { return nil }
        return byCategory.map { "\($0.value.count) × \($0.key)" }.sorted().joined(separator: "\n")
    }

    /// Mission start plus the collectibles it unlocks that have map markers.
    @ViewBuilder private var mapLink: some View {
        let items = Set(unlocked.map(\.id))
        let layers = data.layers(showing: items)
        if data.map != nil, mission.location != nil || !layers.isEmpty {
            NavigationLink {
                MapScreen(data: data, initialLayers: layers,
                          pins: mission.location.map { [MapPin(spot: $0)] } ?? [], onlyItems: items)
            } label: {
                Label(layers.isEmpty ? "Show on map" : "Show on map with unlocked collectibles", systemImage: "map.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.cyan)
            }
        }
    }
}

struct DecisionCard: View {
    let decision: Decision

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(decision.mission, systemImage: "arrow.triangle.branch")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.magenta)
            ForEach(Array(decision.options.enumerated()), id: \.offset) { _, option in
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.choice).font(.subheadline.weight(.semibold))
                    Text("Now: \(option.immediate)").font(.caption)
                    Text("Later: \(option.longTerm)").font(.caption).foregroundStyle(Theme.cyan)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct ChoicesList: View {
    let data: GameData

    var body: some View {
        Section("Flowcharts") {
            ForEach(data.choices.flowcharts, id: \.chapter) { chart in
                NavigationLink(data.chapterName(chart.chapter)) {
                    FlowchartView(chart: chart, title: data.chapterName(chart.chapter))
                }
            }
        }
        Section("Systems") {
            ForEach(data.choices.systems, id: \.name) { system in
                VStack(alignment: .leading, spacing: 6) {
                    Text(system.name).font(.subheadline.weight(.bold))
                    InfoLine(label: "Changes with", text: system.howItChanges)
                    InfoLine(label: "Effects", text: system.effects)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Relationship levels").font(.subheadline.weight(.bold))
                ForEach(data.choices.relationshipLevels, id: \.level) { level in
                    Text("\(level.level). \(level.name)" + (level.note.map { " — \($0)" } ?? ""))
                        .font(.caption)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Criminal profiles").font(.subheadline.weight(.bold))
                Text(data.choices.criminalProfiles.joined(separator: " → ")).font(.caption)
                Text(data.choices.profileNote).font(.caption).foregroundStyle(.secondary)
            }
        }
        ForEach(data.chapters.chapters) { chapter in
            let decisions = data.choices.decisions.filter { $0.chapter == chapter.number }
            if !decisions.isEmpty {
                Section("Choices — \(chapter.label)") {
                    ForEach(Array(decisions.enumerated()), id: \.offset) { _, decision in
                        DecisionCard(decision: decision)
                    }
                }
            }
        }
    }
}

struct EndingsList: View {
    let data: GameData

    var body: some View {
        let best = data.choices.bestEnding
        Section("Best ending — recommended path") {
            InfoLine(label: "Jason", text: best.jason)
            InfoLine(label: "Lucia", text: best.lucia)
            InfoLine(label: "Relationship", text: best.relationship)
            InfoLine(label: "Méndez", text: best.mendez)
            InfoLine(label: "Bridge", text: best.bridge)
            InfoLine(label: "Savings", text: "$\(best.savings.formatted()) by \(best.deadline)")
            InfoLine(label: "Note", text: best.note)
            SourceLinks(sources: best.sources)
        }
        Section("All endings") {
            ForEach(data.choices.endings, id: \.name) { ending in
                VStack(alignment: .leading, spacing: 6) {
                    Text(ending.name).font(.subheadline.weight(.bold))
                    InfoLine(label: "Requirements", text: ending.requirements)
                    InfoLine(label: "Trophies", text: ending.trophies)
                }
            }
            Text(data.choices.endingsNote).font(.caption).foregroundStyle(.secondary)
        }
    }
}
