import SwiftUI

/// Common lookups stay visible even when the player has a full search history.
struct SearchStart: View {
    let data: GameData
    let recent: [String]
    let search: (String) -> Void
    let clear: () -> Void
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var expanded = false
    @State private var groupID: String?

    var body: some View {
        let pins = progress.play(data).personalPlaces
        VStack(spacing: 0) {
            if data.layer(MapLayerInfo.safes) != nil {
                HomeLink(title: ui("Safe codes"), icon: "key.fill", id: "search.codes") { router.open(.codeBook("")) }
            }
            HomeLink(title: ui("Easter eggs"), icon: "sparkles", id: "search.eggs") { search(ui("Easter eggs")) }
            if !data.glitches.isEmpty {
                HomeLink(title: ui("Glitches & fixes"), icon: "ladybug.fill", id: "search.glitches") { router.open(.glitches) }
            }
            HomeLink(title: ui("Ask about your playthrough"), icon: "bubble.left.fill", id: "search.ask") { router.sheet = .ask }
        }
        .padding(.horizontal, Space.margin)
        if !pins.isEmpty {
            Button { expanded.toggle() } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bookmark.fill").foregroundStyle(.go)
                    Text("My places and codes").font(.headline).foregroundStyle(.ink)
                    Spacer()
                    Text(String(pins.count)).monospacedDigit()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }
                .foregroundStyle(.inkSecondary).frame(minHeight: 54)
            }
            .buttonStyle(.row)
            .padding(.horizontal, Space.margin)
            if expanded {
                GuidePins(data: data, markers: pins)
            }
        }
        if !recent.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(ui("Recent"))
                Button(action: clear) {
                    Text("Clear").font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary).frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.row)
                .padding(.trailing, Space.margin)
                .accessibilityLabel("Clear recent searches")
            }
            .padding(.top, 14)
            ForEach(recent, id: \.self) { text in
                Button { search(text) } label: {
                    Label(text, systemImage: "clock.arrow.circlepath")
                        .foregroundStyle(.ink)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.row)
                .padding(.horizontal, Space.margin)
                .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin) }
            }
        }
        PageSection(ui("Browse")) {
            VStack(spacing: 0) {
                ForEach(data.checklist.groups) { group in
                    let categories = data.checklist.categories.filter { $0.group == group.id }
                    DisclosureGroup(isExpanded: Binding(get: { groupID == group.id }, set: { groupID = $0 ? group.id : nil })) {
                        ForEach(categories) { category in
                            Button { router.open(.category(category.id)) } label: {
                                HStack(spacing: 12) {
                                    SymbolDisc(category, data: data, size: 36)
                                    Text(category.name).foregroundStyle(.ink).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.road)
                                }
                                .frame(minHeight: 52)
                            }
                            .buttonStyle(.row)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Text(group.name).font(.headline).foregroundStyle(.ink)
                            Spacer(minLength: 0)
                            Text(String(categories.count)).foregroundStyle(.inkSecondary).monospacedDigit()
                        }
                        .frame(minHeight: 54)
                    }
                    .tint(.go)
                    Hairline()
                }
            }
            .padding(.horizontal, Space.margin)
        }
    }
}
