import SwiftUI

struct TrophiesView: View {
    let data: GameData
    @EnvironmentObject var progress: ProgressStore
    @State private var filter = "all"
    @State private var search = ""

    private let filters = [("all", "All"), ("open", "Open"), ("missable", "Missable"), ("100", "Comes with 100%"), ("hidden", "Hidden")]

    private var trophies: [Trophy] {
        data.trophies.trophies.filter { t in
            let keep: Bool
            switch filter {
            case "open": keep = !progress.isEarned(t, data)
            case "missable": keep = t.missable == true
            case "100": keep = t.comesWith100 == true
            case "hidden": keep = t.hidden
            default: keep = true
            }
            return keep && (search.isEmpty || t.name.localizedCaseInsensitiveContains(search)
                            || t.description.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        let earned = data.trophies.trophies.filter { progress.isEarned($0, data) }.count
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(earned)/\(data.trophies.trophies.count) earned").font(.headline)
                        ProgressBar(value: Double(earned) / Double(max(data.trophies.trophies.count, 1)))
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(filters, id: \.0) { f in
                                Pill(title: f.1, selected: filter == f.0) { filter = f.0 }
                            }
                        }
                    }
                }
                Section("Roadmap") {
                    ForEach(Array(data.trophies.roadmap.enumerated()), id: \.offset) { _, step in
                        Text(step).font(.caption)
                    }
                    Text(data.trophies.notes).font(.caption).foregroundStyle(.secondary)
                }
                Section("Trophies (\(trophies.count))") {
                    ForEach(trophies) { trophy in
                        HStack(alignment: .top, spacing: 10) {
                            TrophyCheck(trophy: trophy, data: data)
                            NavigationLink {
                                TrophyDetailView(trophy: trophy)
                            } label: {
                                TrophyRow(trophy: trophy)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "Search trophies")
            .screenBackground()
            .navigationTitle("Trophies")
    }
}

func gradeColor(_ grade: String) -> Color {
    switch grade {
    case "Platinum": return Theme.cyan
    case "Gold": return .yellow
    case "Silver": return Color(white: 0.8)
    default: return .orange
    }
}

struct TrophyRow: View {
    let trophy: Trophy

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Image(systemName: "trophy.fill").foregroundStyle(gradeColor(trophy.grade))
                Text(trophy.name).font(.subheadline.weight(.semibold))
            }
            Text(trophy.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            HStack(spacing: 8) {
                Text("\(trophy.grade) · \(trophy.gamerscore)G").font(.caption2)
                if trophy.hidden { Text("Hidden").font(.caption2.bold()).foregroundStyle(.secondary) }
                if trophy.missable == true { Text("Missable").font(.caption2.bold()).foregroundStyle(Theme.magenta) }
            }
        }
    }
}

struct TrophyDetailView: View {
    let trophy: Trophy
    @EnvironmentObject var progress: ProgressStore
    @EnvironmentObject var dataStore: DataStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: "trophy.fill").font(.title2).foregroundStyle(gradeColor(trophy.grade))
                    Text(trophy.name).font(.title3.bold())
                    Spacer()
                    TrophyCheck(trophy: trophy, data: dataStore.data)
                }
                Text("\(trophy.grade) · \(trophy.gamerscore)G" + (trophy.hidden ? " · Hidden" : ""))
                    .font(.caption).foregroundStyle(.secondary)
                InfoLine(label: "Earned automatically", text: dataStore.data.flatMap { progress.autoReason(trophy, $0) })
                InfoLine(label: "Description", text: trophy.description)
                InfoLine(label: "How to get it", text: trophy.howToGet)
                InfoLine(label: "Chapter", text: trophy.chapter.map { dataStore.data?.chapterName($0) ?? "Ch. \($0)" })
                InfoLine(label: "When", text: trophy.chapterNote)
                InfoLine(label: "Missable", text: trophy.missableReason, color: Theme.magenta)
                InfoLine(label: "Tips", text: trophy.tips)
                InfoLine(label: "Comes with 100%", text: trophy.comesWith100 == true ? "Yes — unlocks naturally on the way to A Long Road." : nil)
                SourceLinks(sources: trophy.sources)
            }
            .glassCard()
            .padding()
        }
        .screenBackground()
        .navigationTitle("Trophy")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Manual tick, or a sealed tick when the trophy follows from ticked missions/counters.
struct TrophyCheck: View {
    let trophy: Trophy
    let data: GameData?
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        if let data, progress.autoReason(trophy, data) != nil {
            Image(systemName: "checkmark.seal.fill")
                .font(.title2)
                .foregroundStyle(Theme.cyan)
                .accessibilityLabel("Earned automatically")
        } else {
            CheckButton(checked: progress.isChecked(trophy.id)) { progress.toggle(trophy.id) }
        }
    }
}

extension ProgressStore {
    /// Why a trophy is earned without a manual tick, or nil. Derived, never stored, so
    /// unticking the mission un-earns the trophy again.
    func autoReason(_ trophy: Trophy, _ data: GameData) -> String? {
        let complete = overall(data) >= 99.999
        if complete && trophy.comesWith100 == true { return "100% completion" }
        guard let rule = trophy.autoEarn else { return nil }
        if let ids = rule.missions, !ids.isEmpty, ids.allSatisfy({ isChecked($0) }) {
            let names = ids.compactMap { id in data.missions.missions.first { $0.id == id }?.name }
            return "Mission done: " + names.joined(separator: ", ")
        }
        if let id = rule.category, let need = rule.count, let cat = data.category(id), count(cat) >= need {
            return "\(cat.name): \(count(cat))/\(need)"
        }
        if rule.rule == "100%" && complete { return "100% completion" }
        if rule.rule == "platinum",
           data.trophies.trophies.allSatisfy({ $0.id == trophy.id || isEarned($0, data) }) {
            return "All other trophies earned"
        }
        return nil
    }

    func isEarned(_ trophy: Trophy, _ data: GameData) -> Bool {
        isChecked(trophy.id) || autoReason(trophy, data) != nil
    }
}
