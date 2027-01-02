import SwiftUI

/// Chooses the player's own layers: the ones that count for 100% first, everything else in groups.
struct LayersSheet: View {
    let data: GameData
    let model: MapModel
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    // Changes are applied together. Looking for a layer must not close a trip or guide.
    private let defaults: Set<String>
    @State private var selection: Set<String>?
    @State private var usedPreset = false
    @State private var hideFound: Bool
    @State private var isDay: Bool

    init(data: GameData, model: MapModel) {
        self.data = data
        self.model = model
        defaults = data.map?.defaultLayers ?? []
        _selection = State(initialValue: model.ownLayers)
        _hideFound = State(initialValue: model.hideFound)
        _isDay = State(initialValue: model.isDay)
    }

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

    private var checklist: [MapLayerInfo] { all.filter { $0.category != nil && !$0.isWildlife } }
    private var shown: Set<String> { selection ?? defaults }

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            List {
                if query.isEmpty {
                    Section {
                        Toggle("Hide found", isOn: $hideFound).frame(minHeight: 44)
                        Toggle("Day map", isOn: $isDay).frame(minHeight: 44)
                    }
                    .listRowBackground(Color.page)
                    Section {
                        presets
                            .listRowBackground(Color.page)
                            .listRowSeparator(.hidden)
                    } header: { header(ui("Show only")) }
                    Section {
                        let needed = Group(name: ui("Counts for 100%"), layers: checklist)
                        disclosure(needed)
                        ForEach(groups) { group in disclosure(group) }
                    } header: { header(ui("Layers · %lld selected", shown.count)) }
                } else {
                    let hits = all.filter { matches($0, query: query) }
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
            .navigationTitle("Map filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        model.hideFound = hideFound
                        model.isDay = isDay
                        if usedPreset || selection != model.ownLayers {
                            // A preset means only those layers, even over a mission or a search result.
                            if usedPreset { model.leaveFocus() }
                            model.setLayers(selection)
                            if let key = model.selection?.layer?.key, !shown.contains(key) { model.selection = nil }
                        }
                        dismiss()
                    }
                    .accessibilityIdentifier("layers.apply")
                }
            }
        }
        .tint(.go)
        .presentationDetents([.large])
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

    private var presets: some View {
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 8)], spacing: 8) {
                if let safes = data.layer(MapLayerInfo.safes) {
                    preset(safes.name, keys: [safes.key]).accessibilityIdentifier("layers.safes")
                }
                if let doors = data.layer("keypad_doors") {
                    preset(doors.name, keys: [doors.key]).accessibilityIdentifier("layers.doors")
                }
                let eggs = Set(all.filter { $0.group == "easter_eggs" }.map(\.key))
                if !eggs.isEmpty { preset(ui("Easter eggs"), keys: eggs) }
                preset(ui("100% only"), keys: Set(checklist.map(\.key)))
            }
            HStack(spacing: 12) {
                Button("Hide all") { selectPreset([]) }
                    .frame(minHeight: 44)
                Spacer(minLength: 0)
                Button("Default layers") { selectPreset(nil) }
                    .frame(minHeight: 44)
            }
            .foregroundStyle(.go)
            .font(.subheadline.weight(.semibold))
            if model.isTripMap, usedPreset || selection != model.ownLayers {
                Text("Changing layers returns to the map. Your saved trip stays available.")
                    .font(.footnote).foregroundStyle(.inkSecondary)
            }
        }
        .buttonStyle(.row)
    }

    private func selectPreset(_ keys: Set<String>?) {
        selection = keys
        usedPreset = true
    }

    private func preset(_ title: String, keys: Set<String>) -> some View {
        let selected = shown == keys
        return Button { selectPreset(keys) } label: {
            HStack(spacing: 6) {
                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(selected ? Color.inkOnColor : .ink)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(selected ? Color.go : .surface, in: RoundedRectangle(cornerRadius: 14))
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func disclosure(_ group: Group) -> some View {
        DisclosureGroup {
            allToggle(group.layers, of: group.name, shown: shown)
            ForEach(group.layers) { row($0, shown: shown) }
        } label: { groupLabel(group, shown: shown) }
        .listRowBackground(Color.page)
    }

    private func matches(_ layer: MapLayerInfo, query: String) -> Bool {
        let title = name(layer)
        var terms = [title, layer.name, layer.groupName, data.text.alias(title), data.text.alias(layer.groupName)]
        if layer.key == MapLayerInfo.safes { terms += [ui("Safe codes"), "Safes", "Tresore", "Safecodes"] }
        if layer.key == "keypad_doors" { terms += [ui("Door codes"), "Türen", "Doors"] }
        return terms.compactMap { $0 }.contains { $0.localizedStandardContains(query) }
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
        return Toggle(isOn: Binding(get: { keys.isSubset(of: shown) }, set: { selection = $0 ? shown.union(keys) : shown.subtracting(keys) })) {
            Text("Show all").font(.body).foregroundStyle(.inkSecondary)
        }
        .accessibilityLabel("Show all, \(group)")
        .frame(minHeight: 44)
        .listRowBackground(Color.page)
    }

    private func row(_ layer: MapLayerInfo, shown: Set<String>) -> some View {
        Toggle(isOn: Binding(get: { shown.contains(layer.key) }, set: { selection = $0 ? shown.union([layer.key]) : shown.subtracting([layer.key]) })) {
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
