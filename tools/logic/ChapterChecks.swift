import Foundation

@MainActor func testChapters(_ data: GameData, german de: GameData, in root: URL) throws {
    print("branches, timers and migration")
    let folder = root.appendingPathComponent("chapter-checks", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let store = ProgressStore(fileURL: folder.appendingPathComponent("progress.json"))
    store.adoptMarkerTicks(data)
    var play: Playthrough { Playthrough(data: data, profile: store.active) }
    func m(_ n: Int) -> Mission { data.missions[n - 1] }
    func q(_ id: String) -> Item { data.item("optional-" + id)! }
    func go(_ number: Int) { store.reset(); store.catchUp(play.path(to: m(number)), data: data) }
    func tick(_ number: Int) { store.toggle(m(number), data: data) }
    func trophy(_ suffix: String) -> Trophy { data.trophies.trophies.first { $0.id == "t-" + suffix }! }
    let confirmed = Playthrough.Deadline.quest(q("get-shirley-s-rum"))
    let disputed = Playthrough.Deadline.quest(q("ring-the-bell"))
    let suggestion = Playthrough.Deadline.quest(q("buy-flowers"))
    check(confirmed.priority < disputed.priority && disputed.priority < suggestion.priority &&
          suggestion.priorityLabel == ui("Optional tip"), "a side job retains the confidence of its sources")
    go(19)
    let atTouristTrap = play.deadlines.filter { play.lastChance($0)?.number == 20 }
    check(atTouristTrap.contains { $0.priority == 0 } && atTouristTrap.last?.priority == 2 &&
          atTouristTrap.map(\.priority) == atTouristTrap.map(\.priority).sorted(), "confirmed tasks come before optional tips at the same deadline")
    let before = play.endings(with: m(20))
    check(before.map(\.priority) == before.map(\.priority).sorted() && confirmed.sourceNote == nil &&
          disputed.sourceNote == ui("Guides disagree about this one.") && suggestion.sourceNote == ui("Not confirmed yet."),
          "the chapter list and mission preparation use the same order and warnings")
    let warning = ui("Not confirmed yet.")
    let replies = AskFacts(play: play).facts(topic: .leaving(m(20).id), question: "")
    check(replies.first { $0.id == "miss-mags-jason-house" }?.detail.components(separatedBy: warning).count == 2,
          "a mission-specific answer flags an unconfirmed missable exactly once")
    store.reset()
    let backdrop = data.mapOverview.pixels
    check(backdrop.count == 4 * MapOverview.side * MapOverview.side && backdrop == de.mapOverview.pixels,
          "the offline overview covers the same map square in both languages")
    check(data.points.values.joined().allSatisfy { p in
        let n = MapOverview.side, x = min(n - 1, Int(p.x * Double(n))), y = min(n - 1, Int(p.y * Double(n)))
        return x >= 0 && y >= 0 && backdrop[4 * (y * n + x) + 3] >= 45
    }, "every loaded map point contributes to the fallback when streets are unavailable")
    check(MapZoom.steps.allSatisfy { zoom in
        let camera = MapCamera(x: 0.5, y: 0.5, zoom: zoom)
        return (64...128).contains(MapOverview.gridStep(for: camera) * camera.scale)
    }, "the overview grid stays legible at all zoom levels")
    let manifest = data.manifest
    check(manifest.hasConsistentFiles && !manifest.shouldDownload(over: manifest), "the file list is consistent and unchanged updates are skipped")
    let legacyIndex = Manifest(schemaVersion: 1, updated: "2020-01-01T00:00:00Z", files: ["missions.json"], sha256: nil)
    check(legacyIndex.hasConsistentFiles && !legacyIndex.shouldDownload(over: manifest) && manifest.shouldDownload(over: legacyIndex), "upgrades from old data work, a stale response cannot downgrade the app")
    let invalid = Manifest(schemaVersion: 1, updated: manifest.updated, files: legacyIndex.files, sha256: ["missions.json": "1234"])
    let missing = Manifest(schemaVersion: 1, updated: manifest.updated, files: legacyIndex.files, sha256: [:])
    let duplicate = Manifest(schemaVersion: 1, updated: manifest.updated, files: legacyIndex.files + legacyIndex.files, sha256: nil)
    check(!invalid.hasConsistentFiles && !missing.hasConsistentFiles && !duplicate.hasConsistentFiles, "incorrect hashes, missing files and duplicates are rejected")
    let hint = m(54).missables!.first!
    check(hint.contains("1922") && m(54).hintID(hint).contains("1992") && de.missions[53].hintID(hint) == m(54).hintID(hint), "a corrected hint keeps the original English and German save key")
    let watch = data.item("styles-uhr-34-unbekannt")!
    check(watch.points?.count == 4 && watch.points!.allSatisfy { data.entry(ofMarker: $0)?.id == watch.id }, "all four VR houses share one watch")
    store.toggle(data.marker(watch.points![0])!.point, layer: data.marker(watch.points![0])!.layer, data: data)
    check(play.count(data.category("styles")!) == 1 && watch.points!.allSatisfy { play.isFound(data.marker($0)!.point) }, "all four watch pins count once")
    for (number, warning) in [(18, "miss-donnie-revolver"), (82, "miss-francisco-lmg")] {
        go(number - 1)
        let pickup = data.missable(warning)!, pin = data.marker(pickup.missionPickup!)!
        check(play.lost(byStarting: m(number)).contains { $0.id == warning && $0.isDuringMission },
              "mission pickup is clearly separated from preparation #\(number)")
        if case .before(let task, _) = play.nextStep { check(task.id != warning, "never collect a weapon before its mission") }
        store.toggle(pin.point, layer: pin.layer, data: data)
        check(play.isDone(pickup) && !play.lost(byStarting: m(number)).contains { $0.id == warning }, "a map find clears the mission warning #\(number)")
        store.toggle(pickup, data: data)
        check(!play.isFound(pin.point) && !play.isDone(pickup), "reopening the pickup also reopens its map pin #\(number)")
        store.toggle(warning)
        check(play.isFound(pin.point), "old playthroughs with only the former reminder checked retain the find")
    }
    go(22)
    check(!play.canRoam && play.openActivities.isEmpty, "no detours between Discharge Time and the automatic next mission")
    tick(23)
    check(play.canRoam && play.openActivities.contains { $0.id == "stunts" }, "activities with no exact start can be scheduled after free roam resumes")
    check(play.lost(byStarting: m(29)).contains { $0.id == "miss-ambulance-chaser" }, "remind about ambulance before Slam Dunk")
    let throughCheckout = play.path(to: m(33))
    check(play.lost(byCompleting: [m(29)]).contains { $0.id == "miss-ambulance-chaser" } &&
          !play.lost(byCompleting: throughCheckout).contains { $0.id == "miss-ambulance-chaser" },
          "catching up through Checking Out resolves the ambulance before its deadline in the same batch")
    tick(24)
    check(!play.lost(byStarting: m(29)).contains { $0.id == "miss-ambulance-chaser" }, "the mission itself dismisses an ambulance warning")
    for (number, name) in [(23,"paradise-lost"), (34,"t-s-ass-drug-money"), (61,"vice-city-baby")] {
        go(number)
        check(play.isEarned(trophy(name)), "trophy after #\(number)")
        tick(number)
        check(!play.isEarned(trophy(name)), "no early award before #\(number)")
    }
    go(46)
    check(!play.isDone(m(37).id) && play.isDone(m(44).id) && play.isDone(m(45).id), "apartment chase can precede the statue job")
    go(61)
    let pool = data.missable("miss-pool-day")!
    check(!play.isDone(m(46).id) && !play.nextMissions.contains { $0.number == 46 }, "the old side branch is neither checked nor suggested")
    check(play.deadlines.contains { $0.id == pool.id }, "balcony invite appears after the flashback")
    if case .before(let task, let gate) = play.nextStep {
        check(task.id == pool.id && [62, 63].contains(gate.number), "Home prioritises an open deadline before either branch closes it")
        let answers = AskFacts(play: play)
        check(answers.facts(topic: nil, question: "What now?").map(\.id) == [task.id], "a short English question still returns the one current step")
        check(answers.facts(topic: nil, question: "Welche Trophäen fehlen mir jetzt?").first?.route.map {
            if case .trophy = $0 { return true }; return false
        } == true, "trophies are not mistaken for a generic next action")
        check(answers.facts(topic: nil, question: "Wie weit ist mein Fortschritt jetzt?").first?.tab == .progress, "a progress question opens Progress")
        check(answers.facts(topic: .next, question: "").map(\.id) == [task.id]
            && answers.facts(topic: nil, question: "Was mache ich als Nächstes?").map(\.id) == [task.id], "Home and Ask have one consistent next step")
    } else { check(false, "Pool Day is the first step") }
    let party = q("attend-eddie-acosta-s-party")
    let partyGate = play.lastChance(party)!
    check(!play.isAvailable(party) && play.outcome(party) == .open, "the party waits for the Pool Day invitation")
    store.startMission(party, data: data)
    check(play.activeQuest == nil, "starting the guide cannot bypass the invitation requirement")
    var earlierGuide = play.profile
    earlierGuide.activeMissionID = party.id
    let restoredGuide = Playthrough(data: de, profile: earlierGuide)
    check(restoredGuide.activeQuest?.id == party.id && !restoredGuide.isDone(pool),
          "a 2.3 guide already at the party resumes without inventing a Pool Day tick")
    earlierGuide.missed.insert(pool.id)
    check(Playthrough(data: de, profile: earlierGuide).activeQuest == nil, "a recorded miss overrules an older guide")
    var declined = play.profile
    declined.playGoal = .chapter
    declined.missed.insert(pool.id)
    for language in [data, de] {
        let snapshot = Playthrough(data: language, profile: declined)
        check(snapshot.outcome(party) == .missed && snapshot.suggestedActivity?.id != party.id &&
              !snapshot.timelyJobs.contains { $0.id == party.id } && !snapshot.deadlines.contains { $0.id == party.id } &&
              !snapshot.lost(byStarting: partyGate).contains { $0.id == party.id },
              "declining Pool Day removes Eddie's party from suggestions, timers and mission warnings")
    }
    for number in [62, 63] {
        check(play.lost(byStarting: m(number)).contains { $0.id == pool.id }, "both story branches explain the invite")
        store.undoable("test") { tick(number) }
        check(play.outcome(pool) == .missed && play.leftBehind(in: 4...4).contains { $0.id == pool.id }, "either mission closes Pool Day")
        check(play.outcome(party) == .missed, "either branch also closes an unclaimed party invitation")
        let earlier = try store.previewImport(store.backups().first!.url).active
        check(play.missedSince(earlier).contains { $0.id == pool.id }, "the automatic backup identifies the lost invitation")
        var unrelated = earlier
        unrelated.id = UUID()
        check(play.missedSince(unrelated).isEmpty && play.missedSince(play.profile).isEmpty, "no advice across profiles or after the deadline")
        store.undoLast()
        check(play.missedSince(earlier).isEmpty, "a recovered opportunity is no longer suggested")
        check(play.outcome(pool) == .open, "undo recovers the invite")
    }
    let pete = ["passing-the-torch", "backseat-pilot", "hostile-takeover", "stormy-weather", "over-and-out"].map { q("the-last-mile-" + $0) }
    for job in pete.prefix(2) { store.toggle(job, data: data) }
    check(play.isAvailable(pete[2]) && play.isAvailable(pete[3]), "two Pete deliveries open together")
    store.toggle(pete[3], data: data)
    check(!play.isAvailable(pete[4]), "one delivery is insufficient")
    store.setMissed([pete[2].id], true)
    check(play.missedPart(before: pete[4])?.id == pete[2].id, "missing a parallel requirement is detected")
    store.toggle(pete[2], data: data)
    check(play.isAvailable(pete[4]), "either order leads to the final delivery")
    go(82)
    check(!play.lost(byStarting: partyGate).contains { $0.id == party.id }, "a missed Pool Day cannot trigger a late party warning")
    store.toggle(pool, data: data)
    check(play.isAvailable(party) && play.lost(byStarting: partyGate).contains { $0.id == party.id },
          "recording a completed Pool Day restores the party and its deadline")
    store.setMissed([q("steal-the-gold-blammer").id], true)
    check(play.isAvailable(q("that-s-where-the-money-is")), "missing the necklace cannot block eight vaults")
    store.reset()
    tick(91)
    check(!play.storyFinished && play.nextMissions.map(\.number) == [1] && play.overall < 0.01,
          "checking only the finale cannot jump past the prologue or earn 50 percent")
    go(61)
    let closing = play.lost(byCompleting: [m(62), m(63)])
    check(closing.filter { $0.id == "miss-pool-day" }.count == 1 && Set(closing.map(\.id)).count == closing.count,
          "catching up past alternative deadlines counts a shared task once")
    go(91)
    check(play.isComplete(data.category("story")!) && play.storyDone == 90 && play.fraction(data.category("story")!) == 1, "finale gives full story weight with 90 recorded ticks")
    tick(91)
    check(!play.isComplete(data.category("story")!) && play.fraction(data.category("story")!) < 1, "undoing the finale reopens story completion")
    for (name, id, n) in [("pest-control","gangops",9), ("top-fun","drones",14)] {
        let t = trophy(name)
        store.setCount(n, for: data.category(id)!)
        check(!play.isEarned(t) && play.missingGroups(for: t).count == n, "a raw count of \(n) does not identify groups")
        store.setCount(0, for: data.category(id)!)
        let first = play.missingGroups(for: t)[0]
        for x in data.items(in: id) where x.group == first.group { store.toggle(x, data: data) }
        check(play.counterGoal(of: t)?.value == 1, "one group counted once")
        for x in play.missingGroups(for: t) { store.toggle(x, data: data) }
        check(play.isEarned(t) && play.missingGroups(for: t).isEmpty, "different groups earn \(name)")
    }
    go(26)
    let shops = data.items(in: "stickups"), removed = data.movedMarkers["stickups"]!
    check(shops.count == 91 && shops.filter(play.recommendable).count == 33, "only verified Chapter 2 shops suggested")
    let candidate = shops.first { $0.requiresDiscovery == true }!
    store.toggleSavedPlace(candidate.points!.first!)
    check(play.recommendable(candidate), "a discovery can be added explicitly")
    var old = Profile(name: "old")
    old.checked = [shops[0].id, removed[0].id]
    old.counts = ["stickups": 2]
    var manual = Profile(name: "manual")
    manual.checked = old.checked
    manual.counts = ["stickups": 17]
    let oldFile = folder.appendingPathComponent("old.json")
    try ProgressFile(activeID: old.id, profiles: [old,manual]).encoded(readable: true).write(to: oldFile)
    try store.importFile(oldFile)
    store.adoptMarkerTicks(data)
    check(store.profiles.count == 3 && store.profiles.suffix(2).map { $0.counts["stickups"] } == [1,17] && store.profiles.suffix(2).allSatisfy {
        $0.checked == [shops[0].id, removed[0].marker]
    }, "old restaurant ticks become map finds once, independent manual totals survive")

    print("translated titles and links")
    let index = SearchIndex(data: de)
    check(de.missions.allSatisfy { mission in
        let source = m(mission.number)
        return de.text.translations[source.name] == mission.name && de.mission(mission.id)?.requires == source.requires
    }, "every mission name is localized and the graph is unchanged")
    check(de.trophies.trophies.allSatisfy { t in
        data.trophies.trophies.first { $0.id == t.id }.flatMap { de.text.translations[$0.name] } == t.name
    }, "all 55 trophy titles have a German entry")
    check(de.chapters.allSatisfy { part in part.pointOfNoReturn == nil || de.missions(in: part.number).contains { $0.name == part.pointOfNoReturn } }, "translated chapter gates still match")
    check(de.missables.allSatisfy { v in v.trophyRisk == nil || de.trophies.trophies.contains { $0.name == v.trophyRisk } }, "translated trophy warnings still link")
    for text in ["Lab Fees", "Laborgebühren"] {
        check(index.search(text).flatMap(\.hits).contains { $0.title == "Laborgebühren" && $0.route == .mission(m(5).id) }, "German search finds \(text)")
    }
    for text in ["Tresorcodes", "safe codes"] {
        check(index.search(text).first { $0.kind == .safes }?.hits.count == data.points[MapLayerInfo.safes]?.filter { $0.code != nil }.count, "code search \(text)")
    }

    check(data.items(in: "optional").allSatisfy { item in
        de.text.translations[item.title] == de.item(item.id)?.title && de.item(item.id)?.trivia?.isEmpty == false
    }, "all side jobs and their continuations have translated tips")
    let english = Playthrough(data: data, profile: store.active)
    let german = Playthrough(data: de, profile: store.active)
    check(de.choices.flowcharts.flatMap(\.nodes).map(\.mission) == data.choices.flowcharts.flatMap(\.nodes).map(\.mission), "flowchart references keep their IDs")
    check(zip(de.choices.flowcharts,data.choices.flowcharts).allSatisfy { german.hiddenNodes(in: $0) == english.hiddenNodes(in: $1) }, "no spoilers appear on language change")
    var player = Profile(name: "Test")
    player.currentChapter = 1
    player.checked = Set(german.path(to: de.missions[4]).map(\.id)).subtracting([m(5).id])
    player.activeMissionID = m(5).id
    let activeLab = Playthrough(data: de, profile: player)
    if case .map(.guide(let doors, let selected)) = activeLab.nextDestination {
        check(doors.count == 2 && selected.flatMap(de.marker)?.point.code == "0420", "the map opens on the lab door with the first code")
        var afterLab = player
        afterLab.checked.insert(selected!)
        if case .map(.guide(let left, let next)) = Playthrough(data: de, profile: afterLab).nextDestination {
            check(left.count == 1 && next.flatMap(de.marker)?.point.code == "7700", "the map advances to Brian’s lockup without closing the mission")
        } else { check(false, "second door is a map destination") }
    } else { check(false, "the current mission has a map destination") }
    func ask(_ text: String, data: GameData = de) -> [AskFact] {
        AskFacts(play: Playthrough(data: data, profile: player)).facts(topic: nil, question: text)
    }
    for text in ["Welcher Code in meiner aktuellen Mission?", "Code für Laborgebühren", "Lab Fees safe code", "Mission 5 Code", "0420"] {
        check(ask(text).first?.detail.contains("0420") == true, "local question includes exact door code for \(text)")
    }
    check(ask("Welchen Code brauche ich jetzt?").first?.detail.contains("0420") == true, "current code beats an unrelated next-step recommendation")
    check(ask("Fleeca safe in Ocean Beach", data: data).first?.markerID?.hasPrefix("map-native_keypad_safes-") == true,
          "a specific branch outranks bank-wide examples in English")
    check(ask("Fleeca Safe in Ocean Beach").first?.markerID?.hasPrefix("map-native_keypad_safes-") == true,
          "a place name is not automatically a story title")
    check(ask("Mission Ocean Beach").first?.id == m(60).id, "an explicit mission title still finds the story")
    check(ask("Mission 999 Code").isEmpty, "no unrelated code for an invalid mission number")
    check(ask("Meine Safe-Codes").isEmpty, "an empty personal list never falls back to generic combinations")
    check(ask("What is the code for the Kingpin Bowling safe?", data: data).first?.detail.contains("0300") == true, "named safe outranks active mission")
    check(ask("Wie funktioniert ein Quantencomputer?").isEmpty, "no invented answer to unsupported questions")
    check(ask("Passwort Laptop").first?.detail.contains("Königin") == true && ask("Laptop password", data: data).first?.detail.contains("Queen") == true, "language-specific laptop choices without a mission name")
    check(ask("0612").first?.detail.contains("Präsident") == true && ask("Computer Passwort").first?.exactText == true, "computer selection is shown verbatim and keeps the initial zero")
    check(ask("92665").first?.markerID == "map-garages-native_activity_location_6edea84d", "garage code resolves to the actual garage")
    check(ask("Fundsachen in Mission 54").first?.detail.contains("KZ-59") == true, "named mission returns specific loot")
    check(ask("Easter Eggs Mission 34").first?.markerID?.contains("vanessas_gift") == true, "named mission returns its linked Easter egg")
    check(ask("7304").first?.detail.contains("Tallaloko") == true && ask("092319").first?.detail.contains("Spiderweb") == true,
          "side doors and clue-only combinations give context")
    check(index.search("0612").flatMap(\.hits).contains { $0.route == .item("optional-project-rumba-brainwashing") }, "numeric lookup indexes mission-only codes")
    check(index.search("0502").flatMap(\.hits).contains { $0.markerID?.contains("b71b4a233545371e") == true },
          "the reported variant is searchable even for a dynamic safe")
    check(!index.search("06959").flatMap(\.hits).contains { $0.detail?.contains("0695") == true }, "typo matching never changes a combination")
    let codes = CodeBook(data: de)
    let safes = data.points[MapLayerInfo.safes] ?? []
    check(safes.allSatisfy { pin in
        let publicCodes = pin.codeOptions(personal: nil)
        let withPersonal = pin.codeOptions(personal: "0007")
        return publicCodes.joined(separator: " / ") == (pin.code ?? "") &&
            publicCodes.allSatisfy(Profile.validCode) && withPersonal.first == "0007" &&
            Set(withPersonal).count == withPersonal.count && Set(withPersonal) == Set(publicCodes + ["0007"])
    }, "copy one combination at a time for every safe, keeping leading zeros and personal codes")
    let options = safes.first { $0.code?.contains("0541") == true }
    check(options?.codeOptions(personal: "0541") == ["0541", "2155", "8794", "1641", "3652"],
          "a personal code already on the list appears first and only once")
    func book(_ scope: CodeBook.Scope, _ text: String = "") -> [CodeBook.Row] {
        codes.results(scope: scope, query: text, play: Playthrough(data: de, profile: player), hideFound: false)
    }
    check(Set(codes.rows.map(\.id)).count == codes.rows.count && book(.safes).count == 62, "code reference has no duplicate rows and starts with all 62 configured, possible and reported safes")
    check(book(.fixed).count == 37 && book(.possible).count == 11 && book(.dynamic).count == 46 && book(.unknown).count == 32 && book(.none).count == 273, "filters separate fixed, variable and unconfigured combinations")
    check(book(.mission).first?.id == m(5).id && book(.safes, "Königin").contains { $0.id == m(34).id }, "active guide comes first and device names are searchable")
    check(book(.all, "3101").first?.report?.id == "report-olympian" && ask("9790").first?.route != nil && ask("9790").first?.markerID == nil, "reports with no reliable coordinates never create a waypoint")
    check(book(.own).isEmpty && book(.all, "06959").isEmpty, "no personal codes by default or partial number matches")
    let personal = data.points[MapLayerInfo.safes]!.first { $0.codeStatus == "dynamic" }!.id!
    let single = ShownMarkers(own: ["keypad_doors"], focus: .stops([personal], selected: personal), data: data)
    check(single.layers.isEmpty && single.single.isEmpty,
          "a single result has only the unclustered focus pin without unrelated map layers")
    let code = "000039"
    player.safeCodes[personal] = code
    check(ask("Meine Safe-Codes").map(\.markerID) == [personal] && ask("My safe codes", data: data).map(\.markerID) == [personal],
          "direct questions about saved combinations respect the profile")
    check(book(.own).map(\.id) == [personal] && book(.all, code).first?.id == personal, "own combinations are only resolved for the current player")
    check(book(.safes).count == 63 && book(.safes).first?.id == personal, "the code list includes a personal combination even on a variable safe")
    check(index.search(code, personal: player.safeCodes).first?.hits.first?.markerID == personal, "code search is profile specific")
    check(index.search(code).flatMap(\.hits).allSatisfy { $0.markerID != personal }, "the index stores no private combinations")
    let privateAnswer = ask(code)
    check(privateAnswer.first?.markerID == personal && privateAnswer.first?.privateCode == true, "personal code locates only its own marker")
    check(!AskFacts.prompt(state: "", facts: privateAnswer, question: "safe").contains(code), "private combinations never enter model facts")
    check(ask("Was verpasse ich vor Mission 20?").contains { $0.id == "miss-balcony-meditation" }, "ask selects a named deadline")
    check(ask("Was verpasse ich in dieser Mission?").map(\.id) == ask("Was verpasse ich vor Mission 5?").map(\.id),
          "the active deadline question uses the same mission as the guide")
    check(data.missions.allSatisfy { mission in
        ask("Mission #\(mission.number)").first?.route == .mission(mission.id)
    }, "every numbered story mission has a direct local answer")

    print("personal routes")
    let alley = [CGPoint(x: 1, y: 0), CGPoint(x: -2, y: 0), CGPoint(x: 3, y: 0), CGPoint(x: 4, y: 0)]
    check(ChapterPlan.visitOrder(from: .zero, points: alley, deadlines: [9, 9, 9, 9]) == [1, 0, 2, 3],
          "the shorter complete route can start further away than the nearest stop")
    check(ChapterPlan.visitOrder(from: .zero, points: alley, deadlines: [9, 9, 1, 1]) == [2, 3, 0, 1],
          "earlier deadlines take priority over a shorter trip")
    // Independent exhaustive check for an open tour with ties, urgent stops and a distant start.
    func brute(_ points: [CGPoint], _ deadlines: [Int], from here: CGPoint, left: Set<Int>) -> Double {
        guard let due = left.map({ deadlines[$0] }).min() else { return 0 }
        return left.filter { deadlines[$0] == due }.map { i in
            StoryRoute.distance(here, points[i]) + brute(points, deadlines, from: points[i], left: left.subtracting([i]))
        }.min()!
    }
    let testStops = [CGPoint(x: 4, y: 8), CGPoint(x: -2, y: -7), CGPoint(x: 3, y: 4),
                     CGPoint(x: 0, y: -4), CGPoint(x: -7.5, y: 3), CGPoint(x: 9, y: -1)]
    let origin = CGPoint(x: 20, y: 4)
    for due in [[3, 3, 3, 3, 3, 3], [4, 4, 5, 3, 5, 3], [6, 5, 4, 3, 2, 1]] {
        let path = ChapterPlan.visitOrder(from: origin, points: testStops, deadlines: due)
        let locations = [origin] + path.map { testStops[$0] }
        let length = zip(locations, locations.dropFirst()).reduce(0.0) { $0 + StoryRoute.distance($1.0, $1.1) }
        let best = brute(testStops, due, from: origin, left: Set(testStops.indices))
        check(Set(path).count == 6 && path.map { due[$0] } == due.sorted() && abs(best - length) < 0.00001,
              "planner matches exhaustive route comparison for \(due)")
    }
    let repeated = Array(repeating: CGPoint.zero, count: 12)
    check(ChapterPlan.visitOrder(from: .zero, points: repeated, deadlines: Array(repeating: 3, count: 12)) == Array(0..<12),
          "twelve overlapping pins are each visited once in stable order")
    check(ChapterPlan.visitOrder(from: .zero, points: [], deadlines: []).isEmpty,
          "an empty selection has no legs")
    go(26)
    let secret = ChapterPlan(play: play, focus: .secrets, radius: 3000, limit: 3)
    check(secret.stops.count == 3 && secret.stops.allSatisfy { $0.marker.layer.group == "easter_eggs" }, "short Easter egg trip")
    check(secret.distance > 0 && secret.distance.isFinite, "trip reports straight-line distance")
    store.setSafeCode(code, for: personal, data: data)
    let savePin = data.marker(personal)!
    let home = MapSpot(x: savePin.point.x, y: savePin.point.y, label: "Start")
    let around = ChapterPlan(play: play, from: home, focus: .codes, radius: 5)
    check(around.stops.contains { $0.id == personal } && play.codeText(for: savePin).contains(code), "self-entered code in a route")
    for stop in secret.stops { store.toggleSavedPlace(stop.id) }
    let saved = ChapterPlan(play: play, focus: .saved, radius: 40_000, limit: 12)
    let route = saved.stops.map(\.id)
    check(route.count == 4 && route.allSatisfy { store.active.savedPlaces.contains($0) || $0 == personal }, "saved trip contains only personal destinations")
    store.startTrip(route + route + ["map-invalid"], data: data)
    check(ChapterTrip(play: play).ids == route, "unknown and duplicate trip pins ignored")
    check(AskFacts(play: play).facts(topic: .next, question: "").map(\.id) == ["trip"], "a running trip takes priority over a new suggestion")
    store.startMission(play.nextMissions.first!, data: data)
    check(AskFacts(play: play).facts(topic: .next, question: "").map(\.id) == ["guide"], "the current guide takes priority over the trip")
    store.stopMission()
    let firstPin = data.marker(route[0])!
    store.toggle(firstPin.point, layer: firstPin.layer, data: data)
    let remaining = ChapterTrip(play: play)
    check(remaining.positionText(of: route[1]) == ui("Stop %lld of %lld", 2, 4) && remaining.positionText(of: "absent") == nil,
          "the map and spoken stop number keep the same position after finding an earlier stop")
    check(remaining.ids == route && remaining.remaining == Array(route.dropFirst()) && remaining.next(after: route.last) == route[1], "the route stays stable, wraps and skips found places")
    store.undoable("skip") { store.skipStop(route[1]) }
    check(ChapterTrip(play: play).ids.count == 3 && !play.isFound(data.marker(route[1])!.point), "skipping never checks a pin")
    store.undoLast()
    check(ChapterTrip(play: play).ids == route, "skipping can be undone")
    let exported = try store.exportFile()
    let preview = try store.previewImport(exported)
    check(preview.active.tripIDs == route && preview.active.savedPlaces == store.active.savedPlaces, "restore preview preserves order and bookmarks")
    let id = store.activeID
    store.addProfile(named: "tester")
    check(ChapterTrip(play: play).ids.isEmpty && play.personalPlaces.isEmpty, "no cross-profile trip or private codes")
    store.select(id)
    store.currentChapter = 3
    check(ChapterTrip(play: play).ids.isEmpty && play.personalPlaces.count == 4, "chapter change ends trip but keeps saved places")
    store.reset()
    let during = m(68)
    let path = play.path(to: during)
    let plan = play.projectedPosition(path, starting: during)
    store.catchUp(path, data: data, starting: during)
    check(store.active == plan.profile && play.isDone(m(67).id) && !play.isDone(during.id) && play.activeMission?.id == during.id, "position preview and current mission import agree")
    check(!play.isDone(m(46).id), "selecting an active mission leaves unrelated branches open")
    store.catchUp([m(46)], data: data)
    check(play.isDone(m(46).id) && play.activeMission?.id == during.id, "adding an earlier branch preserves the current guide")
    store.catchUp([during], data: data)
    check(play.activeMission == nil && store.active.activeMissionID == nil, "completing the current mission dismisses its guide")

    let mapLayers = data.map!.defaultLayers
    let field = MarkerField(play: play, shown: ShownMarkers(own: mapLayers, focus: nil, data: data), hideFound: false)
    let expected = mapLayers.compactMap { data.points[$0]?.count }.reduce(0, +)
    for zoom in MapZoom.steps {
        var total = 0, groups = 0
        field.forEach(in: CGRect(x: 0, y: 0, width: 1, height: 1), zoom: zoom) { node in
            groups += 1
            total += Int(node.count)
        }
        check(total == expected && groups > 0, "map clustering at zoom \(zoom) keeps \(total) points in \(groups) groups")
    }
}
