import SwiftUI

struct MissionScreen: View {
    let data: GameData
    let mission: Mission
    @Environment(ProgressStore.self) private var progress
    @State private var showsSpoilers = false

    var body: some View {
        let play = progress.play(data), isDone = play.isDone(mission.id), isReady = play.isReady(mission)
        let spot = data.map == nil ? nil : mission.location
        DetailPage(title: mission.name, hasHero: spot != nil) {
            VStack(alignment: .leading, spacing: 0) {
                if let spot { MissionHero(data: data, mission: mission, spot: spot) }
                MissionTitle(mission: mission, chapter: data.chapter(mission.chapter), isDone: isDone)
                    .padding(.top, spot == nil ? 12 : -34)
                MissionFacts(mission: mission, needsSave: !isDone && !play.endsChapter(mission) && play.deservesBackupSave(mission))
                    .padding(.top, 14)
            }
        } content: {
            if !isDone && !isReady { PrerequisiteSection(play: play, mission: mission) }
            if play.endsChapter(mission) || mission.loses?.isEmpty == false {
                NoReturnBand(mission: mission, chapter: data.chapter(mission.chapter), isDone: isDone).padding(.top, 26)
            }
            if !isDone && isReady && mission.chapter >= play.chapter {
                MissionGuideButton(id: mission.id) { progress.startMission(mission, data: data) }
                    .padding(.horizontal, Space.margin)
                    .padding(.top, 16)
            }
            PreparationSection(data: data, mission: mission)
            MissionStorySection(mission: mission, decisions: data.decisions(in: mission), isOpen: play.hasReached(mission), isRevealed: $showsSpoilers)
            AfterwardsSection(data: data, mission: mission)
            NeighbourButtons(previous: data.mission(before: mission), next: data.mission(after: mission))
            SourceFooter(sources: sources)
                .padding(.horizontal, Space.margin)
                .padding(.top, 14)
        } actions: {
            MissionActions(data: data, mission: mission)
        } tools: {
            ReportMenu(name: mission.name, id: mission.id)
        }
    }

    private var sources: [String] {
        distinct(mission.sources + data.decisions(in: mission).flatMap(\.sources))
    }
}

struct MissionGuideButton: View {
    let id: String
    let start: () -> Void
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        let isActive = progress.active.activeMissionID == id
        Button {
            start()
            if progress.active.activeMissionID == id { router.open(.missionGuide) }
        } label: {
            Label(isActive ? ui("Mission guide") : ui("Start mission guide"), systemImage: isActive ? "book.fill" : "play.fill")
        }
        .buttonStyle(.secondary)
        .accessibilityHint(isActive ? ui("Opens the current guide") : ui("Pins this mission to Now and opens the guide"))
    }
}

/// The real map around the start. Tapping it opens the big one.
private struct MissionHero: View {
    let data: GameData
    let mission: Mission
    let spot: MapSpot
    @Environment(Router.self) private var router

    private let height: CGFloat = 330
    /// Taller than what is visible, so that the pin sits below the navigation bar.
    private let mapHeight: CGFloat = 398

    var body: some View {
        Button { router.showOnMap(.mission(mission.id)) } label: {
            MapPreview(data: data, spots: [spot.point], above: Space.pull)
                .overlay { name }
                .frame(height: mapHeight)
                .frame(height: height, alignment: .top)
                .clipShape(OpenTop())
                .overlay { HeroScrim() }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Map around \(spot.label)")
        .accessibilityHint("Opens the map")
    }

    /// Next to the pin in the middle of the map; long names wrap instead of leaving the screen.
    private var name: some View {
        HStack(spacing: 0) {
            Color.clear
            Text(spot.label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.ink)
                .shadow(color: .page, radius: 2)
                .shadow(color: .page, radius: 4)
                .multilineTextAlignment(.leading)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .padding(.leading, 22)
                .padding(.trailing, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct MissionTitle: View {
    let mission: Mission
    let chapter: Chapter?
    let isDone: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Names run from "VC Baby" to 54 characters; a word must never break in the middle.
    private var size: CGFloat {
        let longestWord = mission.name.split(separator: " ").map(\.count).max() ?? 0
        let size = min(mission.name.count <= 14 ? 56 : mission.name.count <= 26 ? 44 : 34, 500 / CGFloat(max(longestWord, 1)))
        return typeSize.isAccessibilitySize ? size * 0.7 : size
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 14))
        VStack(alignment: .leading, spacing: 8) {
            layout {
                MissionShield(number: mission.number)
                Text(mission.name).signFont(size).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let chapter { chapterLine(chapter) }
            if isDone { DoneLabel(word: ui("Done")) }
        }
        .padding(.horizontal, Space.margin)
    }

    private func chapterLine(_ chapter: Chapter) -> Text {
        let name = Text(chapter.name).font(.system(.title3, design: .serif).italic().weight(.medium)).foregroundStyle(Color.ink)
        return chapter.number == 0 ? name : Text("\(chapter.shortLabel), ").font(.callout.weight(.medium)).foregroundStyle(Color.inkSecondary) + name
    }
}

/// Who, where, how it starts and what it takes.
private struct MissionFacts: View {
    let mission: Mission
    let needsSave: Bool

    private var who: String { mission.character.replacingOccurrences(of: " & ", with: ui(" and ")) }

    private var place: String {
        guard let area = mission.area, !mission.region.localizedCaseInsensitiveContains(area) else { return mission.region }
        return "\(mission.region), \(area)"
    }

    private var startSymbol: String {
        switch mission.triggerType {
        case "call": return "phone.fill"
        case "text": return "message.fill"
        case "auto": return "play.fill"
        case "time": return "clock.fill"
        default: return "flag.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                CharacterDots(character: mission.character)
                Text(who).font(.body.weight(.semibold)).foregroundStyle(.ink)
            }
            .frame(minHeight: 46)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("You play \(who)")
            row("mappin.and.ellipse") { Text(place).placeFont(.body) }
            row(startSymbol) { Text(mission.trigger) }
            if let wait = mission.wait { row("hourglass") { Text(wait) } }
            if let needs = mission.needs {
                row("key.fill") {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("You need").font(.footnote.weight(.medium)).foregroundStyle(.inkTertiary)
                        Text(needs)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if needsSave {
                row("square.and.arrow.down.fill", color: .caution) { Text("Save in a new slot before you start. Something is lost for good.") }
            }
        }
        .padding(.horizontal, Space.margin)
    }

    private func row<Content: View>(_ symbol: String, color: Color = .inkSecondary, @ViewBuilder content: () -> Content) -> some View {
        FactRow {
            Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(color).accessibilityHidden(true)
        } content: {
            content().font(.callout.weight(.medium)).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
        }
        .overlay(alignment: .top) { Hairline() }
    }
}

private struct MissionActions: View {
    let data: GameData
    let mission: Mission
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var asksForPath = false

    var body: some View {
        let play = progress.play(data), isDone = play.isDone(mission.id)
        HStack(spacing: 12) {
            if isDone {
                Button { progress.tick(mission, data: data) } label: {
                    Label("Mark as open", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.secondary)
            } else {
                Button { if play.isReady(mission) { progress.tick(mission, data: data) } else { asksForPath = true } } label: {
                    Label("Mark done", systemImage: "checkmark")
                }
                .buttonStyle(.primary)
            }
            if let focus = data.mapFocus(mission) {
                GlassButton(title: mission.location == nil ? ui("Show the area on the map") : ui("Show on map"), symbol: "map.fill", size: 54) { router.showOnMap(focus) }
            }
        }
        .confirmationDialog("Missions before this one are still open", isPresented: $asksForPath, titleVisibility: .visible) {
            let path = play.path(to: mission), open = path.filter { !play.isDone($0.id) }.count
            Button("Mark all \(open) up to here") { progress.markDone(path, data: data) }
            Button("Only this one") { progress.tick(mission, data: data) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Mark them as done too if you have played up to here.")
        }
    }
}
