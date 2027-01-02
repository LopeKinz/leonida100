import Foundation

@MainActor func testPlayerGoals(_ data: GameData, german de: GameData, in root: URL) throws {
    print("personal goals and the next open action")
    let folder = root.appendingPathComponent("goal-checks", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let store = ProgressStore(fileURL: folder.appendingPathComponent("progress.json"))
    store.adoptMarkerTicks(data)
    func mission(_ n: Int) -> Mission { data.missions[n - 1] }
    var play: Playthrough { Playthrough(data: data, profile: store.active) }
    func at(_ n: Int, goal: PlayGoal) -> Profile {
        var profile = Profile(name: "Goal")
        profile.currentChapter = data.missions[min(n, data.missions.count - 1)].chapter
        profile.checked = Set(data.missions.prefix(n).map(\.id))
        profile.playGoal = goal
        return profile
    }

    store.catchUp(Array(data.missions.prefix(2)), data: data)
    let before = store.active
    check(before.playGoal == .story && play.suggestedActivity == nil, "story remains the default without a detour")
    store.setGoal(.chapter)
    let repair = data.item("optional-repair-jason-s-house")!
    for language in [data, de] {
        let p = Playthrough(data: language, profile: store.active)
        let fact = AskFacts(play: p).facts(topic: .next, question: "").first
        check(p.nextTitle == language.item(repair.id)?.title && fact?.title == p.nextTitle
              && fact?.route == .item(repair.id) && p.nextDestination == .map(.item(repair.id)),
              "Home, Map, Ask and previews agree on the first timely side job")
    }
    store.undoable("later") { store.suggestLater(repair.id) }
    check(play.suggestedActivity?.id == "optional-get-shirley-s-rum" && store.active.checked == before.checked
          && store.active.missed == before.missed && store.active.counts == before.counts,
          "postponement offers Shirley without changing progress")
    store.undoLast()
    check(store.active.later.isEmpty && play.suggestedActivity?.id == repair.id, "undo restores the earlier suggestion")
    store.startMission(repair, data: data)
    store.setGoal(.completion)
    let pins = repair.guidePoints!
    check(play.nextTitle == repair.title && play.nextDestination == .map(.guide(pins, selected: pins.first)),
          "an active job takes precedence over a new goal and goes straight to its first pickup")
    store.stopMission()
    let flamingos = data.category("flamingos")!
    store.setCount(99, for: flamingos)
    check(play.suggestedActivity?.category.id == flamingos.id && play.suggestedActivity?.laterID == flamingos.id
          && play.lastFind == nil, "a manual 99 of 100 takes priority without inventing a location")
    let find = data.markers(of: data.items(in: flamingos.id)[0])[0]
    store.undoable("find") { store.toggle(find.point, layer: find.layer, data: data) }
    check(play.lastFind?.point.id == find.point.id && play.isComplete(flamingos)
          && ChapterPlan(play: play).starts.contains(where: { $0.point == find.position }),
          "a real map tick supplies an optional starting place")
    store.undoLast()
    check(play.lastFind == nil && play.count(flamingos) == 99, "undo removes the location with the tick")

    let task = data.items(in: "shooting")[0]
    let pin = data.markers(of: task)[0], id = pin.point.id!
    store.setGoal(.chapter)
    store.suggestLater(repair.id)
    store.startTrip([id], data: data, missionID: mission(5).id, goals: [id: task.id])
    let trip = ChapterTrip(play: play)
    check(trip.remaining == [id] && trip.destination?.id == mission(5).id && play.nextTitle == task.title,
          "a planned stop names the selected challenge and retains the chosen story branch")
    store.toggle(task, at: pin.position, data: data)
    let shown = ShownMarkers(own: [], focus: .trip([id], selected: nil), data: data)
    check(MarkerField(play: play, shown: shown, hideFound: true, goals: trip.goals).isEmpty
          && !MarkerField(play: play, shown: shown, hideFound: true).isEmpty
          && play.outcome(at: pin.point) == .open, "only the planned challenge is done at a venue with more to do")
    check(play.nextTitle == mission(5).name && play.lastFind?.point.id == id,
          "the destination stays next even when a different mission normally ranks higher")
    let backup = try store.exportFile()
    let preview = try store.previewImport(backup)
    let restored = preview.profiles.first { $0.id == store.active.id }!
    check(restored.playGoal == .chapter && restored.tripGoals == trip.goals && restored.later == [repair.id]
          && restored.lastFindID == id && Playthrough(data: de, profile: restored).nextTitle == de.missions[4].name,
          "export and preview keep the goal, deferred job, last find and destination across languages")
    store.currentChapter = 2
    check(store.active.tripIDs.isEmpty && store.active.tripGoals.isEmpty && store.active.later.isEmpty
          && store.active.lastFindID == nil && store.active.playGoal == .chapter, "only the goal follows a chapter change")
    store.addProfile(named: "Other")
    check(store.active.playGoal == .story && store.active.later.isEmpty && play.lastFind == nil, "a second profile starts independently")
    store.flush()

    for goal in PlayGoal.allCases {
        let forced = Playthrough(data: data, profile: at(22, goal: goal))
        check(!forced.canRoam && forced.suggestedActivity == nil, "no optional trip during a forced story sequence")
        var warning = at(16, goal: goal)
        warning.tripIDs = [id]
        warning.tripGoals = [id: task.id]
        warning.tripMissionID = mission(17).id
        warning.checked.insert(task.id)
        if case .before(let due, let closes) = Playthrough(data: data, profile: warning).nextStep {
            check(due.id == "optional-ring-the-bell" && closes.number == 17, "a deadline still precedes the final leg")
        } else { check(false, "last chance before the trip destination") }
    }
    var timed = at(48, goal: .chapter)
    for step in ["optional-join-a-street-race", "optional-bumper-to-bumper"] {
        let next = Playthrough(data: data, profile: timed).suggestedActivity
        check(next?.id == step && next?.reason.contains(mission(59).name) == true,
              "start with an available prerequisite of the expiring race chain")
        timed.checked.insert(step)
    }
    check(Playthrough(data: de, profile: timed).suggestedActivity?.id == "optional-race-against-yago",
          "finishing both prerequisites brings the race to the top")

    var after = at(82, goal: .completion)
    after.checked.insert("optional-that-s-where-the-money-is")
    check(Playthrough(data: de, profile: after).suggestedActivity?.category.id == "vaults",
          "an open vault counts towards two incomplete categories")
    var console = at(14, goal: .completion)
    console.savedPlaces = ["map-ogm-safehouse-006"]
    let game = data.item("videogames-tenebrae-lux")!
    let games = Playthrough(data: data, profile: console)
    let homes = ShownMarkers(own: ["ogm_safehouses"], focus: .item(game.id), data: data, chapter: games.chapter)
    check(games.chapterMarkers(of: game).compactMap(\.point.id) == ["map-ogm-safehouse-001"]
          && homes.single["ogm_safehouses"] == ["map-ogm-safehouse-001"] && !homes.layers.contains("ogm_safehouses")
          && games.suggestedActivity?.id != game.id, "a future home cannot appear as a saved or nearby console")

    var full = at(91, goal: .completion)
    for category in data.checklist.categories { full.counts[category.id] = category.required }
    for goal in PlayGoal.allCases {
        var finished = full
        finished.playGoal = goal
        finished.checked.formUnion(data.trophies.trophies.map(\.id))
        if case .complete = Playthrough(data: data, profile: finished).nextStep {
            check(true, "a finished game never reopens optional errands")
        } else { check(false, "finished checklist and all trophies") }
    }
    for (target, job) in [("bret", "veteran-hunted"), ("vaults", "that-s-where-the-money-is"), ("kenton", "search-the-dive-sites")] {
        var locked = full
        locked.counts[target] = target == "kenton" ? 2 : 0
        if target == "kenton" { locked.checked.formUnion(data.items(in: target).prefix(2).map(\.id)) }
        let action = Playthrough(data: data, profile: locked).suggestedActivity
        check(action?.id == "optional-" + job && action?.reason.contains(data.category(target)!.name) == true,
              "work back from a locked category to the first playable side job")
    }
    full.counts["playlists"] = 1
    full.checked.insert("playlists-sniper-of-la-perle-poster-4")
    let one = Playthrough(data: de, profile: full)
    if let target = one.suggestedActivity {
        check(target.id == "playlists-the-vault-radio-poster-rot" && !one.canPostpone(target)
              && CategoryLister(play: one, category: de.category("playlists")!).candidates.map(\.id) == [target.id],
              "the last radio playlist is independent of an already counted poster series")
    } else { check(false, "last open playlist") }

    guard CommandLine.arguments.contains("--all-paths") else { return }
    var completed = 0
    for n in [2, 14, 48, 74, 82, 91] {
        for goal in [PlayGoal.chapter, .completion] {
            var snapshot = at(n, goal: goal)
            for _ in 0..<40 {
                let current = Playthrough(data: data, profile: snapshot)
                guard case .activity(let target) = current.nextStep, let item = target.item else { break }
                let translated = Playthrough(data: de, profile: snapshot)
                guard current.recommendable(item), !current.isDone(item.id),
                      case .activity(let other) = translated.nextStep, other.id == item.id else {
                    return check(false, "locked, repeated or language-dependent goal after mission \(n) · \(item.id)")
                }
                snapshot.checked.insert(item.id)
                for id in [target.category.id] + (target.category.countsTowards ?? []) {
                    snapshot.counts[id, default: 0] += item.amount ?? 1
                }
                snapshot.recordFind(at: current.chapterMarkers(of: item).first?.point.id, isFound: true)
                completed += 1
            }
        }
    }
    check(completed > 0, "\(completed) recommendations completed without a repeat or locked step, in both languages")
}
