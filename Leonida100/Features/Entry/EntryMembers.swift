import SwiftUI

/// What belongs to a set: the cards of an album with a tick each, or the relics at a wreck.
struct EntryMembers: View {
    let data: GameData
    let item: Item
    let categoryID: String?
    let places: EntryPlaces
    @Environment(ProgressStore.self) private var progress

    /// Markers of a layer that is this entry's own set. A race track is shared by many races.
    private var members: [GameData.PlacedMarker] {
        guard categoryID != "races", places.layers.count == 1, let layer = places.layers.first, layer.collectible else { return [] }
        return (data.points[layer.key] ?? [])
            .filter { $0.id != nil && $0.hasRealName }
            .sorted { ($0.title ?? "").localizedStandardCompare($1.title ?? "") == .orderedAscending }
            .map { GameData.PlacedMarker(layer: layer, point: $0) }
    }

    /// Several markers of one entry share its tick. A few are listed when their texts tell them apart.
    private var notes: [String] {
        guard (2...8).contains(places.markers.count) else { return [] }
        let texts = places.markers.map(\.point).compactMap { point -> String? in
            let repeatsName = point.title?.compare(item.title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            return repeatsName ? point.desc : point.hasRealName ? point.title : nil
        }
        return texts.count > 1 && Set(texts).count == texts.count ? texts : []
    }

    var body: some View {
        let members = members, notes = notes
        if !members.isEmpty {
            let play = progress.play(data)
            SectionHeader(ui("What to find"), detail: ui("%lld of %lld", members.filter { play.isFound($0.point) }.count, members.count))
                .padding(.top, Space.section)
                .padding(.bottom, 6)
            ForEach(members.indices, id: \.self) { MemberRow(data: data, marker: members[$0]) }
        } else if !notes.isEmpty {
            PageSection(ui("What is there")) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(notes, id: \.self) { note in
                        Text(note)
                            .foregroundStyle(.ink)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .overlay(alignment: .bottom) { Hairline() }
                    }
                }
                .padding(.horizontal, Space.margin)
            }
        }
    }
}

extension MapPoint {
    /// Some markers are only known by their number in the game files, e.g. "Catalog 94cd88a2".
    var hasRealName: Bool {
        guard let last = title?.split(separator: " ").last else { return false }
        return !(last.count >= 8 && last.allSatisfy(\.isHexDigit) && last.contains(where: \.isNumber))
    }
}

/// One card, effigy or helipad: a tick, its name and, if there are any, its photos.
private struct MemberRow: View {
    let data: GameData
    let marker: GameData.PlacedMarker
    @Environment(ProgressStore.self) private var progress
    @State private var showsPhotos = false

    private var name: String { marker.point.title ?? marker.layer.name }
    private func tick() { progress.tick(marker.point, layer: marker.layer, data: data) }

    var body: some View {
        let isFound = progress.play(data).isFound(marker.point)
        let photos = (marker.point.images ?? []).compactMap { Net.loadable($0) }
        HStack(spacing: 6) {
            TickButton(isOn: isFound, label: name, action: tick)
            Button { if photos.isEmpty { tick() } else { showsPhotos = true } } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).foregroundStyle(isFound ? .inkTertiary : .ink)
                        if let note = marker.point.desc { Text(note).font(.subheadline).foregroundStyle(.inkSecondary) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if !photos.isEmpty { Image(systemName: "photo").foregroundStyle(.inkTertiary) }
                }
                .padding(.vertical, 6)
                .frame(minHeight: 52)
            }
            .buttonStyle(.row)
        }
        .padding(.leading, Space.margin - 8)
        .padding(.trailing, Space.margin)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin + 42) }
        .fullScreenCover(isPresented: $showsPhotos) { PhotoViewer(photos: photos, name: name, page: 0) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name, marker.point.desc].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(isFound ? ui("Found") : ui("Not found"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { tick() }
        .accessibilityActions { if !photos.isEmpty { Button("Show photo") { showsPhotos = true } } }
    }
}
