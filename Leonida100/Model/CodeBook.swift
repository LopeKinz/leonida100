import Foundation

/// Codes, passwords and reports with separate destinations. A clue about a door near a
/// safe is searchable, but is never copied into that safe's combination field.
struct CodeBook: Sendable {
    /// Door and puzzle clues can be longer than a personal safe combination.
    static func isClueNumber(_ token: String) -> Bool {
        (4...8).contains(token.utf8.count) && token.utf8.allSatisfy { (48...57).contains($0) }
    }

    enum Scope: String, CaseIterable {
        case safes = "Safes with codes"
        case current = "Current codes"
        case own = "My safe codes"
        case mission = "Mission codes"
        case other = "Doors and puzzles"
        case fixed = "Fixed combinations"
        case possible = "Possible codes"
        case reports = "Reported codes"
        case dynamic = "Code set in game"
        case unknown = "Code unknown"
        case none = "No code configured"
        case all = "All entries"
    }

    struct Row: Identifiable, Sendable {
        let id: String
        let scope: Scope
        let name: String
        let context: String?
        let codes: [String]
        let route: Route?
        let report: CodeReport?
        let searchable: String

        init(id: String, scope: Scope, name: String, context: String? = nil, codes: [String] = [],
             route: Route? = nil, report: CodeReport? = nil, words: [String?]) {
            self.id = id
            self.scope = scope
            self.name = name
            self.context = context
            self.codes = codes
            self.route = route
            self.report = report
            let terms = [name, context, report?.note] + words
            searchable = SearchIndex.plain((terms.compactMap { $0 } + codes).joined(separator: " ")) + " "
        }

        var knownSafe: Bool { report == nil && [.fixed, .possible, .reports].contains(scope) }
    }

    let rows: [Row]

    init(data: GameData) {
        var list: [Row] = []
        let states: [String: Scope] = ["fixed": .fixed, "possible": .possible, "reported": .reports,
                                       "dynamic": .dynamic, "none": .none, "unknown": .unknown]
        for layer in data.map?.layers ?? [] {
            let safe = layer.key == MapLayerInfo.safes
            for point in data.points[layer.key] ?? [] where safe || point.code != nil || point.hintCodes != nil {
                guard let id = point.id else { continue }
                let scope: Scope = safe ? (states[point.codeStatus ?? ""] ?? .unknown) : .other
                list.append(Row(id: id, scope: scope, name: point.displayTitle ?? layer.name,
                                context: data.nearestName(to: point),
                                words: [point.code, point.hintCodes?.joined(separator: " "), point.desc,
                                        data.text.alias(point.title), layer.name]))
            }
        }
        for report in data.codeReports {
            list.append(Row(id: report.id, scope: .reports, name: report.name, codes: report.codes,
                            report: report, words: [data.text.alias(report.name), data.text.alias(report.note)]))
        }
        func add(_ id: String, _ name: String, _ context: String, _ direct: [String]?, _ linked: [String]?, route: Route) {
            var codes = direct ?? []
            for pin in (linked ?? []).compactMap(data.marker) {
                let point = pin.point
                guard let code = point.code else { continue }
                let text = pin.layer.key == MapLayerInfo.safes ? point.safeCodeSummary : code
                codes.append((point.displayTitle ?? pin.layer.name) + " · " + text)
            }
            guard !codes.isEmpty else { return }
            list.append(Row(id: id, scope: .mission, name: name, context: context, codes: codes,
                            route: route, words: [data.text.alias(name)] + codes.map { data.text.alias($0) }))
        }
        for m in data.missions { add(m.id, m.name, "#\(m.number) · \(m.region)", m.guideCodes, m.guidePoints, route: .mission(m.id)) }
        for q in data.items(in: "optional") { add(q.id, q.title, q.region ?? ui("Side quest"), q.guideCodes, q.guidePoints, route: .item(q.id)) }
        rows = list
    }

    func results(scope: Scope, query: String, play: Playthrough, hideFound: Bool) -> [Row] {
        let words = SearchIndex.plain(query).split(separator: " ").map(String.init)
        if words.isEmpty && scope == .current { return current(play) }
        // “Mission 5” and “#5” are precise lookups, not all entries containing a 5.
        let digits = words.first == "mission" && words.count == 2 ? words.last : (query.hasPrefix("#") && words.count == 1 ? words.first : nil)
        if let digits, digits.count <= 3, let number = Int(digits) {
            guard let mission = play.data.missions.first(where: { $0.number == number }) else { return [] }
            return rows.filter { $0.id == mission.id }
        }
        let personal = play.profile.safeCodes
        let hits = rows.filter { row in
            if words.isEmpty {
                switch scope {
                case .safes: guard row.knownSafe || personal[row.id] != nil else { return false }
                case .own: guard personal[row.id] != nil else { return false }
                case .all: break
                default: guard row.scope == scope else { return false }
                }
            } else if !words.allSatisfy({ word in
                if Self.isClueNumber(word) { return personal[row.id] == word || row.searchable.contains(" \(word) ") }
                return row.searchable.contains(word)
            }) { return false }
            if hideFound, let marker = play.data.marker(row.id), play.isFound(marker.point) { return false }
            return true
        }
        func priority(_ row: Row) -> Int {
            if row.id == play.profile.activeMissionID { return 0 }
            if personal[row.id] != nil { return 1 }
            if play.profile.savedPlaces.contains(row.id) { return 2 }
            return row.report != nil ? 3 : 4
        }
        return hits.sorted { priority($0) < priority($1) }
    }

    /// Keep guide order and remove checked locks. Personal combinations are read from
    /// the current profile by the row view, never stored in the shared code index.
    private func current(_ play: Playthrough) -> [Row] {
        let data = play.data
        var result: [Row] = [], seen = Set<String>()
        func pin(_ marker: GameData.PlacedMarker, context: String) {
            let point = marker.point
            guard let id = point.id, play.outcome(at: point) == .open,
                  point.code != nil || point.hintCodes?.isEmpty == false || play.profile.safeCodes[id] != nil,
                  seen.insert(id).inserted else { return }
            result.append(Row(id: id, scope: .current, name: point.displayTitle ?? marker.layer.name,
                              context: context, words: []))
        }
        func mission(_ id: String, _ guide: MissionGuide, route: Route) {
            // Some pin descriptions already give the job-specific clue, e.g. Mall Rats.
            // Do not repeat that combination as a second, unlocated device.
            let clues = Set(guide.linked.flatMap { $0.point.hintCodes ?? [] })
            let devices = guide.codes.filter { line in
                SearchIndex.plain(line).split(separator: " ").allSatisfy { !clues.contains(String($0)) }
            }
            if !devices.isEmpty {
                result.append(Row(id: id, scope: .current, name: guide.name, codes: devices, route: route, words: []))
            }
            for marker in guide.openLinked { pin(marker, context: guide.name) }
        }
        if let id = play.profile.activeMissionID, let guide = MissionGuide(play) {
            mission(id, guide, route: .missionGuide)
        } else if play.canRoam, !play.profile.tripIDs.isEmpty {
            let trip = ChapterTrip(play: play)
            for id in trip.remaining {
                if let marker = data.marker(id) { pin(marker, context: trip.positionText(of: id) ?? ui("Active trip")) }
            }
            if let end = trip.destination {
                var preview = play.profile
                preview.activeMissionID = end.id
                if let guide = MissionGuide(Playthrough(data: data, profile: preview)) {
                    mission(end.id, guide, route: .mission(end.id))
                }
            }
        }
        return result
    }
}
