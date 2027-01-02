import Foundation

@MainActor func testMissionParts(_ data: GameData, german de: GameData, in root: URL) throws {
    print("Story breaks, alternate routes and optional continuations")
    func mission(_ number: Int) -> Mission { data.missions[number - 1] }
    let store = ProgressStore(fileURL: root.appendingPathComponent("parts.json"))
    store.adoptMarkerTicks(data)
    var play: Playthrough { Playthrough(data: data, profile: store.active) }
    var german: Playthrough { Playthrough(data: de, profile: store.active) }
    func start(_ n: Int, at index: Int = 0) {
        store.reset()
        let m = mission(n)
        store.catchUp(play.pathToStart(m, partIndex: index), data: data, starting: m,
                      part: play.stage(for: m.id)!.bookmark(at: index, pause: nil))
    }
    let catalog = data.missions.filter { $0.parts != nil }
    check(catalog.count >= 12 && data.missions.count == 91 && data.missions.map(\.number) == Array(1...91),
          "preparations do not add story ticks")
    for m in catalog {
        let other = de.mission(m.id)!
        check(other.parts?.map(\.id) == m.parts?.map(\.id)
            && zip(m.parts!, other.parts!).allSatisfy { en, translated in
                de.text(en.title) == translated.title && en.trigger != translated.trigger
                    && en.wait.map(de.text.callAsFunction) == translated.wait
                    && en.guidePoints == translated.guidePoints
            }, "part IDs and translations match for mission \(m.number)")
        for index in m.parts!.indices {
            start(m.number, at: index)
            guard let stage = play.activeStage else { check(false, "direct entry \(m.number) part \(index+1)"); continue }
            let before = store.active
            if [11, 29, 33, 38, 64, 69, 83, 90].contains(m.number) && stage.part?.usesMissionStart == false {
                check(MissionGuide(play)?.start == nil && MissionGuide(play)?.linked.isEmpty == true
                      && play.nextDestination == .details(.missionGuide) && !play.hasTripDestination(m),
                      "no false map destination on a preparation or phone task")
            }
            check(stage.index == index && !play.isDone(m.id) && stage.part?.id == german.activeStage?.part?.id
                  && play.storyDone == german.storyDone && play.activeMission?.id == m.id,
                  "direct entry \(m.number) part \(index+1) leaves the mission open")
            guard stage.hasNext else { continue }
            store.advancePart(stage, data: data)
            let after = store.active
            check(before.checked == after.checked && before.counts == after.counts && before.missed == after.missed
                  && before.currentChapter == after.currentChapter && store.completedChapter == nil,
                  "no chapter, counter, pickup or deadline is lost on \(m.number).\(index+1)")
            check(play.stage(for: m.id)?.index == index + 1 && german.stage(for: m.id)?.index == index + 1,
                  "both languages move once on \(m.number).\(index+1)")
            store.advancePart(stage, data: data)
            check(after == store.active, "a stale second tap cannot skip a part")
            if m.parts![index+1].wait != nil {
                check(!play.nextMissions.contains { $0.id == m.id } && play.activeStage == nil
                      && !ChapterPlan(play: play).destinations.contains { $0.id == m.id }
                      && play.waitingMissions.contains { $0.id == m.id },
                      "a paused part is visible but is not a map destination")
            }
            store.undoLast()
            check(store.active == before, "undo recovers the exact previous stage")
        }
    }

    start(11)
    store.advancePart(play.activeStage!, data: data)
    check(play.nextMissions.isEmpty && play.waitingMissions.first?.number == 2, "the pickup waits for Lucia's second call")
    if case .activity(let alternative) = play.nextStep {
        check(alternative.item.map(play.recommendable) ?? true, "while waiting, story mode offers an available task")
    } else { check(false, "a playable alternative during a call delay") }
    store.startMission(mission(11), data: data)
    check(play.activeStage?.number == 2 && !play.isReady(mission(12)), "resuming is not completing")
    store.toggle(mission(11), data: data)
    check(play.isReady(mission(12)) && play.waitingMissions.isEmpty, "only the finish unlocks BuckMe")

    start(33)
    check(play.isReady(mission(31)) && play.isDone(mission(31).id) && !play.isDone(mission(32).id)
          && !play.isReady(mission(33)) && play.activeStage?.number == 1, "money preparation starts before the last Chapter 2 errands")
    store.selectPart(play.activeStage!, index: 1, data: data)
    check(play.activeStage?.number == 1, "the part picker cannot skip missing story prerequisites")
    store.advancePart(play.activeStage!, data: data)
    store.startMission(mission(33), data: data)
    check(play.activeMission == nil && play.waitingMissions.first?.blockedBy.contains { $0.number == 32 } == true,
          "an incomplete heist blocks the motel door even after the saving target")
    for m in play.prerequisites(of: mission(33)) where !play.isDone(m.id) {
        store.catchUp(play.path(to: m), data: data)
    }
    check(play.waitingMissions.first?.blockedBy.isEmpty == true && !play.isDone(mission(33).id),
          "no automatic advancement when the player still needs a call")
    store.startMission(mission(33), data: data)
    check(play.activeStage?.number == 2 && play.chapter == 2, "the final departure opens only after the remaining requirements")

    start(38)
    store.advancePart(play.activeStage!, data: data)
    check(!play.isDone(mission(38).id) && play.isReady(mission(39)) && !play.isReady(mission(59)),
          "Mia can send a new job while Lorena's payments are outstanding")
    store.startMission(mission(39), data: data)
    check(play.activeMission?.number == 39 && play.waitingMissions.contains { $0.id == mission(38).id },
          "a different guide can be played during the pause")
    store.toggle(mission(39), data: data)
    store.startMission(mission(38), data: data)
    store.advancePart(play.activeStage!, data: data)
    check(play.waitingMissions.first?.number == 3 && !play.isDone(mission(38).id) && play.isDone(mission(39).id),
          "the first transfer never ticks the second")
    start(39)
    check(!play.isDone(mission(38).id) && play.stage(for: mission(38).id)?.number == 2 && play.activeMission?.number == 39,
          "catch-up records the visit without inferring the two transfers")

    let capri = mission(37), job = data.item(capri.continuation!)!
    let car = "map-ogm-vehicle-spawn-180"
    for first in ["first-offer", "kept", "later"] {
        start(37)
        let before = play.storyDone
        store.toggle(capri, data: data, pathID: first)
        let wait = play.stage(for: job.id)!
        check(play.storyDone == before + 1 && wait.number == 2 && wait.total == 3 && wait.isOptional && wait.pathID == first
              && play.isUnlocked(job) && !play.isAvailable(job) && play.deadlines.contains { $0.id == job.id }
              && !play.isDone(job.id), "the first visit counts once and keeps the optional case open (\(first))")
        check(wait.condition == wait.path?.wait && wait.condition != german.stage(for: job.id)?.condition
              && wait.condition?.contains(first == "kept" ? "deliver" : "will not call") == true,
              "the selected statue decision changes the instruction in either language")
        let nearby = "optional-explore-capri-together"
        check(play.whileWaiting(wait)?.id == nearby && german.whileWaiting(wait)?.title == "Erkundet zusammen Capri",
              "there is a local partner activity to check while waiting for the statue")
        var deferred = store.active
        deferred.later.insert(nearby)
        check(Playthrough(data: data, profile: deferred).whileWaiting(wait) == nil,
              "respect postponed partner activities")
        deferred.later.remove(nearby)
        deferred.checked.insert(nearby)
        check(Playthrough(data: data, profile: deferred).whileWaiting(wait) == nil,
              "a completed partner activity does not reappear")
        if first == "kept" {
            store.setPartPath(wait, pathID: "later", data: data)
            check(play.waitingMissions.first?.pathID == "later" && play.waitingMissions.first?.condition?.contains("will not call") == true,
                  "handing it over later changes the prerequisite without a second story tick")
        }
        let paused = store.active
        for outcome in ["trusted", "followed"] {
            store.startMission(job, data: data)
            guard let second = play.activeStage else { check(false, "open Find Halifax"); break }
            check(play.whileWaiting(second) == nil, "the partner suggestion ends on resuming the search")
            let resumed = store.active
            store.setPartPath(second, pathID: second.pathID!, data: data)
            check(store.active == resumed && play.activeStage?.id == job.id,
                  "repeating an earlier answer cannot restart a completed wait")
            check(second.number == 2 && MissionGuide(play)?.linked.isEmpty == true
                  && german.activeStage?.number == 2, "the shop has no premature Hustler pin")
            store.advancePart(second, data: data, pathID: outcome)
            let third = play.stage(for: job.id)!
            check(!play.isDone(job.id) && third.number == 3 && third.pathID == outcome
                  && third.isWaiting == (outcome == "trusted") && play.storyDone == before + 1,
                  "the motel decision determines whether Evelyn must call (\(outcome))")
            if outcome == "trusted" {
                check(play.activeQuest == nil && !play.isAvailable(job) && third.condition?.contains("Evelyn") == true,
                      "the optional job is paused after trusting Halifax")
                store.startMission(job, data: data)
            }
            check(play.activeQuest?.id == job.id && MissionGuide(play)?.focus?.point.id == car
                  && MissionGuide(german)?.focus?.point.id == car, "both branches lead to the same part-three pin")
            let version = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(store.active))
            check(version.missionStages == store.active.missionStages, "the motel choice is a stable backup field")
            store.toggle(job, data: data)
            check(play.storyDone == before + 1 && play.isDone(job.id) && play.count(data.category("optional")!) == 1
                  && !play.deadlines.contains { $0.id == job.id } && play.profile.missionStages[job.id] == nil,
                  "only the last part ticks the side job and removes its deadline")
            let file = root.appendingPathComponent("restore-after-statue.json")
            try ProgressFile(activeID: paused.id, profiles: [paused]).encoded(readable: true).write(to: file)
            _ = try store.importFile(file)
        }
    }
    start(55)
    let drill = data.item(mission(55).continuation!)!
    store.toggle(mission(55), data: data, pathID: "now")
    check(play.activeQuest?.id == drill.id && play.activeStage?.number == 2, "practice now continues immediately")
    store.setPartPath(play.activeStage!, pathID: "later", data: data)
    check(play.activeQuest == nil && play.waitingMissions.contains { $0.id == drill.id },
          "changing to practice later closes this guide and keeps the deadline")
    store.startMission(drill, data: data)
    store.toggle(drill, data: data)
    check(play.count(data.category("optional")!) == 0 && play.isDone(drill.id), "a practice reminder gives no unverified completion credit")
    start(90)
    store.advancePart(play.activeStage!, data: data)
    check(play.activeStage?.number == 2 && play.canRoam && !play.isReady(mission(91)), "the first meeting with Abe does not enter the finale")
    store.advancePart(play.activeStage!, data: data)
    check(play.waitingMissions.first?.number == 3 && !play.isDone(mission(90).id) && !play.isReady(mission(91)),
          "a payment does not close free roam or advance the finale")
}
