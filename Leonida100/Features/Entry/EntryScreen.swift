import SwiftUI

/// One of the checklist entries: a collectible, shop, race, animal, vehicle, side quest ...
struct EntryScreen: View {
    let data: GameData
    let item: Item
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        let play = progress.play(data), outcome = play.outcome(item), isDone = outcome == .done
        let category = data.category(ofItem: item.id), places = EntryPlaces(item, data: data)
        let word = category?.isCollected == true ? ui("Found") : ui("Done")
        let stage = play.stage(for: item.id)
        let canGuide = category?.id == "optional" && (play.isAvailable(item) || play.canResume(item.id))
        DetailPage(title: item.title, hasHero: places.hasHero) {
            EntryHeader(data: data, item: item, category: category, places: places, outcome: outcome, doneWord: word)
        } content: {
            if canGuide, let stage { MissionPartPanel(play: play, stage: stage) }
            if canGuide { questActions(play, canFinish: stage?.hasNext != true && stage?.isWaiting != true) }
            EntryDirections(item: item, places: places)
            if !isDone { EntryDeadline(data: data, item: item, isPast: play.isPast(item)) }
            if isDone || play.isReachable(item) {
                GlitchLinks(play: play, ids: [item.id] + (item.guidePoints ?? []), isCurrent: !isDone)
            }
            if canGuide || isDone { GuideCodes(codes: item.guideCodes ?? []) }
            if let timing = item.timing, !isDone, !play.isGone(item) {
                Label(timing, systemImage: "hourglass")
                    .font(.callout.weight(.medium)).foregroundStyle(.caution)
                    .padding(.horizontal, Space.margin).padding(.top, 14)
            }
            if places.needsPreview { preview(places) }
            EntryFacts(item: item, categoryID: category?.id, places: places) { router.showOnMap(.item(item.id)) }
            EntryOpening(data: data, item: item, play: play, categoryID: category?.id)
            if isDone || play.isAvailable(item) { choices }
            if let category { categories(category) }
            if let tip = item.tip ?? category?.tip, !tip.isEmpty { TipLine(text: tip).padding(.horizontal, Space.margin).padding(.top, 20) }
            let linked = (item.guidePoints ?? []).compactMap(data.marker)
            if !linked.isEmpty {
                PageSection(ui("Related places and finds")) { GuidePins(data: data, markers: linked, guided: true) }
            }
            if let facts = item.trivia, !facts.isEmpty {
                PageSection(ui("Did you know?")) {
                    ForEach(facts, id: \.self) { text in
                        FactRow(symbol: "lightbulb.fill") { Text(text).foregroundStyle(.ink) }.padding(.horizontal, Space.margin)
                    }
                }
            }
            EntryMembers(data: data, item: item, categoryID: category?.id, places: places)
            VStack(alignment: .leading, spacing: 8) {
                StatusNote(status: item.status)
                SourceFooter(sources: item.sources, video: item.video)
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, 20)
        } actions: {
            if canGuide {
                MissionGuideButton(id: item.id) { progress.startMission(item, data: data) }
                if places.count > 0 {
                    GlassButton(title: ui("Show on map"), symbol: "map.fill", size: 54) { router.showOnMap(.item(item.id)) }
                }
            } else {
                EntryActions(word: word, outcome: outcome, isClosed: play.isClosed(item), press: { progress.press(item, data: data) },
                             miss: play.canBeMissed(item) ? { progress.miss(item) } : nil,
                             showMap: places.count > 0 ? { router.showOnMap(.item(item.id)) } : nil)
            }
        } tools: {
            ReportMenu(name: item.title, id: item.id)
        }
    }

    private func questActions(_ play: Playthrough, canFinish: Bool) -> some View {
        HStack(spacing: 20) {
            if canFinish {
                Button {
                    progress.tick(item, data: data)
                    router.returnAfterCompleting(item.id, progress: progress)
                } label: {
                    Label("Mark done", systemImage: "checkmark").foregroundStyle(.go).frame(minHeight: 44)
                }
            }
            if play.canBeMissed(item) {
                Button { progress.miss(item) } label: {
                    Label("Missed", systemImage: "xmark").foregroundStyle(.inkSecondary).frame(minHeight: 44)
                }
                .accessibilityLabel("Mark as missed")
            }
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .padding(.top, 8)
    }

    private func preview(_ places: EntryPlaces) -> some View {
        Button { router.showOnMap(.item(item.id)) } label: {
            MapPreview(data: data, spots: places.spots)
                .frame(height: places.spots.count == 1 ? 170 : 230)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .padding(.top, 20)
        .accessibilityLabel(places.spots.count == 1 ? ui("Show on the map") : ui("Show %lld places on the map", places.spots.count))
    }

    /// A decision outside the story missions names its side quest only by title.
    @ViewBuilder private var choices: some View {
        let decisions = data.choices.decisions.filter { $0.missionId == nil && $0.mission == item.title }
        if !decisions.isEmpty {
            PageSection(ui("Your choice")) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(decisions) { decision in ForEach(decision.options) { OptionRow(option: $0) } }
                }
                .padding(.horizontal, Space.margin)
            }
        }
    }

    /// The category this counts for, and the others that a tick here moves on.
    private func categories(_ category: ChecklistCategory) -> some View {
        VStack(spacing: 0) {
            ForEach([category] + (category.countsTowards ?? []).compactMap { data.category($0) }) { CategoryRow(data: data, category: $0) }
        }
        .padding(.top, 14)
    }
}

/// Where an entry is: its own markers, or whole layers of the map for sets, species and models.
struct EntryPlaces {
    let markers: [GameData.PlacedMarker]
    let layers: [MapLayerInfo]
    let photos: [URL]
    /// Few enough to show in a small map; empty otherwise.
    let spots: [CGPoint]
    let count: Int

    init(_ item: Item, data: GameData) {
        let markers = data.markers(of: item)
        let layers = markers.isEmpty ? (item.layers ?? []).compactMap { data.layer($0) } : []
        let count = markers.isEmpty ? layers.reduce(0) { $0 + $1.count } : markers.count
        let points = !markers.isEmpty ? markers.map(\.point) : count <= 12 ? layers.flatMap { data.points[$0.key] ?? [] } : []
        self.markers = markers
        self.layers = layers
        self.count = count
        photos = markers.flatMap { $0.point.images ?? [] }.compactMap { Net.loadable($0) }
        spots = points.map { CGPoint(x: $0.x, y: $0.y) }
    }

    var hasHero: Bool { !photos.isEmpty || spots.count == 1 }
    var needsPreview: Bool { spots.count > 1 || (spots.count == 1 && !photos.isEmpty) }
}

private struct EntryHeader: View {
    let data: GameData
    let item: Item
    let category: ChecklistCategory?
    let places: EntryPlaces
    let outcome: Playthrough.Outcome
    let doneWord: String
    @Environment(Router.self) private var router

    /// There are more side quests than the 100 that count, and some collections have spares.
    private var isSpare: Bool { data.missable(quest: item.id)?.blocks100 != true && (category?.id == "optional" || (category?.spare ?? 0) > 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !places.photos.isEmpty {
                PhotoHero(photos: places.photos, name: item.title)
            } else if places.spots.count == 1 {
                MapHero(data: data, spot: places.spots[0], name: item.title) { router.showOnMap(.item(item.id)) }
            } else if let category {
                let own = places.layers.count == 1 ? data.iconURL(places.layers[0]) : nil
                SymbolDisc(url: own ?? data.iconURL(category), fallback: category.symbol, size: 72)
                    .padding(.horizontal, Space.margin)
                    .padding(.top, 8)
            }
            VStack(alignment: .leading, spacing: 6) {
                EntryTitle(name: item.title)
                if let region = item.region { Text(region).placeFont(.title3).foregroundStyle(.inkSecondary) }
                if outcome == .done { DoneLabel(word: doneWord).padding(.top, 2) }
                if outcome == .missed { MissedLabel(note: isSpare ? ui("You can still reach 100% without it.") : nil).padding(.top, 2) }
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, places.hasHero ? -22 : 14)
        }
    }
}

/// How to get there: the written directions and, for a single place, the note on the map.
private struct EntryDirections: View {
    let item: Item
    let places: EntryPlaces

    private var texts: [String] {
        let location = item.location.flatMap { item.region?.contains($0) == true ? nil : $0 }
        let note = places.markers.count == 1 ? places.markers[0].point.desc : nil
        return [location, note == location || note == item.tip ? nil : note].compactMap { $0 }
    }

    var body: some View {
        if !texts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(texts, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            }
            .lineSpacing(2)
            .foregroundStyle(.ink)
            .padding(.horizontal, Space.margin)
            .padding(.top, 14)
        }
    }
}

/// The caution card, for entries the story takes away.
private struct EntryDeadline: View {
    let data: GameData
    let item: Item
    let isPast: Bool

    var body: some View {
        let missable = data.missable(quest: item.id), mission = data.mission(item.availableUntil ?? missable?.before)
        if let deadline = missable?.deadline ?? mission.map({ ui("Gone once “%@” starts", $0.name) }) {
            DeadlineCard(data: data, deadline: deadline, consequence: missable?.consequence, mission: mission, trophyName: missable?.trophyRisk, isPast: isPast)
                .padding(.top, 20)
        }
    }
}

private struct EntryFacts: View {
    let item: Item
    let categoryID: String?
    let places: EntryPlaces
    let showMap: () -> Void

    private var kindLabel: String { categoryID == "animals" ? ui("Rarity") : categoryID == "shooting" && item.kind?.hasSuffix("course") != true && item.kind?.hasSuffix("kurs") != true ? ui("Weapon") : ui("Type") }
    private var groupLabel: String { categoryID == "drones" ? ui("Location") : categoryID == "gangops" ? ui("Gang") : ui("Group") }

    /// Some groups only repeat the name, the place or when the entry opens.
    private var group: String? {
        item.group.flatMap { $0.hasPrefix(ui("Opens ")) || item.title.contains($0) || item.location?.contains($0) == true ? nil : $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let goal = item.goal { Fact(label: ui("Goal"), symbol: "target", text: goal) }
            if let reward = item.reward { Fact(label: ui("Reward"), symbol: "gift.fill", text: reward) }
            if let price = item.price { Fact(label: ui("Price"), symbol: "tag.fill", text: price) }
            if let character = item.character { PersonFact(character: character) }
            if let kind = item.kind { Fact(label: kindLabel, symbol: "info.circle.fill", text: kind) }
            if let group { Fact(label: groupLabel, symbol: "square.stack.fill", text: group) }
            if let amount = item.amount, amount > 1 { Fact(label: ui("Counts as"), symbol: "number", text: "\(amount)") }
            if places.spots.isEmpty, places.count > 0 {
                FactLink(label: ui("Show on map"), symbol: "mappin.and.ellipse",
                         text: places.count == 1 ? ui("1 place") : ui("%@ places", places.count.formatted(.number.locale(AppLanguage.current.locale))), action: showMap)
            }
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 12)
    }
}

/// What has to happen first, and what this entry opens in turn.
private struct EntryOpening: View {
    let data: GameData
    let item: Item
    let play: Playthrough
    let categoryID: String?
    @Environment(Router.self) private var router

    var body: some View {
        let mission = data.mission(item.unlockedBy), previous = item.prerequisites.compactMap(data.item)
        let next = categoryID == "optional" ? data.items(in: "optional").filter { $0.prerequisites.contains(item.id) } : []
        let opens = item.chapterNote.map { repeats($0, mission) ? nil : $0 } ?? (mission == nil ? data.chapter(item.chapter).map { ui("Opens in %@.", $0.label) } : nil)
        let trigger = item.trigger.flatMap { repeats($0, mission) ? nil : $0 }
        let event = play.requiredInvitation(for: item)
        if opens != nil || trigger != nil || mission != nil || event != nil || !previous.isEmpty || !next.isEmpty {
            PageSection(ui("How it opens")) {
                VStack(alignment: .leading, spacing: 2) {
                    if let opens { Fact(label: ui("When"), symbol: "calendar", text: opens) }
                    if let trigger { Fact(label: ui("How to start"), symbol: "play.fill", text: trigger) }
                    if let mission {
                        FactLink(label: ui("Opens after mission %lld", mission.number), symbol: "book.fill", text: mission.name, isDone: play.isDone(mission.id)) {
                            router.open(.mission(mission.id))
                        }
                    }
                    if let event {
                        FactLink(label: play.isGone(event) ? ui("Was missed, so this one does not open") : ui("Do this first"),
                                 symbol: "calendar", text: event.title, isDone: play.isDone(event)) {
                            router.open(.missable(event.id))
                        }
                    }
                    if play.outcome(item) == .missed, let lost = play.missedPart(before: item) {
                        part(ui("Was missed, so this one does not open"), "xmark", lost)
                    } else if previous.count > 3 {
                        DisclosureGroup(ui("Do this first")) {
                            ForEach(previous) { part(ui("Do this first"), "arrow.up", $0) }
                        }
                    } else {
                        ForEach(previous) { part(ui("Do this first"), "arrow.up", $0) }
                    }
                    ForEach(next) { part(ui("Comes next"), "arrow.down", $0) }
                }
                .padding(.horizontal, Space.margin)
            }
        }
    }

    /// The link to the mission already says this.
    private func repeats(_ text: String, _ mission: Mission?) -> Bool {
        guard let mission else { return false }
        let name = "“\(mission.name)”", chapter = ui("Chapter %lld", mission.chapter)
        return [ui("Opens in %@ after %@.", chapter, name), ui("%@, after %@.", chapter, name), ui("Opens after %@ in %@.", name, chapter)].contains(text)
    }

    private func part(_ label: String, _ symbol: String, _ other: Item) -> some View {
        FactLink(label: label, symbol: symbol, text: other.title, isDone: play.isDone(other.id)) { router.open(.item(other.id)) }
    }
}
