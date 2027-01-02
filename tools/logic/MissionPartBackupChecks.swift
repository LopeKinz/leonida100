import Foundation

@MainActor func testMissionPartBackups(_ data: GameData, in sandbox: URL) throws {
    print("mission parts in profiles, exports and recovery copies")
    guard let home = data.mission("m11-coming-home"), let parts = home.parts, parts.count == 2,
          let wait = parts[1].wait, let bank = data.mission("m12-buck-me"), bank.parts == nil else {
        check(false, "a two-part pickup and a single-step bank visit are available")
        return
    }
    let folder = sandbox.appendingPathComponent("mission-part-backups", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("progress.json")
    let store = ProgressStore(fileURL: file)
    store.adoptMarkerTicks(data)
    var play: Playthrough { Playthrough(data: data, profile: store.active) }
    let first = store.activeID
    let path = play.pathToStart(home)
    store.catchUp(path, data: data, starting: home)
    guard let start = play.activeStage else { check(false, "the release preparation opens"); return }
    let ticks = store.active.checked
    store.advancePart(start, data: data)
    check(play.activeStage == nil && play.waitingMissions.first?.condition == wait && store.active.checked == ticks,
          "waiting for a second call keeps the mission open without completing it")
    store.startMission(home, data: data)
    guard let pickup = play.activeStage else { check(false, "the pickup resumes"); return }
    store.pausePart(pickup, afterPart: false, for: .call, data: data)
    let paused = store.active
    check(paused.missionStages[home.id] == MissionStageSave(index: 1, partID: parts[1].id, wait: .call)
          && paused.activeMissionID == nil, "the pause records the exact part, reason and stable key")

    store.addProfile(named: "Pickup")
    let second = store.activeID
    check(store.active.missionStages.isEmpty && store.undo == nil, "a new profile starts without another player's bookmark")
    store.catchUp(path, data: data, starting: home, part: pickup.bookmark(at: 1, pause: nil))
    let playing = store.active
    check(playing.activeMissionID == home.id && play.activeStage?.index == 1 && playing.checked == ticks,
          "starting at the second part keeps the same story count as a paused pickup")
    store.select(first)
    check(store.active == paused && play.waitingMissions.first?.pause == .call && play.activeStage == nil,
          "switching profiles restores a paused and an active copy of the same mission independently")
    let export = try store.exportFile()
    let unchanged = try store.previewImport(export)
    check(unchanged.changes.allSatisfy { $0.partChanges == (0, 0) },
          "an immediate export and preview reports no changed bookmarks")

    store.startMission(home, data: data)
    store.pausePart(pickup, afterPart: false, for: .marker, data: data)
    store.select(second)
    store.toggle(home, data: data)
    store.startMission(bank, data: data)
    guard let visit = play.activeStage else { check(false, "the next mission opens"); return }
    store.pausePart(visit, afterPart: true, for: .time, data: data)
    check(store.active.missionStages[home.id] == nil && play.waitingMissions.first?.number == 2
          && play.waitingMissions.first?.total == nil, "a manual pause replaces the completed guide without guessing a total")
    let live = store.profiles
    let preview = try store.previewImport(export)
    let differences = Dictionary(uniqueKeysWithValues: preview.changes.map { ($0.id, $0) })
    check(store.profiles == live && store.activeID == second && preview.active.missionStages == paused.missionStages,
          "inspecting an older pause keeps the current profile intact")
    check(differences[first]?.partChanges.replaced == 1 && differences[first]?.partChanges.removed == 0
          && differences[first]?.added == 0 && differences[first]?.removed == 0,
          "a changed wait reason is visible even with identical part numbers and story ticks")
    check(differences[second]?.partChanges.removed == 1 && differences[second]?.partChanges.replaced == 0
          && store.active.missionStages.count == playing.missionStages.count,
          "equal bookmark counts can hide a removed manual pause")
    check(store.importFile(preview, copying: UUID()) == 0 && store.profiles == live,
          "requesting a missing profile cannot overwrite another mission")
    let copied = store.importFile(preview, copying: second)
    check(copied == 1 && store.activeID != second && play.activeStage?.part?.id == parts[1].id
          && Array(store.profiles.prefix(live.count)) == live, "a restored copy opens the exact part without changing either original")
    let copyID = store.activeID
    store.reset()
    check(store.active.missionStages.isEmpty && store.active.activeMissionID == nil
          && Array(store.profiles.prefix(live.count)) == live, "reset only clears the selected profile's guide and parts")
    guard let recovery = store.backups().first else { check(false, "a pre-reset backup exists"); return }
    let saved = try store.previewImport(recovery.url)
    check(saved.active.id == copyID && saved.active.missionStages == playing.missionStages
          && saved.active.activeMissionID == home.id, "the recovery copy still contains the active part")
    check(saved.profiles.first { $0.id == second }?.missionStages[bank.id]?.wait == .time,
          "a manually counted part also survives a backup")
    let restored = store.importFile(preview)
    store.flush()
    let reopened = ProgressStore(fileURL: file)
    reopened.adoptMarkerTicks(data)
    let current = Playthrough(data: data, profile: reopened.active)
    check(restored == 2 && reopened.activeID == first && current.waitingMissions.first?.pause == .call
          && current.waitingMissions.first?.part?.id == parts[1].id && current.activeStage == nil,
          "a full restore and relaunch recover the original pause without starting it")
    reopened.select(second)
    let other = Playthrough(data: data, profile: reopened.active)
    check(other.activeStage?.part?.id == parts[1].id && other.activeStage?.pause == nil
          && reopened.active.checked == ticks, "the other profile is still playing the same part after relaunch")

    let legacy = try JSONDecoder().decode(Profile.self, from: Data(#"{"name":"Legacy"}"#.utf8))
    check(legacy.missionStages.isEmpty, "older backups need no mission bookmarks")
    let malformed: [String: Any] = [
        home.id: ["index": 1, "partID": parts[1].id, "wait": "future-event"] as [String: Any],
        bank.id: ["index": -1], "m91-later": ["index": 99], "m88-broken": false,
        "m89-long": ["index": 0, "partID": String(repeating: "x", count: 121)] as [String: Any],
        "m10-feng-shui": ["index": 1], "optional-missed": ["index": 1],
        "optional-future": ["index": 2], "glitch-unrelated": ["index": 3],
        "map-unrelated": ["index": 4], "missable-unrelated": ["index": 5]
    ]
    let mixed: [String: Any] = [
        "name": "Mixed", "id": first.uuidString, "checked": Array(ticks), "currentChapter": home.chapter,
        "missed": ["optional-missed"], "activeMissionID": home.id, "missionStages": malformed
    ]
    let body: [String: Any] = ["version": 1, "activeID": first.uuidString, "profiles": [mixed]]
    let incoming = folder.appendingPathComponent("mixed.json")
    try JSONSerialization.data(withJSONObject: body).write(to: incoming)
    let inspected = try reopened.previewImport(incoming)
    check(inspected.active.missionStages == [
        home.id: MissionStageSave(index: 1, partID: parts[1].id, wait: .event),
        "optional-future": MissionStageSave(index: 2)
    ], "invalid, checked or missed entries are dropped individually and unknown pause reasons stay paused")
    check(inspected.active.checked == ticks && inspected.active.activeMissionID == nil && reopened.activeID == second,
          "an inconsistent backup cannot activate a paused mission or erase other progress during preview")
    let count = reopened.importFile(inspected, copying: first)
    let cleaned = Playthrough(data: data, profile: reopened.active)
    check(count == 1 && cleaned.waitingMissions.first?.part?.id == parts[1].id && cleaned.activeStage == nil,
          "opening the repaired copy gives the same pause as the preview")

    guard let antiqueVisit = data.mission("m37-dubious-provenance"), let continuation = antiqueVisit.continuation,
          let quest = data.item(continuation) else { check(false, "the optional follow-up exists"); return }
    reopened.catchUp(cleaned.pathToStart(antiqueVisit), data: data, starting: antiqueVisit)
    reopened.toggle(antiqueVisit, data: data)
    reopened.startMission(quest, data: data)
    guard let follow = Playthrough(data: data, profile: reopened.active).activeStage, follow.isOptional else {
        check(false, "the optional follow-up opens"); return
    }
    reopened.advancePart(follow, data: data)
    let optionalBackup = try reopened.previewImport(reopened.exportFile())
    let restoredCopy = reopened.importFile(optionalBackup, copying: optionalBackup.active.id)
    let optionalPlay = Playthrough(data: data, profile: reopened.active)
    let third = optionalPlay.waitingMissions.first { $0.id == quest.id }
    check(restoredCopy == 1 && optionalPlay.isDone(antiqueVisit.id) && !optionalPlay.isDone(quest.id)
          && third?.number == 3 && third?.total == 3 && third?.condition == quest.parts?.last?.wait,
          "the final optional step and its wait survive a copy without reopening the finished main mission")
    reopened.flush()
}
