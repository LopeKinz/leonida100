import Foundation

@MainActor func testBackups(_ data: GameData, in root: URL) throws {
    print("safe restore and recovery")
    let fm = FileManager.default
    let folder = root.appendingPathComponent("backup-checks", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent("progress.json")
    let backups = folder.appendingPathComponent("Backups", isDirectory: true)
    let store = ProgressStore(fileURL: url)
    store.adoptMarkerTicks(data)
    let m = data.missions[0]
    let fresh = store.active
    store.undoable("Prologue") { store.toggle(m, data: data) }
    check(store.completedChapter == 0 && store.currentChapter == 1, "a real tick can announce a new chapter")
    store.undoLast()
    check(store.active == fresh && store.completedChapter == nil, "undo restores the chapter and withdraws the recap")
    store.toggle(m, data: data)
    let first = store.active
    let firstScreen = store.navigationID
    store.addProfile(named: "Second")
    let secondScreen = store.navigationID
    store.select(first.id)
    check(firstScreen != secondScreen && ![firstScreen, secondScreen].contains(store.navigationID),
          "opening a save even for the second time requires a fresh view")
    check(store.completedChapter == nil && store.active == first, "switching by exactly the chapter's final tick causes no recap")
    let safe = data.points[MapLayerInfo.safes]!.first { $0.codeStatus == "dynamic" }!.id!
    store.setSafeCode("00 42", for: safe, data: data)
    store.setSafeCode("9999", for: m.id, data: data)
    check(store.active.safeCodes.isEmpty, "only safe markers and 4-6 ASCII digits accepted")
    store.setSafeCode("0042", for: safe, data: data)
    store.toggleSavedPlace(safe)
    check(store.checkpoint(), "manual recovery copy")
    let manual = store.backups().first!
    let pins = data.points[MapLayerInfo.safes]!.compactMap(\.id).filter { $0 != safe }
    store.setSafeCode("0012", for: pins[0], data: data)
    store.toggleSavedPlace(pins[0])
    store.startTrip([safe, pins[0]], data: data)
    var changed = store.active
    changed.safeCodes = [safe: "0007", pins[1]: "0012"]
    changed.savedPlaces = [safe, pins[1]]
    changed.tripIDs.reverse()
    let comparisonURL = folder.appendingPathComponent("comparison.json")
    try ProgressFile(activeID: changed.id, profiles: [changed]).encoded(readable: true).write(to: comparisonURL)
    let diff = try store.previewImport(comparisonURL).changes[0]
    check(diff.added == 0 && diff.removed == 0 && diff.codeChanges == (1, 1) && diff.removedPlaces == 1 && diff.changesTrip,
          "restore detects replaced codes, removed bookmarks and reordered stops even with identical totals")
    store.endTrip()
    store.toggleSavedPlace(pins[0])
    store.setSafeCode(nil, for: pins[0], data: data)
    store.setSafeCode(nil, for: safe, data: data)
    store.toggleSavedPlace(safe)
    let before = store.profiles
    let preview = try store.previewImport(manual.url)
    check(preview.active.safeCodes[safe] == "0042" && preview.active.savedPlaces == [safe], "backups include personal codes and pins")
    check(preview.changes.allSatisfy { $0.codeChanges == (0, 0) && $0.removedPlaces == 0 && !$0.changesTrip },
          "restoring additional codes and bookmarks does not warn about losses")
    check(preview.changes.first?.previous?.safeCodes.isEmpty == true && store.profiles == before, "comparison shows profile changes with no tick changes")
    let copied = store.importFile(preview, copying: first.id)
    check(copied == 1 && Array(store.profiles.prefix(before.count)) == before && store.activeID != first.id, "opening a copy keeps current profiles")
    check(store.active.safeCodes[safe] == "0042" && store.active.savedPlaces == [safe], "copied profile is active and includes saved markers")
    let originalCopy = store.active
    store.importFile(preview, copying: first.id)
    check(store.activeID != originalCopy.id && store.active.displayName != originalCopy.displayName && store.active.safeCodes == originalCopy.safeCodes,
          "two copies have different names and IDs, with the same private codes")
    let beforeReset = store.navigationID
    store.reset()
    check(beforeReset != store.navigationID, "reset invalidates the previously open mission and map")
    check(store.active.safeCodes.isEmpty && store.active.savedPlaces.isEmpty, "reset clears personal game codes and places")
    let bad = folder.appendingPathComponent("duplicate.json")
    try ProgressFile(activeID: first.id, profiles: [first, first]).encoded(readable: true).write(to: bad)
    check((try? store.previewImport(bad)) == nil, "duplicate profile IDs rejected")
    var legacy = Profile(name: "Older")
    legacy.checked = [m.id, data.items(in: "vaults")[0].id]
    legacy.missed = [m.id]
    legacy.currentChapter = Int.max
    legacy.activeMissionID = m.id
    legacy.counts["bankjobs"] = 4
    try ProgressFile(activeID: UUID(), profiles: [legacy]).encoded(readable: false).write(to: bad)
    let incoming = try store.previewImport(bad)
    check(incoming.active.id == legacy.id && incoming.active.currentChapter == 5 && incoming.active.activeMissionID == nil, "invalid chapter, active profile and obsolete guide are handled")
    check(incoming.active.counts["story"] == 1 && incoming.active.counts["vaults"] == 1 && incoming.active.counts["bankjobs"] == 4, "older backup infers absent counts and preserves explicit counts")
    store.importFile(incoming)
    check(store.active == incoming.active && store.completedChapter == nil, "restored profile agrees with the preview, without a recap")
    let beforeRestore = store.navigationID
    store.importFile(incoming)
    check(store.active == incoming.active && beforeRestore != store.navigationID, "restoring the same UUID invalidates its old screens")
    let names = ProgressStore(fileURL: folder.appendingPathComponent("names.json"))
    let oldID = names.activeID
    names.addProfile(named: "")
    names.delete(oldID)
    names.addProfile(named: "")
    check(Set(names.profiles.map(\.displayName)).count == 2, "a gap in generated names cannot produce two identical profile names")
    let privateFile = backups.appendingPathComponent("my-notes.json")
    let privateFolder = backups.appendingPathComponent("1000000000000-before-reset.json", isDirectory: true)
    try Data("own file".utf8).write(to: privateFile)
    try fm.createDirectory(at: privateFolder, withIntermediateDirectories: true)
    for _ in 0..<12 { _ = store.checkpoint() }
    check(store.backups().count == 8 && Set(store.backups().map(\.url)).count == 8, "eight distinct copies even during rapid saves")
    check(fm.fileExists(atPath: privateFile.path) && fm.fileExists(atPath: privateFolder.path), "rotation leaves unrelated documents and folders alone")
    try fm.moveItem(at: backups, to: folder.appendingPathComponent("parked"))
    try Data("not a folder".utf8).write(to: backups)
    let snapshot = store.profiles
    store.reset()
    store.delete(store.activeID)
    let rejected = store.importFile(preview)
    check(store.backupError != nil && rejected == 0 && store.profiles == snapshot, "no reset, deletion or replacement if the recovery copy fails")
    store.flush()
    let reloaded = ProgressStore(fileURL: url)
    check(reloaded.activeID == store.activeID && reloaded.active.safeCodes == store.active.safeCodes, "flush writes the latest snapshot")
    try testBackupBounds(in: root.appendingPathComponent("large-backup-checks", isDirectory: true))
}

@MainActor private func testBackupBounds(in folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent("progress.json")
    var p = Profile(name: "Large save")
    p.checked = ["padding"]
    let size = try ProgressFile(activeID: p.id, profiles: [p]).encoded(readable: false).count
    // Keep a single unknown ID so this checks the exact byte boundary independently of map changes.
    p.checked = [String(repeating: "x", count: ProgressFile.byteLimit - size + "padding".utf8.count)]
    let body = try ProgressFile(activeID: p.id, profiles: [p]).encoded(readable: true)
    check(body.count == ProgressFile.byteLimit, "pretty-printing falls back to compact JSON near the import limit")
    try body.write(to: url)
    let store = ProgressStore(fileURL: url)
    let checkpoint = store.checkpoint()
    let export = try store.exportFile()
    let preview = try store.previewImport(export)
    let history = store.backups().map(\.url)
    check(checkpoint && store.activeID == p.id && preview.active.checked == p.checked &&
          history.first.flatMap { try? store.previewImport($0) }?.active.checked == p.checked,
          "large saves open directly and both manual backups and exports can be restored")
    check(store.importFile(preview, copying: p.id) == 0 && store.profiles.count == 1 && store.backupError != nil,
          "opening a copy cannot silently produce an unreadable merged save")
    store.toggle("another tick")
    store.flush()
    store.reset()
    check(store.saveError != nil && store.backupError != nil && !store.checkpoint() && (try? store.exportFile()) == nil &&
          store.active.checked.contains("another tick") && store.backups().map(\.url) == history && (try? Data(contentsOf: url)) == body,
          "oversized changes cannot rotate backups, erase in-memory progress or replace the last readable file")
    let oversized = body + Data(" ".utf8)
    try oversized.write(to: url)
    let protected = ProgressStore(fileURL: url)
    protected.flush()
    check(protected.saveError != nil && (try? protected.previewImport(url)) == nil && !protected.checkpoint() &&
          (try? protected.exportFile()) == nil && (try? Data(contentsOf: url)) == oversized,
          "direct startup and import reject the same oversized file without overwriting it")
}
