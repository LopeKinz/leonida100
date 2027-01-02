import SwiftUI

/// Before anything is typed: earlier searches, what can be started now, and every category by its symbol.
struct SearchStart: View {
    let data: GameData
    let recent: [String]
    let search: (String) -> Void
    let clear: () -> Void
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let pins = progress.play(data).personalPlaces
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
        if data.points[MapLayerInfo.safes]?.contains(where: { $0.code != nil }) == true {
            let layout = typeSize >= .xLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button { router.open(.codeBook("")) } label: { Label("Safe codes", systemImage: "lock.fill") }
                Button { search(ui("Easter eggs")) } label: { Label("Easter eggs", systemImage: "sparkles") }
            }
            .buttonStyle(.secondary)
            .padding(.horizontal, Space.margin)
            .padding(.top, 14)
        }
        OpenNow(data: data)
        PageSection(ui("Browse")) { CategoryGrid(data: data) }
    }
}

private struct OpenNow: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    private var hits: [SearchHit] {
        let play = progress.play(data)
        let ending = play.deadlines.prefix(2).map { deadline -> SearchHit in
            switch deadline {
            case .missable(let missable): return SearchHit(missable)
            case .quest(let quest): return SearchHit(quest, data: data)
            }
        }
        return play.nextMissions.prefix(2).map { SearchHit($0, data: data) } + ending + play.openSideQuests.prefix(2).map { SearchHit($0, data: data) }
    }

    var body: some View {
        let hits = hits
        if !hits.isEmpty {
            PageSection(ui("Open now")) {
                VStack(spacing: 0) {
                    ForEach(hits) { hit in HitRow(data: data, hit: hit) { if let route = hit.route { router.open(route) } } }
                }
            }
        }
    }
}

private struct CategoryGrid: View {
    let data: GameData
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = 96

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 280 : width), spacing: 10, alignment: .top)], spacing: 18) {
            ForEach(data.checklist.categories) { category in
                Button { router.open(.category(category.id)) } label: {
                    VStack(spacing: 8) {
                        SymbolDisc(category, data: data, size: 52)
                        Text(category.name)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.ink)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.row)
                .accessibilityLabel(category.name)
            }
        }
        .padding(.horizontal, Space.margin)
    }
}
