import Foundation

func testGlitches(_ data: GameData, german: GameData) throws {
    let ids = data.glitches.map(\.id)
    check(data.changedGlitches(since: german).isEmpty && german.changedGlitches(since: data).isEmpty,
          "switching languages never marks unchanged reports as new")
    check(ids.count >= 95 && Set(ids).count == ids.count && german.glitches.map(\.id) == ids,
          "the live catalogue loads with unique, language-independent report IDs")
    check(data.glitches.allSatisfy { note in
        guard let de = german.glitch(note.id) else { return false }
        return note.summary != de.summary && !de.title.isEmpty && !de.summary.isEmpty
            && note.localized(.de).title == de.title && de.localized(.en).summary == note.summary
            && note.localized(.de).steps == de.steps && note.localized(.de).remedy == de.remedy
            && note.targets == de.targets && note.pins == de.pins && note.status == de.status
            && note.risk == de.risk && note.sources == de.sources && note.version == de.version
    }, "switching languages changes each report's instructions and keeps its metadata")
    check(data.glitches.allSatisfy { note in
        note.targets.allSatisfy { data.glitchTargetName($0) != nil }
            && note.pins.allSatisfy { data.marker($0) != nil }
            && (note.targets + note.pins).allSatisfy { key in
                data.glitches(for: key).filter { $0.id == note.id }.count == 1
            }
    }, "all explicit target and marker links resolve back to the report exactly once")

    guard let mission = data.mission("m44-boobie-time"),
          let scoop = data.glitch("glitch-boobie-time-scoop"), let crate = scoop.pins.first,
          let basement = data.glitch("glitch-dante-basement"), let door = basement.pins.first,
          let trunk = data.glitch("glitch-ten-slot-trunk"), let gate = data.mission(trunk.afterMission),
          let patch = data.glitch("glitch-cartel-explosives"), let version = patch.version,
          let heist = data.mission("m59-the-cartel-heist") else {
        return check(false, "mission, trip, follow-up and patch examples exist")
    }
    check(scoop.kind == .bug && scoop.isWarning && scoop.risk == .loss
          && data.glitches(for: mission.id).contains { $0.id == scoop.id }
          && data.glitches(for: crate).contains { $0.id == scoop.id }
          && !data.glitches(for: door).contains { $0.id == scoop.id },
          "mission 44 and its crate point directly to the same loss warning")

    let start = Playthrough(data: data, profile: Profile(name: "Glitches"))
    if let checkout = data.mission("m33-checking-out"), let moses = data.mission("m27-moses") {
        let checkoutPlay = start.projectedPosition(data.path(to: checkout), starting: checkout)
        let mosesPlay = start.projectedPosition(data.path(to: moses), starting: moses)
        let immediate = data.glitches(for: checkout.id).filter(checkoutPlay.shouldWarn)
        check(checkoutPlay.firstGlitchWarning(for: checkout.id)?.id == "glitch-vicki-starlet-motel"
              && immediate.contains { $0.id == "glitch-checking-out-missing-jason" }
              && !immediate.contains { $0.id == "glitch-starlet-rent" },
              "warn about the motel card before the chase and keep the later return trip separate")
        check(mosesPlay.firstGlitchWarning(for: moses.id)?.id == "glitch-moses-boat-lockout"
              && !mosesPlay.relevantGlitches.contains { $0.id == "glitch-ridgway-registration" },
              "warn about the unusable boat, never recommend the disputed vehicle shortcut")
    }
    if let randy = data.mission("m49-steal-the-zorrusso-for-randy-clonin-keys-makin-g"),
       let tip = data.glitch("glitch-randy-cloner-garage") {
        let now = start.projectedPosition(data.path(to: randy), starting: randy)
        check(!now.covers(tip) && now.relevantGlitches.contains { $0.id == tip.id },
              "Randy's garage tip is available while getting the cloner before the wish list opens")
    } else { check(false, "Randy's garage and mission are available") }
    let catalogue = start.glitchSuggestions
    for scope in [GlitchScope.latest, .loot, .vehicles, .equipment] {
        let choices = scope.ordered(catalogue.filter { scope.accepts($0, mark: nil) })
        let dates = choices.map { $0.note.reportedOn ?? "" }
        check(!choices.isEmpty && dates == dates.sorted(by: >) && choices.allSatisfy {
            $0.note.isActionableTrick && !scope.accepts($0, mark: .failed)
                && (scope != .latest || $0.note.reportedOn != nil)
        }, "useful tips in \(scope) show recent reports first and skip failed methods")
    }
    check(data.glitch("glitch-peacock-fleeca-cards")?.isLootTrick == false
          && data.glitch("glitch-scooter-bros-two-garages")?.isVehicleTrick == true
          && data.glitch("glitch-scooter-bros-two-garages")?.isLootTrick == true
          && data.glitch("glitch-marthas-vamos-empty-garage")?.isEquipmentTrick == true
          && data.glitch("glitch-marthas-vamos-empty-garage")?.isVehicleTrick == true,
          "topics follow the reward including weapons in a vehicle and collectible cards in a bank")
    check(data.glitch("glitch-legendary-customization")?.datedLabel.contains("2027-01-02") == true
          && german.glitch("glitch-legendary-customization")?.datedLabel.contains("02.01.2027") == true,
          "the latest weapons tip includes a localised source date")
    let active = start.projectedPosition(data.path(to: mission), starting: mission)
    var profile = active.profile
    profile.tripIDs = [door]
    let onMission = Playthrough(data: data, profile: profile)
    let ranked = onMission.glitchSuggestions
    check(start.covers(scoop) && start.firstGlitchWarning(for: mission.id) == nil
          && !start.relevantGlitches.contains { $0.id == scoop.id }
          && !onMission.covers(scoop) && onMission.firstGlitchWarning(for: mission.id)?.id == scoop.id,
          "a future mission stays covered until its prerequisite path is reached")
    check(ranked.first?.id == scoop.id && ranked.first?.reason == ui("Current mission")
          && ranked.first(where: { $0.id == basement.id })?.reason == ui("On your trip")
          && Playthrough(data: german, profile: profile).rankedGlitches.first?.id == scoop.id,
          "the active mission's loss warning outranks a separate open trip stop in both languages")
    let afterMission = onMission.projectedPosition([mission], starting: nil)
    check(afterMission.activeMission == nil && !afterMission.relevantGlitches.contains { $0.id == scoop.id }
          && afterMission.relevantGlitches.first?.id == basement.id,
          "finishing the mission returns priority to the unfinished trip")
    var finished = afterMission.profile
    finished.checked.insert(door)
    let afterTrip = Playthrough(data: data, profile: finished)
    check(ChapterTrip(play: afterTrip).remaining.isEmpty
          && !afterTrip.relevantGlitches.contains { $0.id == basement.id }
          && !finished.checked.contains(crate) && !finished.checked.contains(scoop.id),
          "a completed stop no longer prompts and reading reports never collects loot")

    let duringGate = start.projectedPosition(data.path(to: gate), starting: gate)
    let pastGate = duringGate.projectedPosition([gate], starting: nil)
    check(duringGate.covers(trunk) && !pastGate.covers(trunk) && data.glitches(for: gate.id).contains(trunk)
          && pastGate.relevantGlitches.contains { $0.id == trunk.id },
          "a follow-up unlocks only after the actual mission is complete")
    let duringHeist = start.projectedPosition(data.path(to: heist), starting: heist)
    guard let fixed = duringHeist.glitchSuggestions.first(where: { $0.id == patch.id }),
          let hidden = start.glitchSuggestions.first(where: { $0.id == scoop.id }) else {
        return check(false, "ranking retains both historical fixes and protected reports")
    }
    check(!fixed.covered && patch.status == .patched && !patch.isWarning
          && duringHeist.firstGlitchWarning(for: heist.id)?.id != patch.id
          && GlitchScope.patched.accepts(fixed, mark: nil) && !GlitchScope.bugs.accepts(fixed, mark: nil)
          && !GlitchScope.risks.accepts(fixed, mark: nil)
          && hidden.covered && !GlitchScope.current.accepts(hidden, mark: .saved),
          "patched issues stay in patch history and future warnings stay out of current advice")

    var marked = finished
    marked.glitchMarks[basement.id] = .saved
    let bookmarked = Playthrough(data: data, profile: marked)
    marked.glitchMarks[basement.id] = .failed
    let failed = Playthrough(data: data, profile: marked)
    check(bookmarked.relevantGlitches.contains { $0.id == basement.id }
          && !failed.relevantGlitches.contains { $0.id == basement.id }
          && failed.overall == afterTrip.overall && failed.profile.checked == afterTrip.profile.checked,
          "personal results affect recommendations without adding progress")

    for language in [data, german] {
        let search = SearchIndex(data: language)
        func hit(_ query: String, _ id: String) -> SearchHit? {
            search.search(query).first { $0.kind == .glitches }?.hits.first { $0.route == .glitch(id) }
        }
        let title = language.glitch(scoop.id)?.title
        check(hit("SCOOP crate", scoop.id)?.title == title && hit("SCOOP Kiste", scoop.id)?.title == title
              && hit("Bug Mission 44", scoop.id)?.detail == scoop.label,
              "both languages and mission number find the localized SCOOP report")
        let indexed = GlitchIndex(language)
        check(hit("behoben \(version)", patch.id)?.detail == patch.label
              && hit("fixed \(version)", patch.id)?.detail?.contains(version) == true
              && indexed.matches("Fehler Mission 44")?.contains(scoop.id) == true
              && indexed.matches("Mission 444")?.contains(scoop.id) == false && indexed.matches("  ") == nil,
              "patch status and version are searchable and mission numbers match whole tokens")
    }
    try checkGlitchLoading(data)
}

private func checkGlitchLoading(_ data: GameData) throws {
    let directory = data.directory
    let manifest = Manifest(schemaVersion: data.manifest.schemaVersion, updated: data.manifest.updated,
                            files: data.manifest.files.filter { $0 != "glitches.json" }, sha256: nil)
    let old = try JSONEncoder().encode(manifest)
    let legacy = try GameData(directory: directory) { file in
        if file == "manifest.json" { return old }
        if file == "glitches.json" { throw CocoaError(.fileNoSuchFile) }
        return try Data(contentsOf: directory.appendingPathComponent(file))
    }
    check(legacy.glitches.isEmpty && legacy.glitches(for: "m44-boobie-time").isEmpty
          && data.changedGlitches(since: legacy) == Set(data.glitches.map(\.id))
          && legacy.missions.map(\.id) == data.missions.map(\.id),
          "a legacy manifest without a report file still loads the full mission list")
    do {
        _ = try GameData(directory: directory) { file in
            if file == "glitches.json" { return Data(#"{"glitches":[{"id":"glitch-invalid"}]}"#.utf8) }
            return try Data(contentsOf: directory.appendingPathComponent(file))
        }
        check(false, "a malformed advertised feed must fail the update")
    } catch GameData.LoadError.broken(let file, _) {
        check(file == "glitches.json", "a corrupt report file is identified instead of silently dropped")
    }
}
