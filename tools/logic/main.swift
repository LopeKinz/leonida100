import Foundation
var failures = 0
func check(_ ok: @autoclosure () -> Bool, _ what: String, line: Int = #line) { if ok() { print("  ok  ", what) } else { failures += 1; print("  FAIL", what, "(line \(line))") } }
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let data = try GameData(directory: dir) { try Data(contentsOf: dir.appendingPathComponent($0)) }
let file = FileManager.default.temporaryDirectory.appendingPathComponent("leonida-test-\(UUID().uuidString).json")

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
        let before = store.active.checked
        store.toggle(next, data: data)
        if let c = Playthrough.finishedChapter(from: before, to: store.active.checked, data: data) {
            finished.append(c)
            if let n = data.chapters.map(\.number).filter({ $0 > c }).min() { store.currentChapter = n }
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
    let n = try store.importFile(export); check(n == 2 && store.profiles.count == 2, "import restores both profiles")
    store.flush(); try Data("broken".utf8).write(to: file); let rescued = ProgressStore(fileURL: file); rescued.flush()
    check(rescued.profiles.count == 1 && (try! FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)).contains { $0.contains("unreadable") && $0.hasPrefix(file.deletingPathExtension().lastPathComponent) }, "unreadable file is kept aside")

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
    store.undoable("x") { store.toggle(set, data: data) }; store.moveOn(to: 2); check(store.undo != nil, "moving on keeps the undo")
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
