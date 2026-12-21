import SwiftUI

/// "I'm in chapter X — what can I do right now, and what must I do before moving on?"
struct NowView: View {
    let data: GameData
    @EnvironmentObject var progress: ProgressStore

    private var chapter: Int { progress.currentChapter }
    private var chapterInfo: Chapter? { data.chapters.chapters.first { $0.number == chapter } }

    var body: some View {
        NavigationStack {
            List {
                chapterSection
                missablesSection
                openSection
                missionsSection
                decisionsSection
                trophiesSection
                laterSection
                unknownSection
            }
            .screenBackground()
            .navigationTitle("What can I do now?")
        }
    }

    @ViewBuilder private var chapterSection: some View {
        Section {
            Picker("Current chapter", selection: $progress.currentChapter) {
                ForEach(data.chapters.chapters) { ch in
                    Text(ch.label).tag(ch.number)
                }
            }
            if let pnr = chapterInfo?.pointOfNoReturn {
                InfoLine(label: "Point of no return", text: "Starting \"\(pnr)\" ends this chapter. Finish the items below first.", color: Theme.magenta)
            }
            InfoLine(label: "Note", text: chapterInfo?.note)
        }
    }

    @ViewBuilder private var missablesSection: some View {
        let missables = data.missables.missables.filter { $0.chapter == chapter }
        if !missables.isEmpty {
            Section("Missable — do it in this chapter") {
                ForEach(missables) { m in
                    NavigationLink {
                        MissableDetailView(data: data, missable: m)
                    } label: {
                        HStack(alignment: .top) {
                            CheckButton(checked: progress.isChecked(m.id)) { progress.toggle(m.id) }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.title).font(.subheadline.weight(.semibold))
                                Text("Deadline: \(m.deadline)").font(.caption).foregroundStyle(Theme.magenta)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var openSection: some View {
        let open = data.checklist.categories.filter { cat in
            guard let unlock = cat.unlockChapter, unlock <= chapter else { return false }
            return !progress.isComplete(cat)
        }
        if !open.isEmpty {
            Section("Unlocked & still open") {
                ForEach(open) { cat in
                    NavigationLink {
                        CategoryDetailView(data: data, category: cat)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            CategoryRow(category: cat, icon: data.iconURL(for: cat))
                            if let n = availableOpenItems(cat), n > 0 {
                                Text("\(n) listed entries available now")
                                    .font(.caption).foregroundStyle(Theme.cyan)
                            }
                            if let before = cat.beforeContinuing {
                                Text(before).font(.caption).foregroundStyle(Theme.magenta).lineLimit(3)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var missionsSection: some View {
        let missions = data.missions.missions.filter { $0.chapter == chapter }
        if !missions.isEmpty, let story = data.category("story") {
            Section("Story missions in this chapter") {
                ForEach(missions) { mission in
                    MissionRow(data: data, mission: mission, story: story)
                }
            }
        }
    }

    @ViewBuilder private var decisionsSection: some View {
        let decisions = data.choices.decisions.filter { $0.chapter == chapter }
        if !decisions.isEmpty {
            Section("Choices in this chapter") {
                ForEach(Array(decisions.enumerated()), id: \.offset) { _, decision in
                    DecisionCard(decision: decision)
                }
            }
        }
    }

    @ViewBuilder private var trophiesSection: some View {
        let trophies = data.trophies.trophies.filter { $0.chapter == chapter && !progress.isEarned($0, data) }
        if !trophies.isEmpty {
            Section("Trophies in this chapter") {
                ForEach(trophies) { trophy in
                    NavigationLink {
                        TrophyDetailView(trophy: trophy)
                    } label: {
                        TrophyRow(trophy: trophy)
                    }
                }
            }
        }
    }

    @ViewBuilder private var laterSection: some View {
        let later = data.checklist.categories.filter { ($0.unlockChapter ?? -1) > chapter }
        if !later.isEmpty {
            Section("Unlocks later") {
                ForEach(later) { cat in
                    LockedRow(title: cat.name, detail: "\(data.chapterName(cat.unlockChapter)) — \(cat.unlockNote)")
                }
            }
        }
    }

    @ViewBuilder private var unknownSection: some View {
        let unknown = data.checklist.categories.filter { $0.unlockChapter == nil && !progress.isComplete($0) }
        if !unknown.isEmpty {
            Section("Unlock chapter not confirmed publicly") {
                ForEach(unknown) { cat in
                    NavigationLink {
                        CategoryDetailView(data: data, category: cat)
                    } label: {
                        LockedRow(title: cat.name, detail: cat.unlockNote)
                    }
                }
            }
        }
    }

    /// Unchecked items whose chapter is known and already reached; nil if the category has no item list.
    private func availableOpenItems(_ cat: ChecklistCategory) -> Int? {
        guard let file = data.itemsByCategory[cat.id] else { return nil }
        return file.items.filter { ($0.chapter ?? 0) <= chapter && !progress.isChecked($0.id) }.count
    }
}

struct LockedRow: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: "lock.fill").font(.subheadline.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(3)
        }
    }
}

struct MissableDetailView: View {
    let data: GameData
    let missable: Missable
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(missable.title).font(.title3.bold())
                    Spacer()
                    CheckButton(checked: progress.isChecked(missable.id)) { progress.toggle(missable.id) }
                }
                InfoLine(label: "Chapter", text: missable.chapter.map { data.chapterName($0) })
                InfoLine(label: "Character", text: missable.character)
                InfoLine(label: "Deadline", text: missable.deadline, color: Theme.magenta)
                InfoLine(label: "Trigger", text: missable.trigger)
                InfoLine(label: "If missed", text: missable.consequence, color: Theme.magenta)
                InfoLine(label: "Blocks 100%", text: missable.blocks100.map { $0 ? "Yes" : "No" })
                InfoLine(label: "Trophy risk", text: missable.trophyRisk)
                InfoLine(label: "Status", text: missable.status)
                InfoLine(label: "Note", text: missable.note)
                SourceLinks(sources: missable.sources)
            }
            .card()
            .padding()
        }
        .screenBackground()
        .navigationTitle("Missable")
        .navigationBarTitleDisplayMode(.inline)
    }
}
