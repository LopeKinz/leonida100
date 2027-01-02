import Foundation
var failures = 0
func check(_ ok: @autoclosure () -> Bool, _ what: String, line: Int = #line) { if ok() { print("  ok  ", what) } else { failures += 1; print("  FAIL", what, "(line \(line))") } }
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let data = try GameData(directory: dir) { try Data(contentsOf: dir.appendingPathComponent($0)) }
let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("leonida-test-\(UUID().uuidString)", isDirectory: true)
try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
let file = sandbox.appendingPathComponent("progress.json")

@MainActor func run() throws {
    let store = ProgressStore(fileURL: file)
    var play: Playthrough { Playthrough(data: data, profile: store.active) }
    print("fresh profile")
    check(play.nextMissions.map(\.number) == [1], "only the prologue can be started")
    check(play.overall == 0 && play.earnedTrophies == 0, "0 percent, no trophies")
    check(play.openSideQuests.isEmpty, "no side quests in the prologue")

    print("walk through the whole story")
    var finished: [Int] = [], guardCount = 0
    while let next = play.nextMissions.first, guardCount < 200 {
        guardCount += 1
        store.toggle(next, data: data)
        if let c = store.completedChapter {
            finished.append(c)
            check(store.currentChapter == min(5, c + 1), "chapter follows the tick at the boundary of \(c)")
            store.dismissChapterNotice()
        }
    }
    check(guardCount == 91, "91 missions reachable one after the other (\(guardCount))")
    check(finished == [0, 1, 2, 3, 4, 5], "chapters finish in order \(finished)")
    check(play.isComplete(data.category("story")!), "story category complete")
    check(abs(play.overall - 0.5) < 1e-9, "story alone is 50 % (\(play.overall))")
    check(data.trophies.trophies.filter { $0.autoEarn?.missions != nil }.allSatisfy(play.isEarned), "all story trophies earned automatically")

    print("chapter 1 state")
    store.reset(); store.currentChapter = 1
    for m in data.missions.prefix(19) { store.toggle(m, data: data) }
    check(play.nextMissions.map(\.name) == ["Tourist Trap"], "next is Tourist Trap")
    check(play.endsChapter(data.mission("m20-tourist-trap")!), "Tourist Trap ends the chapter")
    print("     lost by starting:", play.lost(byStarting: data.mission("m20-tourist-trap")!).map(\.id))
    print("     deadlines:", play.deadlines.map(\.id))
    print("     side quests:", play.openSideQuests.map(\.title))
    check(play.deservesBackupSave(data.mission("m20-tourist-trap")!), "deserves a backup save")

    print("undo, counters, persistence")
    let c0 = store.active
    store.undoable("Tourist Trap done") { store.toggle(data.mission("m20-tourist-trap")!, data: data); store.currentChapter = 2 }
    check(store.undo != nil && store.currentChapter == 2, "undo offered")
    store.undoLast(); check(store.active == c0 && store.undo == nil, "undo restores ticks, counter and chapter")
    let vault = data.items(in: "vaults")[0]
    store.toggle(vault, data: data); check(store.active.counts["vaults"] == 1 && store.active.counts["bankjobs"] == 1, "a vault also counts as a bank job")
    store.toggle(vault, data: data); check(store.active.counts["vaults"] == 0 && store.active.counts["bankjobs"] == 0, "and is taken back in both")
    let veh = data.category("vehicles")!; store.setCount(9999, for: veh); check(store.active.counts["vehicles"] == veh.total, "counter is clamped to the total")
    store.setCount(-5, for: veh); check(store.active.counts["vehicles"] == 0, "and to zero")
    store.addProfile(named: "Second"); check(store.profiles.count == 2 && store.active.name == "Second" && store.active.checked.isEmpty, "new profile is active and empty")
    store.flush()
    let again = ProgressStore(fileURL: file); check(again.profiles == store.profiles.map { var p = $0; p.created = again.profiles.first { $0.id == p.id }!.created; return p } && again.activeID == store.activeID, "reload from disk is identical")
    let export = try store.exportFile(); store.delete(store.activeID); check(store.profiles.count == 1, "profile deleted")
    do {
        let local = store.active
        var incoming = local
        incoming.checked = ["new-tick"]
        let added = Profile(name: local.name)
        let url = file.deletingLastPathComponent().appendingPathComponent("review-\(UUID()).json")
        try ProgressFile(activeID: added.id, profiles: [incoming, added]).encoded(readable: true).write(to: url)
        let preview = try store.previewImport(url)
        check(store.active == local && store.profiles.count == 1 && preview.active.id == added.id, "reviewing a backup does not change the active playthrough")
        check(preview.changes[0].removed == local.checked.count && preview.changes[0].added == 1 && preview.changes[1].previousName == nil, "backup compares ticks by profile id, even with identical names")
        check(Set(preview.changes.map(\.name)).count == 2 && preview.active.name == local.name, "two identical backup names are distinguished without modifying the saved names")
    }
    let n = try store.importFile(export); check(n == 2 && store.profiles.count == 2, "import restores both profiles")
    store.flush(); try Data("broken".utf8).write(to: file); let rescued = ProgressStore(fileURL: file); rescued.flush()
    check(rescued.profiles.count == 1 && (try! FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)).contains { $0.contains("unreadable") && $0.hasPrefix(file.deletingPathExtension().lastPathComponent) }, "unreadable file is kept aside")

    try testBackups(data, in: sandbox)
    try testMissionPartBackups(data, in: sandbox)
    testAskMissionParts(data)
    print("map markers and lists")
    store.select(store.profiles[0].id); store.reset()
    let flamingo = data.item("flamingos-flamingo-10")!, marker = data.markers(of: flamingo).first!
    check(marker.point.images?.count == 1, "a flamingo has a photo")
    store.toggle(marker.point, layer: marker.layer, data: data)
    check(play.isDone(flamingo.id) && store.active.counts["flamingos"] == 1 && play.isFound(marker.point), "ticking the marker ticks the entry and its counter")
    store.toggle(flamingo, data: data); check(!play.isFound(marker.point) && store.active.counts["flamingos"] == 0, "and back")
    let set = data.items(in: "cards").first { $0.layers?.count == 1 }!, cards = data.points[set.layers![0]]!, layer = data.layer(set.layers![0])!
    for (n, c) in cards.enumerated() { store.toggle(c, layer: layer, data: data); if n == cards.count - 2 { check(!play.isDone(set.id), "card set still open with one card missing") } }
    check(play.isDone(set.id) && store.active.counts["cards"] == 1, "last card completes the set \(set.title) (\(cards.count) cards)")
    store.toggle(cards[0], layer: layer, data: data); check(!play.isDone(set.id) && store.active.counts["cards"] == 0, "taking one back reopens it")
    store.toggle(cards[0], layer: layer, data: data); for c in cards { store.toggle(c, layer: layer, data: data) }
    store.toggle(set, data: data); store.toggle(cards[0], layer: layer, data: data)
    check(play.isDone(set.id) && store.active.counts["cards"] == 1, "a set ticked as a whole stays ticked when one card is found")
    store.toggle(cards[0], layer: layer, data: data); store.toggle(set, data: data)
    store.undoable("x") { store.toggle(set, data: data) }; check(store.undo != nil, "a tick offers undo")
    store.setCount(3, for: data.category("cards")!); check(store.undo == nil, "another change withdraws the undo")
    let odd = try JSONDecoder().decode(Profile.self, from: Data(#"{"name":"x","counts":{"a":-9223372036854775808},"currentChapter":-4}"#.utf8))
    check(odd.counts["a"] == 0 && odd.currentChapter == 0, "absurd numbers in a file are corrected")
    store.setCount(0, for: data.category("cards")!); store.toggle(set.id); store.currentChapter = 0
    let roof = data.items(in: "hoops").first { ($0.amount ?? 1) > 1 }!; store.toggle(roof, data: data)
    check(store.active.counts["hoops"] == roof.amount, "\(roof.title) counts \(roof.amount!) hoops")
    check(data.items(in: "hoops").reduce(0) { $0 + ($1.amount ?? 1) } == 100, "the hoop list adds up to 100")
    let range = data.items(in: "shooting")[0], hosts = data.markers(of: range); check(hosts.count == 1 && data.item(of: hosts[0].point) == nil, "a shooting range marker belongs to no single challenge")
    check(data.lazyFiles == ["map/wildlife.json"], "only wildlife is loaded later")
    let noPlace = data.checklist.categories.map { c in (c.id, data.items(in: c.id).filter { data.markers(of: $0).isEmpty && ($0.layers ?? []).isEmpty }.count, data.items(in: c.id).count) }.filter { $0.1 > 0 }
    print("     entries without a place:", noPlace.map { "\($0.0) \($0.1)/\($0.2)" }.joined(separator: ", "))

    print("position, backups, route")
    store.reset(); let far = data.mission("m44-boobie-time")!, way = play.path(to: far)
    store.undoable("caught up") { store.catchUp(way, data: data) }
    check(play.isDone(far.id) && store.currentChapter == 3 && way.allSatisfy { play.isDone($0.id) } && store.active.counts["story"] == way.count, "catch up to \(far.name): \(way.count) missions, chapter 3")
    check(data.missions(in: 1).allSatisfy { play.isDone($0.id) } && data.missions(in: 2).allSatisfy { play.isDone($0.id) }, "earlier chapters are complete")
    print("     next now:", play.nextMissions.map(\.name))
    store.undoLast(); check(play.storyDone == 0 && store.currentChapter == 0, "catch up can be undone")
    store.catchUp(play.path(to: data.missions(in: 1).last!), data: data); check(store.currentChapter == 2, "finishing a chapter by catching up moves on to the next"); store.reset()
    let track = data.layer("native_racing_venue_ambrosia_raceway")!, races = store.active.counts["races"] ?? 0
    check(data.album(track) == nil, "a race track is no album"); if let p = data.points[track.key]?.first { store.toggle(p, layer: track, data: data) }; check((store.active.counts["races"] ?? 0) == races, "finding a track wins no race")
    check(data.items(in: "cards").contains { ($0.layers ?? []).count == 1 && data.layer($0.layers![0]).flatMap(data.album)?.id == $0.id }, "card albums still follow their layer")
    check(store.backups().contains { $0.reason == "before catch up" } && store.backups().count <= 8, "backups: \(store.backups().map(\.reason))")
    check(data.route.stops.count == 6 && data.route.legs.count == 5, "story road has 6 stops and 5 legs")
    for p in [0.0, 0.5, 1.0, 1.86, 4.99, 5.0, 6.0] { let c = data.route.cut(at: p); check(c.position != nil && (0...1).contains(c.position!.point.x), "road position at \(p)") }
    let start = data.route.cut(at: 2.0).position!.point, motel = data.route.stops[2].point; check(StoryRoute.distance(start, motel) < 0.01, "progress 2.0 is the Starlet Motel")
    let cam = MapCamera.fitting([CGPoint(x: 0.4, y: 0.4), CGPoint(x: 0.6, y: 0.5)], in: CGSize(width: 400, height: 800), insets: (100, 20, 300, 20), zoom: 9...14)
    let q1 = cam.screen(0.4, 0.4, in: CGSize(width: 400, height: 800)), q2 = cam.screen(0.6, 0.5, in: CGSize(width: 400, height: 800)); check(q1.x >= 19 && q2.x <= 381 && q1.y >= 99 && q2.y <= 501, "fitting camera keeps both points in the free area")
    let back = cam.map(q1, in: CGSize(width: 400, height: 800)); check(abs(back.x - 0.4) < 1e-9, "screen to map and back")

    print("deadlines without an exact mission")
    store.reset(); let sunset = data.mission("m83-sunset") ?? data.missions(in: 4).first(where: play.endsChapter)!
    store.catchUp(play.path(to: data.mission(before: sunset)!), data: data)
    let party = data.missable("miss-eddie-party")!
    store.toggle(data.missable("miss-pool-day")!, data: data)
    check(!play.isGone(party) && play.lost(byStarting: sunset).contains { $0.id == party.quests![0] }, "Eddie's party ends with \(sunset.name)")
    store.toggle(sunset, data: data)
    check(play.isGone(party) && store.currentChapter == 4 && !play.deadlines.contains { $0.id == party.quests![0] }, "and is gone after it, in the same chapter")
    check(play.leftBehind(in: 1...1).contains { $0.id == "miss-balcony-meditation" }, "setting the position lists the balcony as left behind: \(play.leftBehind(in: 0...4).count) entries")
    check(play.leftBehind(in: 0...4).count == Set(play.leftBehind(in: 0...4).map(\.id)).count, "each once")
    store.setCount(3, for: data.category("story")!); store.toggle(sunset, data: data)
    check(store.active.counts["story"] == play.storyDone, "the story counter follows the ticks")

    print("markers that became entries")
    store.reset(); let owned = data.items(in: "flamingos").first { ($0.points ?? []).count == 1 && data.entry(ofMarker: $0.points![0])?.id == $0.id }!
    store.toggle(owned.points![0]); store.adoptMarkerTicks(data)
    check(store.active.checked == [owned.id] && store.active.counts["flamingos"] == 1, "a tick made on the map moves to the entry and counts once")
    store.adoptMarkerTicks(data); check(store.active.counts["flamingos"] == 1, "only once"); store.toggle("map-unknown"); store.adoptMarkerTicks(data)
    check(store.active.checked.contains("map-unknown"), "other marker ticks stay")

    let hoops = data.category("hoops")!, singles = data.items(in: "hoops").filter { $0.points?.count == 1 && ($0.amount ?? 1) == 1 }.prefix(5)
    store.reset(); store.setCount(50, for: hoops); for hoop in singles { store.toggle(hoop.points![0]) }; store.undoable("x") { store.toggle("map-unknown") }
    store.adoptMarkerTicks(data)
    check(store.active.counts["hoops"] == 50 && singles.allSatisfy { play.isDone($0.id) }, "a counter raised by hand is not raised a second time")
    check(store.undo == nil && store.backups().contains { $0.reason == "before new map data" }, "undo is withdrawn, a backup is there")
    store.reset(); for hoop in singles { store.toggle(hoop.points![0]) }; store.adoptMarkerTicks(data); check(store.active.counts["hoops"] == 5, "without that it counts the finds")
    store.reset(); let court = data.items(in: "hoops").first { $0.points?.count == $0.amount && ($0.amount ?? 1) > 1 }!; store.toggle(court.points![0]); store.adoptMarkerTicks(data)
    check(!play.isDone(court.id), "one of \(court.amount!) hoops is not the whole court")
    for id in court.points!.dropFirst() { store.toggle(id) }; store.adoptMarkerTicks(data); check(play.isDone(court.id) && store.active.counts["hoops"] == court.amount, "all of them are")
    store.reset(); let magazine = data.items(in: "mags").first { ($0.points ?? []).count > 3 }!; store.toggle(magazine.points![2]); store.adoptMarkerTicks(data)
    check(play.isDone(magazine.id) && store.active.counts["mags"] == 1 && data.markers(of: magazine).allSatisfy { play.isFound($0.point) }, "one copy of \(magazine.title) is enough")
    let otherFile = FileManager.default.temporaryDirectory.appendingPathComponent("leonida-test-\(UUID().uuidString).json"), other = ProgressStore(fileURL: otherFile)
    for hoop in singles { other.toggle(hoop.points![0]) }; try store.importFile(try other.exportFile())
    check(store.profiles.first { $0.id == other.activeID }?.counts["hoops"] == 5, "ticks of an imported older backup are matched right away"); store.delete(other.activeID); store.select(store.profiles[0].id)

    print("missed")
    let bell = data.item("optional-ring-the-bell")!, swamped = data.mission("m17-swamped")!, optional = data.category("optional")!
    func ids(_ deadlines: [Playthrough.Deadline]) -> [String] { deadlines.map(\.id) }
    func canReopen(_ item: Item) -> Bool { play.outcome(item) == .missed && !play.isClosed(item) }
    func canReopen(_ missable: Missable) -> Bool { play.outcome(missable) == .missed && !play.isClosed(missable) }
    func listed(_ filter: CategoryFilter) -> Set<String> {
        Set(CategoryLister(play: play, category: optional).groups(filter: filter, query: "").flatMap(\.entries).map(\.id))
    }
    store.reset(); store.catchUp(Array(data.missions.prefix { $0.number < swamped.number }), data: data)
    check(play.nextMissions.first?.id == swamped.id && ids(play.deadlines).contains(bell.id) && ids(play.lost(byStarting: swamped)).contains(bell.id), "before Swamped the bell can still be missed")
    check(play.outcome(bell) == .open && play.canBeMissed(bell) && !canReopen(bell) && listed(.open).contains(bell.id), "and is open")
    let overall = play.overall, count = play.count(optional)
    store.setMissed([bell.id], true)
    check(play.outcome(bell) == .missed && canReopen(bell) && !play.isPast(bell), "marked as missed, can be taken back")
    check(!ids(play.deadlines).contains(bell.id) && !ids(play.lost(byStarting: swamped)).contains(bell.id) && !play.deservesBackupSave(swamped), "Now and the mission no longer warn about it")
    check(!listed(.open).contains(bell.id) && listed(.missed).contains(bell.id) && !listed(.done).contains(bell.id) && listed(.all).contains(bell.id), "the list shows it under Missed")
    check(play.overall == overall && play.count(optional) == count, "it counts for nothing")
    store.setMissed([bell.id], false); check(play.outcome(bell) == .open && ids(play.deadlines).contains(bell.id), "taken back it is open again")
    store.setMissed([bell.id], true); store.toggle(bell, data: data)
    check(play.outcome(bell) == .done && store.active.missed.isEmpty && play.count(optional) == count + 1, "a tick wins over missed")
    store.toggle(bell, data: data); check(play.outcome(bell) == .open && play.count(optional) == count, "and leaves nothing behind")
    store.toggle(swamped, data: data)
    check(play.outcome(bell) == .missed && !canReopen(bell) && store.active.missed.isEmpty, "Swamped done: missed without a mark, so there is none to take back")
    check(listed(.missed).contains(bell.id) && !listed(.open).contains(bell.id), "also in the list")
    store.setMissed([bell.id], true); check(!canReopen(bell), "a mark on top changes nothing")
    let counts = [listed(.open), listed(.done), listed(.missed)]
    check(counts.reduce(0) { $0 + $1.count } == data.items(in: "optional").count && counts[0].isDisjoint(with: counts[2]), "every side quest is under exactly one filter: \(counts.map(\.count))")
    let before = store.active; store.undoable("x") { store.setMissed(["optional-clock-out"], true) }; check(store.undo != nil && store.active != before, "marking can be undone")
    store.undoLast(); check(store.active == before, "and undo restores everything")

    store.reset(); store.currentChapter = 1
    let rum = data.item("optional-get-shirley-s-rum")!, scooter = data.item("optional-steal-the-scooter")!, errands = data.missable("miss-shirley-errands")!
    store.setMissed([rum.id], true)
    check(play.outcome(scooter) == .missed && play.missedPart(before: scooter)?.id == rum.id && !canReopen(scooter), "without the rum there is no scooter job")
    check(play.outcome(errands) == .missed && canReopen(errands), "so Shirley's errands are missed as a whole")
    store.setMissed(play.quests(of: errands).map(\.id), false); check(play.outcome(rum) == .open && play.outcome(scooter) == .open && play.outcome(errands) == .open, "taking them back opens both")
    store.setMissed(play.quests(of: errands).map(\.id), true); store.setMissed([rum.id], false)
    check(play.outcome(errands) == .open && !canReopen(errands) && play.outcome(scooter) == .missed, "only the rum taken back: the errands can be done or missed again"); store.setMissed([scooter.id], false)
    store.toggle(rum, data: data); check(play.outcome(errands) == .open && play.outcome(scooter) == .open, "rum done, scooter open: errands open")
    store.setMissed([scooter.id], true); check(play.outcome(errands) == .missed && play.outcome(rum) == .done, "scooter missed: errands missed, the rum stays done")
    store.setMissed(play.quests(of: errands).map(\.id), true); check(play.outcome(rum) == .done, "marking the whole does not take the rum away")

    store.reset(); store.catchUp(play.path(to: data.mission("m44-boobie-time")!), data: data)
    let yago = data.missable("miss-race-yago")!, brother = data.item("optional-brother-to-brother")!
    store.toggle(data.item("optional-bumper-to-bumper")!, data: data)
    check(play.outcome(yago) == .open && ids(play.deadlines).contains(yago.quests![0]), "Yago's race has no mission that ends it before the chapter does")
    store.setMissed(yago.quests!, true)
    check(play.outcome(yago) == .missed && canReopen(yago) && play.outcome(brother) == .missed && !ids(play.deadlines).contains(yago.quests![0]), "marked by hand it is gone, and his next job with it")

    store.setMissed(yago.quests!, false); store.toggle(data.item("optional-bumper-to-bumper")!, data: data); store.setMissed(["optional-bumper-to-bumper"], true)
    check(play.outcome(yago) == .missed && !canReopen(yago), "missed because of the part before it: nothing to take back here")

    store.reset(); store.catchUp(play.path(to: data.mission("m18-don-gone")!), data: data)
    let revolver = data.missable("miss-donnie-revolver")!, balcony = data.missable("miss-balcony-meditation")!, spot = data.item(balcony.quests![0])!
    check(play.outcome(revolver) == .missed && ids(play.leftBehind(in: 1...1)).contains(revolver.id), "Don Gone done: the revolver is missed and left behind")
    let place = data.markers(of: spot)[0].point, near = MapSpot(x: place.x, y: place.y, label: ""), open = play.openSpots(near: near)
    store.setMissed([spot.id], true)
    check(play.outcome(balcony) == .missed && play.outcome(at: place) == .missed && play.openSpots(near: near) == open - 1, "the balcony is missed on Now, in its list and on the map, where it no longer waits")
    check(!play.canBeMissed(data.item("flamingos-flamingo-10")!), "a flamingo cannot be missed")
    let hint = "todo-m18-don-gone-x"; store.setMissed([hint], true); check(play.outcome(ofHint: hint) == .missed, "a hint keeps what the player says")
    store.toggle(hint); check(play.outcome(ofHint: hint) == .done && !store.active.missed.contains(hint), "until it is ticked")
    store.flush(); let kept = ProgressStore(fileURL: file); check(kept.active.missed == store.active.missed && !kept.active.missed.isEmpty, "missed survives a restart")
    let old = try JSONDecoder().decode(Profile.self, from: Data(#"{"name":"x","checked":["a"]}"#.utf8)); check(old.missed.isEmpty, "a file of an older build has none")
    let both = try JSONDecoder().decode(Profile.self, from: Data(#"{"name":"x","checked":["a"],"missed":["a","b"]}"#.utf8)); check(both.missed == ["b"], "in both: the tick wins")
    store.reset(); check(store.active.missed.isEmpty, "a reset clears it")

    print("nothing ahead gives the story away")
    func arrive(at id: String) { let mission = data.mission(id)!; store.reset(); store.currentChapter = mission.chapter; for m in play.path(to: mission) where m.id != id { store.toggle(m, data: data) } }
    let charts = data.choices.flowcharts, last = charts.first { $0.chapter == 5 }!
    let endings: Set = ["TOWER", "DT", "ET1", "ET2", "DS", "E1", "E2", "EB", "EG", "EF"], custody: Set = ["PRE", "DB", "DM", "BR", "SW"]
    arrive(at: "m85-bird-in-the-hand"); check(play.hiddenNodes(in: last) == endings.union(custody).union(["D87", "R87A", "R87B"]), "Chapter 5 begins: its missions can be read, no decision and no ending")
    arrive(at: "m87-vc-baby"); check(play.hiddenNodes(in: last) == endings.union(custody), "VC Baby is next: only its own decision has opened")
    arrive(at: "m90-protective-custody"); check(play.hiddenNodes(in: last) == endings, "Protective Custody is next: how it can end is still hidden")
    check(data.decisions(in: 5).filter(play.hasReached).map(\.mission) == ["VC Baby", "Protective Custody", "Protective Custody"], "the list of choices stops at the same place")
    arrive(at: "m91-the-end-of-the-road"); check(play.hiddenNodes(in: last).isEmpty && data.decisions(in: 5).allSatisfy(play.hasReached), "the last mission is next: everything is open")
    check(data.decisions(in: 5).last?.mission == "Tower path" && data.mission(of: data.decisions(in: 5).last!)?.number == 91, "a decision outside a mission follows the one before it")
    var early: [String] = []
    for mission in data.missions {
        arrive(at: mission.id)
        for chart in charts where chart.chapter <= play.chapter {
            let hidden = play.hiddenNodes(in: chart)
            early += chart.nodes.filter { node in !node.isMission && hidden.contains(node.id) != !play.hasReached(data.mission(of: node, in: chart)!) }.map(\.id)
            if chart.chapter < play.chapter && !hidden.isEmpty { early.append("chapter \(chart.chapter) from \(mission.name)") }
        }
        early += data.choices.decisions.filter { d in play.hasReached(d) && data.mission(d.missionId).map { !play.isDone($0.id) && !play.isReady($0) && $0.chapter >= play.chapter } == true }.map(\.id)
    }
    check(early.isEmpty, "at all 91 missions a sign opens with its mission, and past chapters are open \(early.prefix(5))")
    check(charts.allSatisfy { chart in chart.nodes.allSatisfy { $0.isMission || $0.mission != nil || $0.number.map { n in data.missions.contains { $0.number == n } } == true } }, "every sign knows its mission")
    store.reset(); check(data.choices.decisions.filter(play.hasReached).isEmpty && charts.allSatisfy(play.isAhead), "a new playthrough has reached no decision")
    store.currentChapter = 5
    check(charts.filter { $0.chapter < 5 }.allSatisfy { play.hiddenNodes(in: $0).isEmpty && !play.isAhead($0) } && data.choices.decisions.filter { $0.chapter < 5 }.allSatisfy(play.hasReached), "chapters left behind are open even without ticks")
    arrive(at: "m09-island-dreams"); let first = play.hiddenNodes(in: charts[0])
    check(first.isDisjoint(with: ["D8", "P8A", "D9", "R9A"]) && first.isSuperset(of: ["HOUSE", "D11", "R21"]), "Island Dreams is next: its own outcomes are open, Coming Home is not")
    arrive(at: "m62-company-cars"); check(play.hiddenNodes(in: charts.first { $0.chapter == 4 }!).isDisjoint(with: ["POOL", "D64", "R64", "D64b", "R64b"]), "Pool Day comes before Company Cars")
    arrive(at: "m53-company-property"); check(data.decisions(in: data.mission("m53-company-property")!).flatMap(\.options).count == 2 && !play.hasReached(data.decisions(in: data.mission("m58-hidden-charges")!)[0]), "the choice of Hidden Charges belongs to Hidden Charges")
    // A player can reach the chapter finale without ticking Caught Slipping.
    arrive(at: "m59-the-cartel-heist")
    check(!play.isDone("m46-caught-slipping"), "Caught Slipping is outside the prerequisite path to The Cartel Heist")
    for m in data.missions where (59...77).contains(m.number) { store.toggle(m, data: data) }
    check(play.chapter == 4, "an independent branch cannot hold the next chapter back")
    store.currentChapter = 3
    check(play.chapter == 3 && !play.isAhead(charts.first { $0.chapter == 4 }!) && data.decisions(in: 4).filter { !play.hasReached($0) }.map(\.mission) == ["Starting From Zero"], "the missions count, not the chapter")

    print("trophies that follow a counter")
    store.reset(); store.currentChapter = 5
    for (name, id, goal) in [("Cunning Stunts", "stunts", 250), ("Whip It Good", "vehicles", 100), ("Dime on the Dollar", "fence-bills", 250_000)] {
        let trophy = data.trophies.trophies.first { $0.name == name }!, category = data.category(id)!
        store.setCount(goal - 1, for: category); check(!play.isEarned(trophy), "\(name): not at \(category.amountText(goal - 1))")
        store.setCount(goal, for: category)
        let value = category.amountText(goal)
        let expected = AppLanguage.current == .de ? "\(category.name) · \(value) von \(value)" : "\(category.name): \(value) of \(value)"
        check(play.isEarned(trophy) && play.autoReason(trophy) == expected, "\(name): earned, “\(play.autoReason(trophy) ?? "-")”")
        store.setCount(0, for: category); check(!play.isEarned(trophy), "\(name): and lost again with the count")
    }

    print("what lies on the way")
    store.reset(); store.currentChapter = 1
    let hoop = data.item("hoops-hoop-8")!, yard = data.markers(of: hoop)[0].point, here = MapSpot(x: yard.x, y: yard.y, label: "")
    let around = play.openSpots(near: here); store.toggle(hoop, data: data)
    check(around > 1 && play.openSpots(near: here) == around - data.markers(of: hoop).count, "\(around) open spots around Jason's house, fewer once the hoop is done")
    store.setCount(90, for: data.category("hoops")!); let without = play.openSpots(near: here); store.reset(); store.currentChapter = 1
    check(without <= around - 1 && play.openSpots(near: here) == around, "hoops no longer count once 90 are done")
    let starts = data.missions.compactMap { m in m.location.map { (m.number, play.openSpots(near: $0)) } }
    store.currentChapter = 0; check(play.openSpots(near: here) == 0, "nothing to collect in the Prologue"); store.currentChapter = 1
    check(starts.count >= 65 && starts.contains { $0.1 > 0 }, "\(starts.count) missions with a start; open spots around them: \(starts.map(\.1).sorted())")

    print("markers that stand for several entries")
    store.reset(); let trials = data.items(in: "drones"), site = data.markers(of: trials[0])[0], hosted = data.items(at: site.point)
    check(hosted.count == 3 && data.item(of: site.point) == nil && hosted.map(\.id) == trials.filter { $0.points == trials[0].points }.map(\.id), "a drone site hosts its three trials, in list order")
    for (n, trial) in hosted.enumerated() { store.toggle(trial, data: data); check(play.isFound(site.point) == (n == 2), "found after trial \(n + 1): \(n == 2)") }
    check(store.active.counts["drones"] == 3, "and three count")
    let ticks = store.active.checked; store.toggle(site.point, layer: site.layer, data: data); check(store.active.checked == ticks, "the site has no tick of its own")
    let gold = data.item("racegold-boone-speedway-trial")!, grid = data.markers(of: gold)[0]
    check(data.item(of: grid.point)?.id == gold.id && data.items(at: grid.point).isEmpty, "the entry of the layer's own category owns a marker that others mention")
    let sets = data.checklist.categories.flatMap { data.items(in: $0.id) }.filter { $0.layers?.count == 1 && ($0.points ?? []).isEmpty && data.category(ofItem: $0.id)?.id != "races" }
        .compactMap { data.layer($0.layers![0]) }.filter { $0.collectible && !$0.isWildlife }
    check(sets.allSatisfy { layer in data.points[layer.key]!.allSatisfy { data.items(at: $0).isEmpty } }, "no list of members (\(Set(sets.map(\.key)).count) layers) contains such a marker")
    let quest = data.items(in: "optional").first { $0.points?.first?.hasPrefix("map-quest-") == true }!
    store.toggle(data.markers(of: quest)[0].point, layer: data.layer("side_quests")!, data: data)
    check(play.isDone(quest.id) && store.active.counts["optional"] == quest.amount ?? 1, "a side quest can be ticked on the map: \(quest.title)")

    print("live mission guide and chapter plan")
    store.reset()
    let lab = data.mission("m05-lab-fees")!
    store.startMission(lab, data: data)
    check(play.activeMission == nil && ChapterPlan(play: play).stops.isEmpty, "no locked guide or free roam in the prologue")
    arrive(at: lab.id)
    store.startMission(lab, data: data)
    let guide = MissionGuide(play)!
    check(!play.isDone(lab.id) && guide.linked.map(\.point.code).contains("0420"), "the active guide keeps the leading zero without completing the mission")
    print("language change during a mission")
    let de = try GameData(directory: dir, language: .de) { try Data(contentsOf: dir.appendingPathComponent($0)) }
    try testMissionParts(data, german: de, in: sandbox)
    testAskMissionParts(de)
    try testChapters(data, german: de, in: sandbox)
    try testPlayerGoals(data, german: de, in: sandbox)
    testAsk(data, german: de)
    testAskGlitches(data, german: de)
    try testGlitches(data, german: de)
    try testGlitchBackups(data, in: sandbox)
    testCodeContext(data, german: de)
    testProgressGoals(data, german: de)
    try testMissionFocus(data, german: de, in: sandbox)
    checkTripDestination(data) { check($0, $1) }
    testGuidePaths(data, german: de)
    let german = Playthrough(data: de, profile: store.active)
    check(de.category("story")?.name == "Storyfortschritt", "German categories loaded")
    check(de.missions.map(\.id) == data.missions.map(\.id), "mission IDs stay the same")
    check(zip(de.missions, data.missions).allSatisfy { $0.missables == $1.missables }, "stable save keys for mission hints")
    check(de.missions.allSatisfy { de.mission($0.id)?.trigger != data.mission($0.id)?.trigger }, "all story triggers available in German")
    check(german.activeMission?.id == lab.id && german.overall == play.overall && german.canRoam == play.canRoam, "same progress and active guide")
    check(german.nextMissions.map(\.id) == play.nextMissions.map(\.id), "language does not change story eligibility")
    check(MissionGuide(german)?.facts != guide.facts && MissionGuide(german)?.linked.map(\.point.code) == guide.linked.map(\.point.code), "translated hints with the same codes")
    check(de.points.allSatisfy { key, points in
        let source = data.points[key] ?? []
        return points.count == source.count && zip(points, source).allSatisfy { a, b in
            a.id == b.id && a.x == b.x && a.y == b.y && a.code == b.code && a.codeStatus == b.codeStatus
        }
    }, "all pin IDs, coordinates, code statuses and leading zeroes survive translation")
    check(de.checklist.categories.map(\.id) == data.checklist.categories.map(\.id), "stable category IDs across languages")
    check(de.checklist.categories.allSatisfy { de.items(in: $0.id).map(\.id) == data.items(in: $0.id).map(\.id) }, "all checklist item IDs are preserved")
    check(de.trophies.trophies.map(\.id) == data.trophies.trophies.map(\.id) && german.earnedTrophies == play.earnedTrophies, "same earned trophies")
    check(de.choices.decisions.flatMap(\.options).map(\.effects) == data.choices.decisions.flatMap(\.options).map(\.effects), "translated choices retain effect tags")
    check(de.text("new source text") == "new source text", "unknown future text falls back to English")
    let explicit = Set(guide.linked.compactMap(\.point.id))
    check(!guide.nearby.isEmpty && guide.nearby.flatMap(\.markers).allSatisfy {
        !explicit.contains($0.point.id!) && StoryRoute.distance($0.position, lab.location!.point) * MapDistance.metres <= 300
    }, "nearby finds are within 300 m and separate from mission pins")
    let backup = try store.exportFile()
    store.stopMission()
    check(play.activeMission == nil && !play.isDone(lab.id), "stopping a guide does not finish it")
    try store.importFile(backup)
    check(play.activeMission?.id == lab.id, "backup restores the guide")
    store.undoable("finished") { store.toggle(lab, data: data) }
    check(play.activeMission == nil, "finishing clears the active guide")
    store.undoLast()
    check(play.activeMission?.id == lab.id, "undo restores the active guide")
    arrive(at: "m32-afternoon-delight")
    let bowling = data.item("optional-hit-kingpin-bowling")!
    store.startMission(bowling, data: data)
    check(play.activeQuest?.id == bowling.id && MissionGuide(play)?.linked.contains { $0.point.code == "0300" } == true, "side jobs have their own guides and codes")
    let coded = ChapterPlan(play: play, from: MissionGuide(play)?.start, focus: .codes)
    check(!coded.stops.isEmpty && coded.stops.allSatisfy { $0.marker.point.code != nil }, "safe trip only offers known combinations")
    if let stop = coded.stops.first {
        store.toggle(stop.marker.point, layer: stop.marker.layer, data: data)
        check(!ChapterPlan(play: play, from: coded.start, focus: .codes).stops.contains { $0.id == stop.id }, "found safe drops out of the plan")
    }
    store.setMissed([bowling.id], true)
    check(play.activeQuest == nil, "missed quest stops the guide")
    arrive(at: swamped.id)
    let urgent = ChapterPlan(play: play)
    check(urgent.stops.first?.item?.id == bell.id, "Ring the Bell comes first before Swamped")
    check(urgent.stops.count <= 12 && Set(urgent.stops.map(\.id)).count == urgent.stops.count, "each pin is one stop")
    store.setMissed([bell.id], true)
    check(!ChapterPlan(play: play).stops.contains { $0.item?.id == bell.id }, "missed errands are skipped")
    for c in data.checklist.categories where c.id != "flamingos" { store.setCount(c.required, for: c) }
    store.setCount(99, for: data.category("flamingos")!)
    let remainingPlan = ChapterPlan(play: play, focus: .checklist, radius: 30000)
    check(remainingPlan.stops.count == 1 && remainingPlan.stops.first?.item?.id.hasPrefix("flamingos-") == true, "manual 99/100 leaves one flamingo in the plan")
    arrive(at: "m85-bird-in-the-hand")
    check(!play.canRoam && ChapterPlan(play: play).stops.isEmpty, "no free roam in the forced sequence after Sunset")
    arrive(at: "m90-protective-custody")
    check(play.canRoam, "free roam returns before Protective Custody")

    print("100 percent")
    store.select(store.profiles[0].id); store.reset(); store.currentChapter = 5
    for m in data.missions { store.toggle(m, data: data) }
    for c in data.checklist.categories where c.id != "story" { store.setCount(c.required, for: c) }
    check(play.isFinished && abs(play.overall - 1) < 1e-9 && play.remainingHours < 1e-9, "all requirements met = 100 %")
    check(play.isEarned(data.trophies.trophies.first { $0.name == "A Long Road" }!), "A Long Road earned")
    let plat = data.trophies.trophies.first { $0.grade == "Platinum" }!; check(!play.isEarned(plat), "platinum still open")
    for t in data.trophies.trophies where t.grade != "Platinum" && !play.isEarned(t) { store.toggle(t.id) }
    check(play.isEarned(plat) && play.earnedTrophies == 55, "platinum after the other 54")
}
try MainActor.assumeIsolated { try run() }
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
