import Foundation

enum SearchKind: Int, CaseIterable, Sendable {
    case categories, missions, entries, missables, trophies, choices, places, safes, doors, eggs, glitches

    var name: String {
        switch self {
        case .categories: return ui("Categories")
        case .missions: return ui("Missions")
        case .entries: return ui("Checklist entries")
        case .missables: return ui("Can be missed")
        case .trophies: return ui("Trophies")
        case .choices: return ui("Choices")
        case .places: return ui("Places")
        case .safes: return ui("Safes")
        case .doors: return ui("Door codes")
        case .eggs: return ui("Easter eggs")
        case .glitches: return ui("Glitches & fixes")
        }
    }
}

struct SearchHit: Identifiable, Sendable {
    /// Unique across all kinds.
    let id: String
    let kind: SearchKind
    let title: String
    let detail: String?
    /// Places open a list and individual markers open directly on the map.
    let markerID: String?
    let route: Route?
    /// The decision behind it: its name stays covered until the player gets there.
    let decision: Decision?

    init(_ kind: SearchKind, id: String, title: String, detail: String?, route: Route?, decision: Decision? = nil, markerID: String? = nil) {
        self.id = "\(kind.rawValue)-\(id)"
        self.kind = kind
        self.title = title
        self.detail = detail
        self.markerID = markerID
        self.route = route
        self.decision = decision
    }

    init(_ mission: Mission, data: GameData) {
        self.init(.missions, id: mission.id, title: mission.name,
                  detail: [data.chapter(mission.chapter)?.shortLabel, mission.region].compactMap { $0 }.joined(separator: ", "), route: .mission(mission.id))
    }

    init(_ item: Item, data: GameData) {
        self.init(.entries, id: item.id, title: item.title,
                  detail: [data.category(ofItem: item.id)?.name, item.region].compactMap { $0 }.joined(separator: ", "), route: .item(item.id))
    }

    init(_ missable: Missable) {
        self.init(.missables, id: missable.id, title: missable.title, detail: missable.deadline, route: .missable(missable.id))
    }
}

/// Everything that can be found, with its texts prepared once: no case, no accents, no punctuation.
/// Every word of the query has to occur, in any order. Names count more than places, places more than descriptions.
/// Only when nothing fits, words written together or with one wrong letter are accepted.
struct SearchIndex: Sendable {
    struct Group: Identifiable, Sendable {
        let kind: SearchKind
        let hits: [SearchHit]
        var id: SearchKind { kind }
    }

    private struct Entry: Sendable {
        let hit: SearchHit
        /// Each starts with a space, so " word" finds the beginning of a word; place and text end with one too.
        let name: String
        let place: String
        let text: String
        let hasCode: Bool

        init(_ hit: SearchHit, place: [String?] = [], text: [String?] = [], hasCode: Bool = false) {
            self.hit = hit
            self.hasCode = hasCode
            name = SearchIndex.plain(hit.title)
            self.place = SearchIndex.plain(place.compactMap { $0 }.joined(separator: " ")) + " "
            self.text = SearchIndex.plain(text.compactMap { $0 }.joined(separator: " ")) + " "
        }

        /// 0 is the best match, nil none.
        func rank(_ phrase: String, _ words: [String]) -> Int? {
            if name == phrase { return 0 }
            if name.hasPrefix(phrase) { return 1 }
            if words.allSatisfy({ name.contains(" " + $0) }) { return 2 }
            // Single letters are in every text, and "13" is not meant to find 113 or "130 m south".
            let isNumber = words.allSatisfy { Int($0) != nil }
            if !isNumber, words.allSatisfy({ $0.count == 1 }) { return nil }
            let parts = words.map { word -> (name: String, rest: String) in
                if Int(word) != nil { return (" " + word, " " + word + " ") }
                return word.count < 3 ? (" " + word, " " + word) : (word, word)
            }
            if parts.allSatisfy({ name.contains($0.name) }) { return 3 }
            if parts.allSatisfy({ name.contains($0.name) || place.contains($0.rest) }) { return 4 }
            if !isNumber, parts.allSatisfy({ name.contains($0.name) || place.contains($0.rest) || text.contains($0.rest) }) { return 5 }
            return nil
        }

        /// "minigolf" for "mini golf", "turist" for "tourist".
        func looseRank(_ words: [String]) -> Int? {
            let joined = words.joined()
            guard joined.count > 3 else { return nil }
            if name.replacingOccurrences(of: " ", with: "").contains(joined) { return 6 }
            let known = (name + place).split(separator: " ")
            if words.allSatisfy({ word in known.contains { $0 == word || word.count > 3 && SearchIndex.isTypo(word, of: $0) } }) { return 7 }
            return place.replacingOccurrences(of: " ", with: "").contains(joined) ? 8 : nil
        }
    }

    /// The data this was built from.
    let source: ObjectIdentifier
    private let entries: [Entry]

    init(data: GameData) {
        source = ObjectIdentifier(data)
        var entries: [Entry] = []
        func parts(_ rows: [MissionPart]?) -> String? {
            guard let rows else { return nil }
            var terms: [String] = []
            for row in rows {
                terms += [row.title, data.text.alias(row.title), row.trigger, row.wait, row.question].compactMap { $0 }
                terms += row.trivia ?? []
                for path in row.paths ?? [] { terms += [path.title, path.wait, path.trigger].compactMap { $0 } }
            }
            return terms.joined(separator: " ")
        }
        for category in data.checklist.categories {
            entries.append(Entry(SearchHit(.categories, id: category.id, title: category.name, detail: nil, route: .category(category.id)), place: [data.text.alias(category.name)], text: [category.summary]))
            for item in data.items(in: category.id) {
                entries.append(Entry(SearchHit(item, data: data), place: [data.text.alias(item.title), category.name, item.kind, item.group, item.region, item.location, item.character, item.guideCodes?.joined(separator: " ")],
                                     text: [item.goal, item.reward, item.tip, item.timing, item.trivia?.joined(separator: " "), parts(item.parts)]))
            }
        }
        for mission in data.missions {
            entries.append(Entry(SearchHit(mission, data: data),
                                 place: [data.text.alias(mission.name), ui("mission %lld", mission.number), data.chapter(mission.chapter)?.label, mission.region, mission.area, mission.giver, mission.character, mission.guideCodes?.joined(separator: " ")],
                                 text: [mission.description, mission.trivia?.joined(separator: " "), mission.wait, parts(mission.parts)]))
        }
        for missable in data.missables {
            entries.append(Entry(SearchHit(missable), place: [missable.location?.label, missable.character], text: [missable.deadline, missable.consequence, missable.trigger]))
        }
        for trophy in data.trophies.trophies {
            entries.append(Entry(SearchHit(.trophies, id: trophy.id, title: trophy.name, detail: trophy.description, route: .trophy(trophy.id)),
                                 place: [data.text.alias(trophy.name), trophy.grade, "trophy trophäe"], text: [trophy.description, trophy.howToGet]))
        }
        let charts = Set(data.choices.flowcharts.map(\.chapter))
        for decision in data.choices.decisions {
            // A choice outside the story missions is shown in the flowchart of its chapter.
            guard let route = data.mission(decision.missionId).map({ Route.mission($0.id) }) ?? (charts.contains(decision.chapter) ? .flowchart(chapter: decision.chapter) : nil) else { continue }
            let options = decision.options.map(\.choice)
            entries.append(Entry(SearchHit(.choices, id: decision.id, title: decision.title ?? decision.mission, detail: options.joined(separator: ui(" or ")), route: route, decision: decision),
                                 place: [decision.mission], text: options))
        }
        for (index, place) in data.mapPlaces.enumerated() {
            entries.append(Entry(SearchHit(.places, id: "\(index)", title: place.name, detail: ui(place.kind.capitalized), route: nil)))
        }
        let safes = data.points[MapLayerInfo.safes] ?? []
        for report in data.codeReports {
            let hit = SearchHit(.safes, id: report.id, title: report.name, detail: ui("Reported · no exact pin"),
                                route: .codeBook(report.name))
            entries.append(Entry(hit, place: [data.text.alias(report.name), report.codes.joined(separator: " ")], text: [report.note]))
        }
        for point in safes.filter({ $0.code != nil }) + safes.filter({ $0.code == nil }) {
            guard let id = point.id else { continue }
            let area = data.nearestName(to: point)
            let detail = [area, point.safeCodeSummary].compactMap { $0 }.joined(separator: " · ")
            let hit = SearchHit(.safes, id: id, title: point.displayTitle ?? ui("Safe"), detail: detail, route: nil, markerID: id)
            entries.append(Entry(hit, place: [area, data.text.alias(point.title), "safes tresore", point.code, point.hintCodes?.joined(separator: " "), point.code == nil ? nil : "codes safecodes tresorcodes kombinationen"], text: [point.desc], hasCode: point.code != nil))
        }
        for layer in data.map?.layers ?? [] where layer.key != MapLayerInfo.safes {
            for point in data.points[layer.key] ?? [] where point.code != nil || point.hintCodes != nil || layer.group == "easter_eggs" {
                guard let id = point.id else { continue }
                let kind: SearchKind = point.code == nil && layer.group == "easter_eggs" ? .eggs : .doors
                let area = data.nearestName(to: point)
                let detail = [area, point.code ?? (point.hintCodes != nil ? point.desc : nil)].compactMap { $0 }.joined(separator: " · ")
                let hit = SearchHit(kind, id: id, title: point.displayTitle ?? layer.name, detail: detail, route: nil, markerID: id)
                entries.append(Entry(hit, place: [area, data.text.alias(point.title), kind.name, kind == .doors ? "door codes türcodes" : "easter eggs eastereggs", point.code, point.hintCodes?.joined(separator: " "), layer.name], text: [point.desc]))
            }
        }
        for note in data.glitches {
            let hit = SearchHit(.glitches, id: note.id, title: note.title, detail: note.label, route: .glitch(note.id))
            entries.append(Entry(hit, place: [note.keywords(in: data)], text: [note.searchText]))
        }
        self.entries = entries
    }

    /// Hits by type, the type with the best hit first.
    func search(_ query: String, personal: [String: String] = [:]) -> [Group] {
        let groups = standardResults(query)
        guard !personal.isEmpty else { return groups }
        let phrase = Self.plain(query).split(separator: " ").joined()
        let codesOnly = ["safecodes", "tresorcodes", "safecode", "tresorcode"].contains(phrase)
        let matching = Set(personal.compactMap { codesOnly || phrase == $1 ? $0 : nil })
        guard !matching.isEmpty else { return groups }
        let mine = entries.compactMap { entry -> SearchHit? in
            guard entry.hit.kind == .safes, let id = entry.hit.markerID, matching.contains(id), let code = personal[id] else { return nil }
            return SearchHit(.safes, id: id, title: entry.hit.title, detail: ui("My code · %@", code), route: nil, markerID: id)
        }
        guard !mine.isEmpty else { return groups }
        let rest = groups.first { $0.kind == .safes }?.hits.filter { !matching.contains($0.markerID ?? "") } ?? []
        return [Group(kind: .safes, hits: mine + rest)] + groups.filter { $0.kind != .safes }
    }

    private func standardResults(_ query: String) -> [Group] {
        let phrase = Self.plain(query), words = phrase.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        // The two shortcuts are filters. A description mentioning a code is not a usable combination.
        let queryKey = words.joined()
        if ["safecodes", "tresorcodes", "safecode", "tresorcode"].contains(queryKey) {
            let hits = entries.filter { $0.hit.kind == .safes && $0.hasCode }.map(\.hit)
            return hits.isEmpty ? [] : [Group(kind: .safes, hits: hits)]
        }
        if queryKey == "eastereggs" {
            let hits = entries.filter { $0.hit.kind == .eggs }.map(\.hit)
            return hits.isEmpty ? [] : [Group(kind: .eggs, hits: hits)]
        }
        var hits = entries.compactMap { entry in entry.rank(phrase, words).map { (rank: $0, hit: entry.hit) } }
        if hits.isEmpty && !words.contains(where: CodeBook.isClueNumber) {
            hits = entries.compactMap { entry in entry.looseRank(words).map { (rank: $0, hit: entry.hit) } }
        }
        let found = Dictionary(grouping: hits, by: \.hit.kind)
        let groups = found.map { kind, hits -> (best: Int, group: Group) in
            let sorted = hits.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element)
            return (sorted[0].rank, Group(kind: kind, hits: sorted.map(\.hit)))
        }
        return groups.sorted { ($0.best, $0.group.kind.rawValue) < ($1.best, $1.group.kind.rawValue) }.map(\.group)
    }

    /// Missions and entries whose place or name mentions this one.
    func contents(ofPlace name: String) -> [Group] {
        let name = Self.plain(name) + " "
        return [SearchKind.missions, .entries, .safes, .doors, .eggs].compactMap { kind in
            let hits = entries.filter { $0.hit.kind == kind && ($0.place.contains(name) || ($0.name + " ").contains(name)) }.map(\.hit)
            return hits.isEmpty ? nil : Group(kind: kind, hits: hits)
        }
    }

    /// One letter wrong, missing, too many, or two swapped.
    static func isTypo(_ word: String, of other: Substring) -> Bool {
        guard abs(word.utf8.count - other.utf8.count) < 2 else { return false }
        var a = word[...], b = other
        while let letter = a.first, letter == b.first { a.removeFirst(); b.removeFirst() }
        while let letter = a.last, letter == b.last { a.removeLast(); b.removeLast() }
        return (a.count < 2 && b.count < 2) || (a.count == 2 && b.count == 2 && a.first == b.last && a.last == b.first)
    }

    /// "Jason's Café, 24/7" as " jasons cafe 24 7".
    static func plain(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
        var result = "", gap = true
        for character in folded.unicodeScalars where !"'’‘`´".unicodeScalars.contains(character) {
            if CharacterSet.alphanumerics.contains(character) {
                if gap { result.append(" ") }
                gap = false
                result.unicodeScalars.append(character)
            } else {
                gap = true
            }
        }
        return result
    }
}
