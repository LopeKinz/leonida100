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
                saveSection
                missablesSection
                sideQuestsSection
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

    /// GTA 6 has no mission replay and no New Game+, so a separate save is the only way back.
    @ViewBuilder private var saveSection: some View {
        if let next = data.missions.missions.first(where: { $0.chapter == chapter && !progress.isChecked($0.id) }),
           let reasons = saveReasons(next, data) {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Save before \"\(next.name)\"", systemImage: "externaldrive.fill.badge.plus")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.magenta)
                    Text("Make a manual save in a new slot first. There is no mission replay and no New Game+, and saving is blocked during missions.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(reasons, id: \.self) { Text("• \($0)").font(.caption) }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Next mission")
            }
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

    /// Side quests only show up once they can actually be started, and vanish when done or gone.
    @ViewBuilder private var sideQuestsSection: some View {
        if let optional = data.category("optional") {
            let quests = (data.itemsByCategory["optional"]?.items ?? []).filter { !progress.isChecked($0.id) && progress.isAvailable($0, data) }
            if !quests.isEmpty {
                Section("Side quests you can do now (\(quests.count))") {
                    ForEach(quests) { quest in
                        HStack(alignment: .top, spacing: 10) {
                            CheckButton(checked: false) { progress.toggle(quest.id, category: optional) }
                            NavigationLink {
                                ItemDetailView(data: data, item: quest, category: optional)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(quest.title).font(.subheadline.weight(.semibold))
                                    if let place = [quest.group, quest.region].compactMap({ $0 }).first {
                                        Text(place).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    if let until = quest.availableUntil.flatMap(data.mission) {
                                        Text("Gone once you start \"\(until.name)\"").font(.caption2.bold()).foregroundStyle(Theme.magenta)
                                    }
                                }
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

/// Why a backup save before this mission is worth it, or nil if nothing is lost by starting it.
func saveReasons(_ mission: Mission, _ data: GameData) -> [String]? {
    var reasons = mission.missables ?? []
    if data.chapters.chapters.contains(where: { $0.number == mission.chapter && $0.pointOfNoReturn == mission.name }),
       !reasons.contains(where: { $0.contains("POINT OF NO RETURN") }) {
        reasons.insert("Point of no return: starting it ends the chapter.", at: 0)
    }
    return reasons.isEmpty ? nil : reasons
}

extension ProgressStore {
    /// Unlocked (by its mission, else by chapter) and not yet gone. Unknown chapter = not shown.
    func isAvailable(_ item: Item, _ data: GameData) -> Bool {
        if let until = item.availableUntil.flatMap(data.mission),
           isChecked(until.id) || until.chapter < currentChapter { return false }
        if let mission = item.unlockedBy.flatMap(data.mission) {
            return isChecked(mission.id) || mission.chapter < currentChapter
        }
        guard let chapter = item.chapter else { return false }
        return chapter <= currentChapter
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
                if let spot = missable.location, data.map != nil {
                    NavigationLink {
                        MapScreen(data: data, initialLayers: [], pins: [MapPin(spot: spot, symbol: "exclamationmark")], onlyItems: [])
                    } label: {
                        Label("Show on map: \(spot.label)", systemImage: "map.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.cyan)
                    }
                }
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

struct ChapterRecap: Identifiable {
    let chapter: Int
    let next: Int?
    var id: Int { chapter }
}

/// Shown when a chapter's last mission is ticked: what was done, and what is easy to forget.
struct ChapterRecapView: View {
    let data: GameData
    let recap: ChapterRecap
    @EnvironmentObject var progress: ProgressStore
    @Environment(\.dismiss) private var dismiss

    private var missions: [Mission] { data.missions.missions.filter { $0.chapter == recap.chapter } }
    private var trophies: [Trophy] { data.trophies.trophies.filter { $0.chapter == recap.chapter } }
    private var missables: [Missable] { data.missables.missables.filter { $0.chapter == recap.chapter } }
    private var warnings: [ChecklistCategory] {
        data.checklist.categories.filter { cat in
            (cat.unlockChapter ?? 99) <= recap.chapter && cat.beforeContinuing != nil && !progress.isComplete(cat)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(Theme.cyan)
                        Text("\(data.chapterName(recap.chapter)) complete").font(.title3.bold())
                        Text("All \(missions.count) story missions done")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let next = recap.next {
                            Text("\"Now\" switched to \(data.chapterName(next)).")
                                .font(.caption).foregroundStyle(Theme.cyan)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                let earned = trophies.filter { progress.isEarned($0, data) }
                if !earned.isEmpty {
                    Section("Trophies unlocked") {
                        ForEach(earned) { t in
                            Label(t.name, systemImage: "trophy.fill").foregroundStyle(gradeColor(t.grade))
                        }
                    }
                }
                let open = trophies.filter { !progress.isEarned($0, data) }
                if !missables.isEmpty || !open.isEmpty {
                    Section {
                        ForEach(missables) { m in
                            HStack {
                                CheckButton(checked: progress.isChecked(m.id)) { progress.toggle(m.id) }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.title).font(.subheadline.weight(.semibold))
                                    Text("If missed: \(m.consequence)").font(.caption).foregroundStyle(Theme.magenta).lineLimit(2)
                                }
                            }
                        }
                        ForEach(open) { t in
                            HStack {
                                TrophyCheck(trophy: t, data: data)
                                TrophyRow(trophy: t)
                            }
                        }
                    } header: {
                        Text("Did you also do this?")
                    } footer: {
                        Text("Tick what you did. Missables are gone once the chapter is over.")
                    }
                }
                if !warnings.isEmpty {
                    Section("Before you continue") {
                        ForEach(warnings) { cat in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cat.name).font(.subheadline.weight(.semibold))
                                Text(cat.beforeContinuing ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .screenBackground()
            .navigationTitle("Chapter recap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(recap.next == nil ? "Done" : "Continue") { dismiss() }
                }
                if recap.next != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Stay in this chapter") {
                            progress.currentChapter = recap.chapter
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}
