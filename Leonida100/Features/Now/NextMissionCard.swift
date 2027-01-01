import SwiftUI

/// The next mission with everything needed to start it.
struct NextMissionCard: View {
    let data: GameData
    let mission: Mission
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let play = progress.play(data), endsChapter = play.endsChapter(mission)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if play.activeMission?.id == mission.id {
                    Label("In progress", systemImage: "play.fill").font(.subheadline.weight(.bold)).foregroundStyle(.go)
                }
                name
                facts(endsChapter: endsChapter).padding(.top, 8)
                if !endsChapter { closing(play.lost(byStarting: mission).map { "“\($0.title)”" }) }
            }
            .padding(.horizontal, Space.margin)
            if endsChapter { pointOfNoReturn.padding(.top, 8) }
            buttons
                .padding(.horizontal, Space.margin)
                .padding(.top, 12)
            MissionGuideButton(id: mission.id) { progress.startMission(mission, data: data) }
                .padding(.horizontal, Space.margin)
                .padding(.top, 10)
                .padding(.bottom, 16)
        }
        .padding(.top, 12)
        .background(.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var name: some View {
        HStack(spacing: 14) {
            MissionShield(number: mission.number)
            ViewThatFits(in: .horizontal) {
                Text(mission.name).signFont(50).lineLimit(1)
                Text(mission.name).signFont(40).lineLimit(1)
                Text(mission.name).signFont(32).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.ink)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// A point of no return needs room for its warning. There the long texts are shortened at the
    /// standard text size, so that Mark done stays above the tab bar; Details has them in full.
    @ViewBuilder private func facts(endsChapter: Bool) -> some View {
        let isShort = endsChapter && typeSize <= .large
        let isTight = isShort && (mission.needs != nil || mission.wait != nil)
        if isTight {
            HStack(spacing: 12) {
                CharacterDots(character: mission.character)
                place
            }
            .frame(minHeight: 46)
        } else {
            HStack(spacing: 12) {
                CharacterDots(character: mission.character).accessibilityHidden(true)
                Text(mission.character).font(.body.weight(.semibold)).foregroundStyle(.ink)
            }
            .frame(minHeight: 46)
            Hairline()
            FactRow(symbol: "mappin.and.ellipse") {
                VStack(alignment: .leading, spacing: 2) {
                    place
                    if let onTheWay { Text(onTheWay).font(.subheadline).foregroundStyle(.inkSecondary) }
                }
            }
        }
        Hairline()
        FactRow(symbol: startSymbol) {
            VStack(alignment: .leading, spacing: 4) {
                Text(mission.trigger)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.ink)
                    .lineLimit(isShort ? 3 : nil)
                if let wait = mission.wait { Text(wait).font(.subheadline).foregroundStyle(.inkSecondary) }
            }
        }
        if let needs = mission.needs {
            Hairline()
            FactRow(symbol: "backpack.fill") {
                Text(needs)
                    .font(.subheadline)
                    .foregroundStyle(.ink)
                    .lineLimit(isShort ? 2 : nil)
                    .accessibilityLabel("You need: \(needs)")
            }
        }
    }

    /// Worth a look around before starting; the map button shows them.
    private var onTheWay: String? {
        guard let start = mission.location else { return nil }
        let count = progress.play(data).openSpots(near: start)
        return count == 0 ? nil : count == 1 ? ui("1 open spot for 100% within 250 m") : ui("%lld open spots for 100%% within 250 m", count)
    }

    private var place: some View {
        Text(mission.region).font(.title3.weight(.semibold)).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func closing(_ titles: [String]) -> some View {
        if !titles.isEmpty {
            Hairline()
            FactRow {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.caution)
                    .accessibilityHidden(true)
            } content: {
                Text("Starting this closes \(shortList(titles)).").font(.subheadline.weight(.medium)).foregroundStyle(.caution)
            }
        }
    }

    private var pointOfNoReturn: some View {
        let ends = ui("Ends %@.", data.chapter(mission.chapter)?.shortLabel ?? ui("this chapter"))
        let losses = mission.loses ?? []
        let text = losses.isEmpty ? ends : ui("%@ You lose %@.", ends, shortList(losses.map(inSentence)))
        return HazardBand {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "nosign").font(.system(size: 25, weight: .bold)).foregroundStyle(.caution).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Point of no return").headingFont(22).foregroundStyle(.caution)
                    Text("\(text) \(Text("Save in a new slot first.").bold())")
                        .font(.subheadline)
                        .foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// Three buttons share one line only up to the standard text size, and never at the cost of
    /// "Mark done": on a narrow iPhone the map button drops its word, with Display Zoom they stack.
    @ViewBuilder private var buttons: some View {
        if typeSize <= .large {
            ViewThatFits(in: .horizontal) {
                buttonSet(isRow: true)
                buttonSet(isRow: true, hasMapWord: false)
                buttonSet(isRow: false)
            }
        } else {
            buttonSet(isRow: false)
        }
    }

    private func buttonSet(isRow: Bool, hasMapWord: Bool = true) -> some View {
        let layout = isRow ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
        let others = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button { progress.tick(mission, data: data) } label: { Label("Mark done", systemImage: "checkmark") }
                .buttonStyle(.primary)
                .accessibilityLabel("Mark \(mission.name) as done")
            others {
                if let focus = data.mapFocus(mission) {
                    // Without an exact start the map only shows the area.
                    let isExact = mission.location != nil, title = isExact ? ui("Show on map") : ui("Show the area on the map")
                    Button { router.showOnMap(focus) } label: {
                        if hasMapWord { Label(isExact ? ui("Map") : ui("Area"), systemImage: "map.fill") } else { Image(systemName: "map.fill") }
                    }
                    .accessibilityLabel(title)
                    .accessibilityShowsLargeContentViewer { Label(title, systemImage: "map.fill") }
                }
                Button("Details") { router.open(.mission(mission.id)) }
            }
            .buttonStyle(.secondary)
            .fixedSize(horizontal: isRow, vertical: false)
        }
    }

    private var startSymbol: String {
        switch mission.triggerType {
        case "call": return "phone.fill"
        case "text": return "message.fill"
        case "marker": return "smallcircle.filled.circle"
        case "auto": return "play.circle.fill"
        case "time": return "clock.fill"
        default: return "flag.fill"
        }
    }

    /// "Free roam, until the credits end" as "free roam"; names keep their capital.
    private func inSentence(_ loss: String) -> String {
        let text = String(loss.prefix { $0 != "," })
        let common: Set<Substring> = ["Access", "All", "Any", "Cash", "Every", "Free", "Money", "The", "Time-limited", "Timed", "Your"]
        guard let first = text.split(separator: " ").first, common.contains(first) else { return text }
        return text.prefix(1).lowercased() + text.dropFirst()
    }
}

/// "A", "A and B" or "A, B, plus 4 more" (the names often contain an "and" themselves).
private func shortList(_ names: [String]) -> String {
    names.count > 2 ? ui("%@, %@, plus %lld more", names[0], names[1], names.count - 2) : names.joined(separator: ui(" and "))
}
