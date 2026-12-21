import SwiftUI

/// One search box over everything: categories, missions, checklist entries, trophies,
/// missables and map markers.
struct SearchView: View {
    let data: GameData
    @State private var query = ""

    private let limit = 30

    private func matches(_ fields: String?...) -> Bool {
        fields.contains { $0?.localizedCaseInsensitiveContains(query) == true }
    }

    var body: some View {
        List {
            if query.count < 2 {
                Text("Type at least two letters: a mission, collectible, area, trophy or map marker.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                categories
                missions
                items
                trophies
                missables
                markers
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search everything")
        .screenBackground()
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var categories: some View {
        let hits = data.checklist.categories.filter { matches($0.name) }
        if !hits.isEmpty {
            Section("Checklist categories") {
                ForEach(hits) { cat in
                    NavigationLink { CategoryDetailView(data: data, category: cat) } label: { CategoryRow(category: cat, icon: data.iconURL(for: cat)) }
                }
            }
        }
    }

    @ViewBuilder private var missions: some View {
        let hits = data.missions.missions.filter { matches($0.name, $0.region, $0.giver) }.prefix(limit)
        if !hits.isEmpty, let story = data.category("story") {
            Section("Missions") {
                ForEach(Array(hits)) { mission in
                    NavigationLink {
                        MissionDetailView(data: data, mission: mission, story: story)
                    } label: {
                        ResultRow(title: "\(mission.number). \(mission.name)", detail: "\(data.chapterName(mission.chapter)) · \(mission.region)")
                    }
                }
            }
        }
    }

    @ViewBuilder private var items: some View {
        let hits = data.checklist.categories.flatMap { cat in
            (data.itemsByCategory[cat.id]?.items ?? []).filter { matches($0.title, $0.region, $0.location) }.map { (cat, $0) }
        }.prefix(limit)
        if !hits.isEmpty {
            Section("Checklist entries") {
                ForEach(Array(hits), id: \.1.id) { hit in
                    NavigationLink {
                        ItemDetailView(data: data, item: hit.1, category: hit.0)
                    } label: {
                        ResultRow(title: hit.1.title, detail: [hit.0.name, hit.1.region].compactMap { $0 }.joined(separator: " · "))
                    }
                }
            }
        }
    }

    @ViewBuilder private var trophies: some View {
        let hits = data.trophies.trophies.filter { matches($0.name, $0.description) }.prefix(limit)
        if !hits.isEmpty {
            Section("Trophies") {
                ForEach(Array(hits)) { trophy in
                    NavigationLink { TrophyDetailView(trophy: trophy) } label: { TrophyRow(trophy: trophy) }
                }
            }
        }
    }

    @ViewBuilder private var missables: some View {
        let hits = data.missables.missables.filter { matches($0.title, $0.consequence) }
        if !hits.isEmpty {
            Section("Missables") {
                ForEach(hits) { m in
                    NavigationLink {
                        MissableDetailView(data: data, missable: m)
                    } label: {
                        ResultRow(title: m.title, detail: "Deadline: \(m.deadline)")
                    }
                }
            }
        }
    }

    @ViewBuilder private var markers: some View {
        let hits = (data.map?.layers ?? []).filter { $0.group != "wildlife" }.flatMap { layer in
            (data.mapPoints[layer.key] ?? []).filter { matches($0.title, $0.desc) }.map { (layer, $0) }
        }.prefix(limit)
        if !hits.isEmpty {
            Section("Map markers") {
                ForEach(Array(hits.enumerated()), id: \.offset) { _, hit in
                    NavigationLink {
                        MapScreen(data: data, initialLayers: [hit.0.key], focus: hit.1)
                    } label: {
                        ResultRow(title: hit.1.title ?? hit.0.name, detail: "\(hit.0.groupName) · \(hit.0.name)", icon: "mappin.circle.fill")
                    }
                }
            }
        }
    }
}

private struct ResultRow: View {
    let title: String
    let detail: String
    var icon: String? = nil

    var body: some View {
        HStack {
            if let icon { Image(systemName: icon).foregroundStyle(Theme.cyan) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}
