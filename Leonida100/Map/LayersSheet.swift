import SwiftUI

/// Chooses the player's own layers: the ones that count for 100% first, everything else in groups.
struct LayersSheet: View {
    let data: GameData
    let model: MapModel
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    /// Found markers per layer; only for layers whose markers can be ticked.
    @State private var found: [String: Int] = [:]
    /// Species as the checklist calls them; the map's own names are raw ("Snake easterndiamondbackrattle").
    @State private var species: [String: String] = [:]

    private struct Group: Identifiable {
        let name: String
        let layers: [MapLayerInfo]
        var id: String { name }
    }

    private var all: [MapLayerInfo] { data.map?.layers ?? [] }

    /// Ordinary vehicles and animals come last: long lists for special searches.
    private var groups: [Group] {
        let rest: [MapLayerInfo] = all.filter { $0.category == nil || $0.isWildlife }
        // One by one and with their types, because Xcode gives up on a sum of all three.
        let other: [MapLayerInfo] = rest.filter { !$0.isVehicleSpawn && !$0.isWildlife }
        let vehicles: [MapLayerInfo] = rest.filter { $0.isVehicleSpawn }
        let animals: [MapLayerInfo] = rest.filter { $0.isWildlife }.sorted { name($0) < name($1) }
        let ordered: [MapLayerInfo] = other + vehicles + animals
        var names: [String] = [], members: [String: [MapLayerInfo]] = [:]
        for layer in ordered {
            if members[layer.groupName] == nil { names.append(layer.groupName) }
            members[layer.groupName, default: []].append(layer)
        }
        return names.map { Group(name: $0, layers: members[$0] ?? []) }
    }

    var body: some View {
        let shown = model.layers(data), search = search.trimmingCharacters(in: .whitespaces)
        NavigationStack {
            List {
                if search.isEmpty {
                    let checklist = all.filter { $0.category != nil && !$0.isWildlife }
                    Section {
                        allToggle(checklist, of: ui("Counts for 100%"), shown: shown)
                        ForEach(checklist) { row($0, shown: shown) }
                    } header: { header(ui("Counts for 100%")) }
                    Section {
                        ForEach(groups) { group in
                            DisclosureGroup {
                                allToggle(group.layers, of: group.name, shown: shown)
                                ForEach(group.layers) { row($0, shown: shown) }
                            } label: { groupLabel(group, shown: shown) }
                            .listRowBackground(Color.page)
                        }
                    } header: { header(ui("More layers")) }
                } else {
                    let hits = all.filter { name($0).localizedCaseInsensitiveContains(search) || $0.groupName.localizedCaseInsensitiveContains(search) }
                    ForEach(hits) { row($0, shown: shown) }
                    if hits.isEmpty {
                        EmptyHint(title: ui("No layer found"), text: ui("Try a shorter word, or the name of a group such as Boats."), symbol: "magnifyingglass")
                            .listRowBackground(Color.page)
                            .listRowSeparator(.hidden)
                    }
                }
            }
            .listStyle(.plain)
            .listRowSeparatorTint(.hairline)
            .pageBackground()
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search layers")
            .navigationTitle("Map layers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") { model.setLayers(nil) }.disabled(model.ownLayers == nil)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } }
            }
        }
        .tint(.go)
        .presentationDetents([.medium, .large])
        .presentationBackground(.page)
        .task {
            for item in data.items(in: "animals") { for key in item.layers ?? [] { species[key] = item.title } }
            let data = data, checked = progress.active.checked
            found = await Task.detached {
                data.points.compactMapValues { points in
                    points.contains { $0.id != nil } ? points.filter { data.isFound($0, checked: checked) }.count : nil
                }
            }.value
        }
    }

    private func name(_ layer: MapLayerInfo) -> String { species[layer.key] ?? layer.name }

    private func header(_ title: String) -> some View {
        Text(title).headingFont(22).foregroundStyle(.ink).textCase(nil).padding(.vertical, 4)
    }

    private func groupLabel(_ group: Group, shown: Set<String>) -> some View {
        let on = group.layers.filter { shown.contains($0.key) }.count
        return VStack(alignment: .leading, spacing: 2) {
            Text(group.name).font(.body.weight(.semibold)).foregroundStyle(.ink)
            Text(on == 0 ? ui("%lld hidden", group.layers.count) : ui("%lld of %lld shown", on, group.layers.count)).font(.subheadline).foregroundStyle(on == 0 ? .inkTertiary : .inkSecondary)
        }
        .frame(minHeight: 48)
    }

    private func allToggle(_ layers: [MapLayerInfo], of group: String, shown: Set<String>) -> some View {
        let keys = Set(layers.map(\.key))
        return Toggle(isOn: Binding(get: { keys.isSubset(of: shown) }, set: { model.setLayers($0 ? shown.union(keys) : shown.subtracting(keys)) })) {
            Text("Show all").font(.body).foregroundStyle(.inkSecondary)
        }
        .accessibilityLabel("Show all, \(group)")
        .frame(minHeight: 44)
        .listRowBackground(Color.page)
    }

    private func row(_ layer: MapLayerInfo, shown: Set<String>) -> some View {
        Toggle(isOn: Binding(get: { shown.contains(layer.key) }, set: { model.setLayers($0 ? shown.union([layer.key]) : shown.subtracting([layer.key])) })) {
            HStack(spacing: 12) {
                if layer.icon == nil {
                    Circle().fill(layer.dotColor).frame(width: 12, height: 12).frame(width: 36).accessibilityHidden(true)
                } else {
                    SymbolDisc(url: data.iconURL(layer), fallback: "mappin", size: 36)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(name(layer)).font(.body).foregroundStyle(.ink)
                    Text(count(layer)).font(.subheadline).foregroundStyle(.inkTertiary).monospacedDigit()
                }
            }
        }
        .frame(minHeight: 48)
        .listRowBackground(Color.page)
    }

    private func count(_ layer: MapLayerInfo) -> String {
        if let found = found[layer.key] { return ui("%lld of %lld found", found, layer.count) }
        let count = layer.count.formatted(.number.locale(AppLanguage.current.locale))
        return layer.isWildlife ? ui("%lld %@", count, layer.count == 1 ? ui("spot") : ui("spots")) : count
    }
}
