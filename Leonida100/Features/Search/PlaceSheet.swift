import SwiftUI

/// A named place on the map and everything to do there.
struct PlaceSheet: View {
    let data: GameData
    let index: SearchIndex
    let name: String
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var groups: [SearchIndex.Group]?

    var body: some View {
        let place = data.mapPlaces.first { $0.name == name }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let place {
                    MapPreview(data: data, spots: [CGPoint(x: place.x, y: place.y)], zoom: place.kind == "city" ? 10.6 : 12.4, above: Space.pull)
                        .frame(height: 260)
                        .overlay { HeroScrim() }
                }
                VStack(alignment: .leading, spacing: 4) {
                    EntryTitle(name: name)
                    if let place { Text(place.kind.capitalized).placeFont(.title3).foregroundStyle(.inkSecondary) }
                }
                .padding(.horizontal, Space.margin)
                .padding(.top, place == nil ? 32 : -22)
                if place != nil {
                    Button {
                        dismiss()
                        router.showOnMap(.place(name))
                    } label: { Label("Show on map", systemImage: "map.fill") }
                        .buttonStyle(.secondary)
                        .padding(.horizontal, Space.margin)
                        .padding(.top, 18)
                }
                if let groups {
                    if groups.isEmpty {
                        Text("Nothing on the checklist mentions this place.").foregroundStyle(.inkSecondary).padding(.horizontal, Space.margin).padding(.top, 20)
                    }
                    ForEach(groups) { group in
                        SectionHeader(group.kind.name, detail: "\(group.hits.count)").padding(.top, Space.section).padding(.bottom, 4)
                        ForEach(group.hits) { hit in
                            HitRow(data: data, hit: hit) {
                                dismiss()
                                if let id = hit.markerID { router.showOnMap(.stops([id], selected: id)) }
                                else if let route = hit.route { router.open(route) }
                            }
                        }
                    }
                } else {
                    ProgressView().tint(.inkSecondary).frame(maxWidth: .infinity).padding(.top, 40).accessibilityLabel("Loading")
                }
            }
            .padding(.bottom, 32)
        }
        .pageBackground()
        .overlay(alignment: .topTrailing) { GlassButton(title: ui("Close"), symbol: "xmark", size: 44) { dismiss() }.padding(14) }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task { groups = await Task.detached(priority: .userInitiated) { [index, name] in index.contents(ofPlace: name) }.value }
    }
}
