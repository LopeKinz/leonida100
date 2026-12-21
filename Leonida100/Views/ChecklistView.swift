import SwiftUI

struct ChecklistView: View {
    let data: GameData
    @EnvironmentObject var progress: ProgressStore
    @State private var filter = "all"
    @AppStorage("fastest100") private var fastest = false

    private let filters = [("all", "All"), ("open", "Open"), ("mandatory", "Mandatory"), ("done", "Done")]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(filters, id: \.0) { f in
                                Pill(title: f.1, selected: filter == f.0) { filter = f.0 }
                            }
                        }
                    }
                }
                .listRowBackground(Color.clear)
                if fastest {
                    Section {
                        InfoLine(label: "Fastest 100%",
                                 text: "Only what the in-game checklist needs: finished categories are hidden, and entries beyond the requirement don't count. About \(Int(progress.remainingHours(data).rounded())) h left.",
                                 color: Theme.cyan)
                    }
                }
                ForEach(data.checklist.groups) { group in
                    let cats = data.checklist.categories.filter { $0.group == group.id && matches($0) }
                    if !cats.isEmpty {
                        Section(group.name) {
                            ForEach(cats) { cat in
                                NavigationLink {
                                    CategoryDetailView(data: data, category: cat)
                                } label: {
                                    CategoryRow(category: cat, icon: data.iconURL(for: cat))
                                }
                            }
                        }
                    }
                }
            }
            .screenBackground()
            .navigationTitle("100% Checklist")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Toggle(isOn: $fastest) { Label("Fastest 100%", systemImage: "hare.fill") }
                        .toggleStyle(.button)
                }
            }
        }
    }

    private func matches(_ cat: ChecklistCategory) -> Bool {
        if fastest && progress.isComplete(cat) { return false }
        switch filter {
        case "open": return !progress.isComplete(cat)
        case "mandatory": return cat.mandatory
        case "done": return progress.isComplete(cat)
        default: return true
        }
    }
}

func formatCount(_ value: Int, _ category: ChecklistCategory) -> String {
    if category.isMoney {
        return "$\(value.formatted()) / $\(category.required.formatted())"
    }
    let total = category.total.flatMap { $0 == category.required ? nil : " (of \($0))" } ?? ""
    return "\(value)/\(category.required)\(total)"
}

struct CategoryRow: View {
    let category: ChecklistCategory
    var icon: URL? = nil
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if icon != nil { LayerIcon(url: icon, color: .clear) }
                Text(category.name).font(.subheadline.weight(.semibold))
                if category.mandatory { MandatoryBadge() }
                Spacer()
                Text("\(category.weight)%").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                ProgressBar(value: progress.fraction(category))
                Text(formatCount(progress.count(category), category))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(progress.isComplete(category) ? Theme.cyan : .secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct CategoryDetailView: View {
    let data: GameData
    let category: ChecklistCategory
    @EnvironmentObject var progress: ProgressStore
    @State private var search = ""
    @State private var onlyAvailable = false
    @State private var hideDone = false
    @AppStorage("fastest100") private var fastest = false

    private var itemFile: ItemFile? { data.itemsByCategory[category.id] }

    private var items: [Item] {
        (itemFile?.items ?? []).filter { item in
            if (hideDone || fastest) && progress.isChecked(item.id) { return false }
            if onlyAvailable, let ch = item.chapter, ch > progress.currentChapter { return false }
            guard !search.isEmpty else { return true }
            return [item.title, item.region, item.location, item.group].compactMap { $0 }
                .contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    counter
                    InfoLine(label: "Unlock", text: "\(data.chapterName(category.unlockChapter)) — \(category.unlockNote)")
                    InfoLine(label: "Trigger", text: category.trigger)
                    InfoLine(label: "Before moving on", text: category.beforeContinuing, color: Theme.magenta)
                    InfoLine(label: "How it works", text: category.howItWorks)
                    InfoLine(label: "Tools", text: category.tools)
                    InfoLine(label: "Tracking", text: category.tracking)
                    InfoLine(label: "Tip", text: category.tip)
                    InfoLine(label: "Notes", text: category.notes)
                    InfoLine(label: "List status", text: itemFile.map { file in
                        "\(file.items.count) of \(category.total ?? category.required) entries documented publicly." + (file.notes.map { " \($0)" } ?? "")
                    })
                    SourceLinks(sources: category.sources, video: category.video)
                }
                .padding(.vertical, 6)
                let mapLayers = (data.map?.layers ?? []).filter { $0.category == category.id }
                if !mapLayers.isEmpty {
                    NavigationLink {
                        MapScreen(data: data, initialLayers: Set(mapLayers.map(\.key)))
                    } label: {
                        Label("Show on map (\(mapLayers.reduce(0) { $0 + $1.count }) markers)", systemImage: "map.fill")
                            .foregroundStyle(Theme.cyan)
                    }
                }
            }
            if category.isMoney {
                Section("Fences") {
                    InfoLine(label: "How fencing works", text: data.checklist.fencingHowItWorks)
                    ForEach(data.checklist.fences) { fence in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(fence.title).font(.subheadline.weight(.semibold))
                            Text([fence.region, fence.location, fence.chapter.map { data.chapterName($0) }].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                            Text(fence.tip).font(.caption)
                        }
                    }
                }
            }
            if fastest && progress.isComplete(category) {
                Section {
                    Label("Requirement met. The remaining entries don't count towards 100%.", systemImage: "hare.fill")
                        .font(.subheadline).foregroundStyle(Theme.cyan)
                }
            } else if let itemFile, !itemFile.items.isEmpty {
                Section {
                    Toggle("Only available up to \(data.chapterName(progress.currentChapter))", isOn: $onlyAvailable)
                    if !fastest { Toggle("Hide completed", isOn: $hideDone) }
                    ForEach(items) { item in
                        ItemRow(data: data, item: item, category: category)
                    }
                } header: {
                    Text(fastest ? "Entries (\(items.count)) · \(category.required - progress.count(category)) more needed" : "Entries (\(items.count))")
                }
            }
        }
        .searchable(text: $search, prompt: "Search title or area")
        .screenBackground()
        .navigationTitle(category.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var counter: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(formatCount(progress.count(category), category))
                    .font(.title3.bold().monospacedDigit())
                Spacer()
                if category.mandatory { MandatoryBadge() }
            }
            ProgressBar(value: progress.fraction(category))
            if category.isMoney {
                HStack {
                    ForEach([-10_000, -1_000, 1_000, 10_000], id: \.self) { step in
                        Button(step > 0 ? "+\(step / 1000)k" : "\(step / 1000)k") {
                            progress.setCount(progress.count(category) + step, for: category)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            } else {
                Stepper("Counter (in-game value)", value: Binding(
                    get: { progress.count(category) },
                    set: { progress.setCount($0, for: category) }
                ))
                .font(.subheadline)
            }
        }
    }
}

struct ItemRow: View {
    let data: GameData
    let item: Item
    let category: ChecklistCategory
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            CheckButton(checked: progress.isChecked(item.id)) {
                progress.toggle(item.id, category: category)
            }
            NavigationLink {
                ItemDetailView(data: data, item: item, category: category)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(progress.isChecked(item.id))
                    if let place = [item.region, item.location].compactMap({ $0 }).first {
                        Text(place).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    if let chapter = item.chapter {
                        Text("From \(data.chapterName(chapter))")
                            .font(.caption2.bold())
                            .foregroundStyle(chapter > progress.currentChapter ? Theme.magenta : Theme.cyan)
                    }
                }
            }
        }
    }
}

struct ItemDetailView: View {
    let data: GameData
    let item: Item
    let category: ChecklistCategory
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(item.title).font(.title3.bold())
                    Spacer()
                    CheckButton(checked: progress.isChecked(item.id)) {
                        progress.toggle(item.id, category: category)
                    }
                }
                InfoLine(label: "Group", text: item.group)
                InfoLine(label: "Area", text: item.region)
                InfoLine(label: "Location", text: item.location)
                InfoLine(label: "Available from", text: item.chapter.map { data.chapterName($0) })
                InfoLine(label: "Chapter note", text: item.chapterNote)
                InfoLine(label: "Trigger / requirement", text: item.trigger)
                InfoLine(label: "Tip", text: item.tip)
                SourceLinks(sources: item.sources, video: item.video)
            }
            .card()
            .padding()
        }
        .screenBackground()
        .navigationTitle(category.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
