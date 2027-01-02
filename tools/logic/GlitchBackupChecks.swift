import Foundation

@MainActor func testGlitchBackups(_ data: GameData, in sandbox: URL) throws {
    print("personal glitch bookmarks, outcomes and recovery")
    let ids = data.glitches.prefix(3).map(\.id)
    guard ids.count == 3 else {
        check(false, "three distinct glitch reports available for the restore example")
        return
    }
    let folder = sandbox.appendingPathComponent("glitch-backups", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("progress.json")
    let store = ProgressStore(fileURL: file)
    store.adoptMarkerTicks(data)
    store.startMission(data.missions[0], data: data)
    let original = store.active
    store.setGlitchMark(.saved, for: ids[0], data: data)
    let undo = store.undo?.id
    store.setGlitchMark(.saved, for: ids[0], data: data)
    store.setGlitchMark(.worked, for: "glitch-missing-from-catalog", data: data)
    store.setGlitchMark(.worked, for: data.missions[0].id, data: data)
    check(store.active.glitchMarks == [ids[0]: .saved] && undo != nil && store.undo?.id == undo,
          "only a known report can be marked and no-op edits preserve undo")
    store.setGlitchMark(.failed, for: ids[0], data: data)
    var expected = original
    expected.glitchMarks = [ids[0]: .failed]
    check(store.active == expected, "an outcome changes only the personal mark, including during a mission")
    store.undoLast()
    check(store.active.glitchMarks == [ids[0]: .saved], "undo restores the prior bookmark")
    store.setGlitchMark(.worked, for: ids[1], data: data)
    let saved = store.active.glitchMarks
    store.addProfile(named: "Second")
    let second = store.activeID
    check(store.active.glitchMarks.isEmpty && store.undo == nil, "a new profile has no marks or undo from the first")
    store.setGlitchMark(.failed, for: ids[0], data: data)
    store.select(original.id)
    check(store.active.glitchMarks == saved && store.undo == nil, "results for the same report stay independent")
    guard store.checkpoint(), let backup = store.backups().first else {
        check(false, "glitch backup created")
        return
    }

    store.setGlitchMark(.failed, for: ids[0], data: data)
    store.setGlitchMark(nil, for: ids[1], data: data)
    store.setGlitchMark(.saved, for: ids[2], data: data)
    let live = store.profiles
    let preview = try store.previewImport(backup.url)
    check(live == store.profiles && preview.active.glitchMarks == saved, "preview reads marks without changing the open profile")
    check(preview.changes.first { $0.id == original.id }?.glitchChanges.replaced == 1
          && preview.changes.first { $0.id == original.id }?.glitchChanges.removed == 1
          && preview.changes.first { $0.id == second }?.glitchChanges.removed == 0,
          "equal mark totals can conceal a replacement and a removal on just one profile")
    store.importFile(preview, copying: original.id)
    check(store.activeID != original.id && store.active.glitchMarks == saved && Array(store.profiles.prefix(live.count)) == live,
          "opening a copy preserves every existing result")
    store.reset()
    check(store.active.glitchMarks.isEmpty && Array(store.profiles.prefix(live.count)) == live,
          "reset clears only the selected profile’s glitch marks")
    let recovery = try store.previewImport(store.backups().first!.url)
    check(recovery.active.glitchMarks == saved, "the pre-reset backup contains the marks")
    store.importFile(preview)
    store.flush()
    let reopened = ProgressStore(fileURL: file)
    check(reopened.activeID == original.id && reopened.active.glitchMarks == saved
          && reopened.profiles.first { $0.id == second }?.glitchMarks == [ids[0]: .failed],
          "full restore and disk reload retain separate results for both profiles")

    let legacy = try JSONDecoder().decode(Profile.self, from: Data(#"{"name":"Legacy"}"#.utf8))
    check(legacy.glitchMarks.isEmpty, "older profiles do not require a glitch field")
    let mixed: [String: Any] = [ids[0]: "saved", ids[1]: "future-state", ids[2]: 42,
                                "glitch-future-report": "worked", "map-other": "failed"]
    let body = try JSONSerialization.data(withJSONObject: ["name": "Newer", "glitchMarks": mixed])
    let future = try JSONDecoder().decode(Profile.self, from: body)
    check(future.glitchMarks == [ids[0]: .saved, "glitch-future-report": .worked],
          "unknown results are skipped individually and marks for unavailable reports survive")
}
