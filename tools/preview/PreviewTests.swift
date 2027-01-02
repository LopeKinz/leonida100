import XCTest

/// Exercises the main journeys in the simulator and leaves screenshots and an accessibility
/// report in /tmp/preview for the visual checks.
@MainActor
final class PreviewTests: XCTestCase {
    private let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PREVIEW_OUTPUT"] ?? "/tmp/preview")
    private let states = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("states")
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = true
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    }

    /// Starts the app with a prepared playthrough on a certain screen (the format of Router.save()).
    private func open(_ state: String?, tab: String, _ path: [[String: Any]] = [], textSize: String? = nil, language: String? = "en", offlineMap: Bool = false, spokenMap: Bool = false) throws {
        app = XCUIApplication()
        // Backups are siblings of progress.json. Keep each simulated launch independent.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("preview-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let progress = folder.appendingPathComponent("progress.json")
        if let state { try FileManager.default.copyItem(at: states.appendingPathComponent(state + ".json"), to: progress) }
        app.launchEnvironment["PREVIEW_PROGRESS"] = progress.path
        if offlineMap { app.launchEnvironment["PREVIEW_MAP_OFFLINE"] = "1" }
        if spokenMap { app.launchEnvironment["PREVIEW_SPOKEN_MAP"] = "1" }
        let place: [String: Any] = ["tab": tab, "paths": [tab, path], "date": Date().timeIntervalSinceReferenceDate]
        let hex = try JSONSerialization.data(withJSONObject: place).map { String(format: "%02x", $0) }.joined()
        app.launchArguments = ["-lastPlace", "<\(hex)>"]
        if let language { app.launchArguments += ["-appLanguage", language] }
        if let textSize { app.launchArguments += ["-UIPreferredContentSizeCategoryName", textSize] }
        app.launch()
        XCTAssert(app.wait(for: .runningForeground, timeout: 20))
        sleep(6)  // map tiles and photos come from the network
    }

    private func picture(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: output.appendingPathComponent(name + ".png"))
    }

    /// The first view and the next ones further down.
    private func pictures(_ name: String, pages: Int = 1) throws {
        try picture(name + "-1")
        guard pages > 1 else { return }
        for page in 2...pages {
            app.swipeUp(velocity: .slow)
            sleep(2)
            try picture("\(name)-\(page)")
        }
    }

    /// The report is a by-product: on a slow machine the audit gives up with an error, and the pictures after it still count.
    private func audit(_ name: String) {
        var lines: [String] = []
        do {
            try app.performAccessibilityAudit { issue in
                lines.append("\(name): \(issue.compactDescription) | \(issue.element?.label ?? "-") | \(issue.element?.frame.debugDescription ?? "-")")
                return true
            }
        } catch {
            lines.append("\(name): audit incomplete, \(error.localizedDescription)")
        }
        let file = output.appendingPathComponent("accessibility.txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private func tap(_ label: String) {
        let button = app.buttons[label].firstMatch
        if button.waitForExistence(timeout: 5) { button.tap(); sleep(2) } else { print("PREVIEW: no button “\(label)”") }
    }

    /// Goes to another part of a tab. The switch is at the top.
    private func show(_ part: String) {
        let button = app.buttons[part].firstMatch
        for _ in 0..<6 where !(button.exists && button.isHittable) { app.swipeDown(velocity: .fast) }
        tap(part)
    }

    func testNow() throws {
        try open(nil, tab: "now"); try pictures("now-first-launch", pages: 2)
        try open("chapter1", tab: "now"); try pictures("now-chapter1", pages: 5); audit("now")
        try open("chapter4", tab: "now"); try pictures("now-chapter4", pages: 3)
        try open("storydone", tab: "now"); try pictures("now-story-done", pages: 3)
        try open("complete", tab: "now"); try pictures("now-complete", pages: 2)
        try open("chapter1", tab: "now", textSize: "UICTContentSizeCategoryAccessibilityL"); try pictures("now-large-text", pages: 4)
    }

    func testHomeFlow() throws {
        try open(nil, tab: "now", language: "de")
        try picture("welcome-de")
        try reveal("now.position").tap()
        XCTAssertTrue(app.buttons["position.confirm"].firstMatch.waitForExistence(timeout: 8))
        try picture("position-de")
        try open("chapter1", tab: "now", language: "de")
        try picture("home-de")
        XCTAssertTrue(app.buttons["now.task"].firstMatch.exists)
        try reveal("now.secondary").tap()
        let missed = app.buttons["Verpasst"].firstMatch
        XCTAssertTrue(missed.waitForExistence(timeout: 6))
        if missed.exists { missed.tap() }
        let undo = app.buttons["Rückgängig"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 6))
        if undo.exists {
            try picture("home-undo-de")
            undo.tap()
        }
        try reveal("now.deadlines").tap()
        let tip = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Noch nicht bestätigt.")).firstMatch
        XCTAssertTrue(tip.waitForExistence(timeout: 8))
        try picture("deadlines-de")
        try open("ready", tab: "now", language: "de")
        try picture("next-de")
        try reveal("now.start").tap()
        XCTAssertTrue(app.buttons["Guide beenden"].firstMatch.waitForExistence(timeout: 8))
        try picture("started-de")
    }

    func testNavigation() throws {
        try open("chapter1", tab: "story", language: "de")
        try picture("story-de")
        try selectTab("Fortschritt")
        try picture("progress-de")
        try selectTab("Suche")
        XCTAssertTrue(app.buttons["search.codes"].firstMatch.waitForExistence(timeout: 10))
        try selectTab("Start")
        XCTAssertTrue(app.buttons["now.task"].firstMatch.waitForExistence(timeout: 10))
        tap("now.settings")
        try picture("settings-de")
        try reveal("Schließen").tap()
        try selectTab("Karte")
        try picture("map-de")
        try reveal("map.filters").tap()
        let safes = try reveal("layers.safes")
        try picture("filters-de")
        safes.tap()
        try reveal("layers.apply").tap()
        XCTAssertTrue(app.buttons["map.filters"].firstMatch.waitForExistence(timeout: 8))
        try picture("filtered-de")
        try reveal("map.goal").tap()
        XCTAssertTrue(app.buttons["map.leaveFocus"].firstMatch.waitForExistence(timeout: 8))
        try picture("my-goal-de")
        try reveal("map.leaveFocus").tap()
        XCTAssertTrue(app.buttons["map.goal"].firstMatch.waitForExistence(timeout: 8))
    }

    private func selectTab(_ name: String) throws {
        let link = app.tabBars.buttons[name].firstMatch
        guard link.waitForExistence(timeout: 8) else {
            try picture("missing-tab")
            throw PreviewFailure.missingButton(name)
        }
        link.tap()
        XCTAssertTrue(link.isSelected, "Selected tab: \(name)")
    }

    func testLanguageSwitch() throws {
        // A launch argument would take precedence over the player's persistent setting.
        try open("active", tab: "now", language: nil)
        for (language, close, title) in [("Deutsch", "Schließen", "Laborgebühren"), ("English", "Close", "Lab Fees")] {
            try reveal("now.settings").tap()
            try reveal(language).tap()
            let done = app.buttons[close].firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 10))
            if done.exists { done.tap() }
            let labels = app.descendants(matching: .any)
            XCTAssertTrue(labels.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch.waitForExistence(timeout: 15))
            XCTAssertTrue(labels.matching(NSPredicate(format: "label CONTAINS %@", "0420")).firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["now.resume"].firstMatch.exists)
            try picture("switched-" + (close == "Close" ? "en" : "de"))
        }
    }

    func testLargeTextNavigation() throws {
        let large = "UICTContentSizeCategoryAccessibilityL"
        try open("chapter1", tab: "story", textSize: large, language: "de")
        try picture("story-large-de")
        try open("chapter1", tab: "progress", textSize: large, language: "de")
        try pictures("progress-large-de", pages: 2)
        try open(nil, tab: "now", textSize: large, language: "de")
        try reveal("now.position").tap()
        let field = app.textFields["position.search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        try picture("position-large-de")
        field.tap()
        field.typeText("5")
        let result = app.buttons["position.mission.5"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        try picture("position-large-search-de")
        result.tap()
        let choose = app.buttons["position.confirm"].firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 8))
        XCTAssertTrue(choose.isEnabled)
    }

    func testFirstMission() throws {
        try open(nil, tab: "now", language: "de")
        try reveal("now.backup").tap()
        XCTAssertTrue(app.buttons["backup.import"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["backup.browse"].firstMatch.exists)
        try picture("restore-de")
        try reveal("Schließen").tap()
        try reveal("now.position").tap()
        let search = app.textFields["position.search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("5")
        let result = app.buttons["position.mission.5"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        try picture("position-search-de")
        XCTAssertTrue(result.isHittable)
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists { XCTAssertLessThanOrEqual(result.frame.maxY, keyboard.frame.minY) }
        result.tap()
        let choose = app.buttons["position.confirm"].firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 8))
        XCTAssertTrue(choose.isEnabled)
        try picture("position-picked-de")
        choose.tap()
        let review = app.buttons["Weiter"].firstMatch
        if review.waitForExistence(timeout: 3) { review.tap() }
        XCTAssertTrue(app.staticTexts["Laborgebühren"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "0420")).firstMatch.waitForExistence(timeout: 8))
        try picture("position-guide-de")
    }

    func testActiveGuide() throws {
        try open("active", tab: "now", language: "de")
        let resume = app.buttons["now.resume"].firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        try picture("active-guide-de")
        resume.tap()
        let title = app.staticTexts["Laborgebühren"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        func hasCode() -> Bool {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "0420")).firstMatch.waitForExistence(timeout: 10)
        }
        XCTAssertTrue(hasCode())
        try pictures("guide-de", pages: 2)
        try open("active", tab: "now")
        let ask = app.buttons["Ask"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 10))
        ask.tap()
        let input = app.textFields.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("Lab Fees code")
        app.buttons["Send"].firstMatch.tap()
        XCTAssertTrue(hasCode())
        try picture("local-answer-en")
    }

    private func reveal(_ id: String) throws -> XCUIElement {
        let button = app.buttons[id].firstMatch
        for _ in 0..<5 {
            if button.exists && button.isHittable { return button }
            app.swipeUp(velocity: .slow)
        }
        try picture("missing-" + id)
        throw PreviewFailure.missingButton(id)
    }

    private enum PreviewFailure: Error { case missingButton(String) }

    func testTrip() throws {
        try open("chapter1", tab: "now", [["chapterPlan": [String: Any]()]], language: "de")
        let start = try reveal("plan.start")
        try picture("trip-start-de")
        try reveal("plan.customize").tap()
        XCTAssertTrue(app.buttons["plan.origin"].firstMatch.waitForExistence(timeout: 8))
        try picture("trip-customize-de")
        try reveal("plan.customize").tap()
        start.tap()
        let skip = app.buttons["trip.skip"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        try picture("trip-map-de")
        if skip.exists {
            let position = app.staticTexts["trip.position"].firstMatch
            let initial = position.label
            skip.tap()
            let changed = NSPredicate(format: "exists == true AND label != %@", initial)
            expectation(for: changed, evaluatedWith: position)
            waitForExpectations(timeout: 10)
            try picture("trip-skip-de")
            let afterSkip = position.label
            try selectTab("Start")
            let resume = try reveal("now.trip")
            try picture("trip-home-de")
            resume.tap()
            XCTAssertTrue(position.waitForExistence(timeout: 10))
            XCTAssertEqual(position.label, afterSkip, "Resuming must not reinsert the skipped stop")
        }
    }

    func testBackupReview() throws {
        try open("chapter4", tab: "now")
        try reviewManualBackup()
        _ = try reveal("Open as a copy")
        try picture("backup-review")
    }

    func testOpenBackupCopy() throws {
        try open("active", tab: "now", language: "de")
        try reviewManualBackup()
        let copy = try reveal("Als Kopie öffnen")
        try picture("backup-review-de")
        copy.tap()
        let status = app.alerts["Kopie geöffnet"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        if status.exists { status.buttons["OK"].tap() }
        app.navigationBars.buttons.firstMatch.tap()
        try reveal("Schließen").tap()
        XCTAssertTrue(app.buttons["now.resume"].firstMatch.waitForExistence(timeout: 10))
        let labels = app.descendants(matching: .any)
        XCTAssertTrue(labels.matching(NSPredicate(format: "label CONTAINS %@", "Kopie von Spielstand 1")).firstMatch.exists)
        XCTAssertTrue(labels.matching(NSPredicate(format: "label CONTAINS %@", "0420")).firstMatch.exists)
        try picture("backup-copy-de")
    }

    private func reviewManualBackup() throws {
        let settings = app.buttons["now.settings"].firstMatch
        let create = app.buttons["backup.create"].firstMatch
        guard settings.waitForExistence(timeout: 20) else { throw PreviewFailure.missingButton("now.settings") }
        settings.tap()
        // A slow simulator can discard the first tap while launching. Retry only
        // the non-mutating navigation, never the action that creates a backup.
        if !create.waitForExistence(timeout: 8), settings.isHittable { settings.tap() }
        guard create.waitForExistence(timeout: 12) else {
            try picture("missing-settings")
            throw PreviewFailure.missingButton("backup.create")
        }
        let make = try reveal("backup.create")
        make.tap()
        let ok = app.alerts.buttons["OK"].firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 8))
        if ok.exists { ok.tap() }
        let records = try reveal("backup.browse")
        records.tap()
        let backup = app.buttons["backup.review"].firstMatch
        XCTAssertTrue(backup.waitForExistence(timeout: 8))
        if backup.exists { backup.tap() }
    }

    func testGermanGuide() throws {
        try open("chapter1", tab: "now", [["chapterPlan": [String: Any]()]], language: "de")
        XCTAssertTrue(app.staticTexts["Kapitelplan"].firstMatch.waitForExistence(timeout: 10))
        try picture("kapitelplan")
        try open("chapter1", tab: "search", language: "de")
        XCTAssertTrue(app.buttons["search.codes"].firstMatch.waitForExistence(timeout: 10))
        try picture("search-de")
        tap("search.codes")
        XCTAssertTrue(app.buttons["codes.scope"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["codes.map"].firstMatch.waitForExistence(timeout: 12))
        try picture("safe-codes-de")
        try reveal("codes.map").tap()
        XCTAssertTrue(app.buttons["map.leaveFocus"].firstMatch.waitForExistence(timeout: 8))
        let selected = app.staticTexts["map.focus"].firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 8))
        XCTAssertTrue(selected.label.contains("62"))
        try picture("safe-map-de")
    }

    func testEnglishGuide() throws {
        try open("active", tab: "now")
        try reveal("now.resume").tap()
        let labels = app.descendants(matching: .any)
        for code in ["0420", "7700"] {
            XCTAssertTrue(labels.matching(NSPredicate(format: "label CONTAINS %@", code)).firstMatch.waitForExistence(timeout: 10))
        }
        try picture("guide-en")

        try open("chapter1", tab: "now", [["chapterPlan": [String: Any]()]])
        try reveal("plan.start").tap()
        _ = try reveal("trip.skip")
        try picture("trip-map-en")

        try open("chapter1", tab: "search", [["codeBook": ["_0": "8046"]]])
        try reveal("codes.map").tap()
        let edit = try reveal("place.editCode")
        try picture("safe-details-en")
        edit.tap()
        let field = app.textFields["place.codeInput"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["place.saveCode"].firstMatch.isEnabled)
        try picture("safe-editor-en")
        if !app.keyboards.firstMatch.waitForExistence(timeout: 4) { field.tap() }
        field.typeText("0007")
        try reveal("place.saveCode").tap()
        let copy = app.descendants(matching: .any)["place.copyCode"].firstMatch
        let ready = NSPredicate(format: "exists == true AND isHittable == true")
        expectation(for: ready, evaluatedWith: copy)
        waitForExpectations(timeout: 6)
        copy.tap()
        let own = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "My code")).firstMatch
        XCTAssertTrue(own.waitForExistence(timeout: 5))
        if own.exists {
            XCTAssertEqual(own.label.filter(\.isNumber), "0007")
            try picture("safe-options-en")
            own.tap()
        }
    }

    func testOwnSafe() throws {
        try open("chapter1", tab: "search", [["codeBook": ["_0": "8046"]]], language: "de")
        try reveal("codes.map").tap()
        let edit = app.buttons["place.editCode"].firstMatch
        let combination = app.descendants(matching: .any)["place.listedCode"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 12))
        XCTAssertTrue(combination.waitForExistence(timeout: 8))
        XCTAssertEqual(combination.label, "8 0 4 6")
        try picture("safe-details-de")
        edit.tap()
        let field = app.textFields["place.codeInput"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        let keyboard = app.keyboards.firstMatch
        if !keyboard.waitForExistence(timeout: 4) { field.tap() }
        try picture("safe-editor-de")
        XCTAssertTrue(field.isHittable)
        if keyboard.exists { XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY) }
        field.typeText("0007")
        let save = app.buttons["place.saveCode"].firstMatch
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let mine = app.descendants(matching: .any)["place.personalCode"].firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 4))
        if mine.exists { XCTAssertEqual(mine.label, "Mein Code · 0 0 0 7") }
        XCTAssertTrue(combination.exists, "The player's entry must leave the fixed combination in place")
        XCTAssertTrue(edit.isHittable)
        try picture("safe-saved-de")
        let undo = app.buttons["Rückgängig"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        if undo.exists { undo.tap() }
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: mine)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(combination.exists)
        XCTAssertEqual(combination.label, "8 0 4 6")
        try picture("safe-undo-de")
    }

    func testChapterGuide() throws {
        try open("chapter1", tab: "now", [["chapterPlan": [String: Any]()]]); try pictures("chapter-plan", pages: 2)
        try open("chapter1", tab: "story", [["mission": ["_0": "m20-tourist-trap"]]])
        tap("Start mission guide"); try pictures("mission-guide", pages: 2)
        try open("chapter1", tab: "search"); tap("search.codes"); try picture("safe-codes")
    }

    func testMap() throws {
        try open("chapter1", tab: "map"); try picture("map"); audit("map")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.45)).doubleTap(); sleep(3)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.45)).doubleTap(); sleep(4); try picture("map-closer")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(3); try picture("map-tapped")
        try open("chapter1", tab: "story", [["mission": ["_0": "m44-boobie-time"]]])
        tap("Show on map"); sleep(3); try picture("map-mission")
        try open("chapter1", tab: "progress", [["category": ["_0": "flamingos"]]])
        tap("Show on map"); sleep(4); try picture("map-flamingos")
        try open("chapter1", tab: "progress", [["category": ["_0": "optional"]]])
        tap("Show on map"); sleep(4); try picture("map-side-quests")
        // Three trials at one marker: the card has a tick for each.
        try open("chapter1", tab: "progress", [["item": ["_0": "drones-hamlet-deep-roots-trial-1"]]])
        tap("Show on map"); sleep(4); try picture("map-hosted")
        tap("Trial 1: Deep Roots"); try picture("map-hosted-tapped")
    }

    func testMapFocusLabels() throws {
        try open("ready", tab: "now", language: "de", spokenMap: true)
        try reveal("now.map").tap()
        try reveal("map.closeCard").tap()
        let target = app.descendants(matching: .any)["map.spokenFocus"].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        if target.exists {
            XCTAssertTrue(target.label.contains("Laborgebühren"))
            XCTAssertFalse(target.frame.isEmpty)
        }
        try picture("map-focus-label-de")
    }

    func testMapWithoutTiles() throws {
        try open("chapter1", tab: "map", language: "de", offlineMap: true)
        let notice = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Offline.'")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        try picture("map-offline-de")
        try reveal("map.goal").tap()
        XCTAssertTrue(app.buttons["map.leaveFocus"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["map.focus"].firstMatch.waitForExistence(timeout: 8))
        try picture("goal-offline-de")
    }

    func testProgress() throws {
        try open("chapter1", tab: "progress"); try pictures("progress", pages: 4); audit("progress")
        // Before the trophies, because the app remembers which part was shown last.
        try open("complete", tab: "progress"); try pictures("progress-complete")
        try open("chapter1", tab: "progress"); show("Trophies"); try pictures("trophies", pages: 3); audit("trophies")
        for id in ["flamingos", "hoops", "fence-jewel", "animals", "story"] {
            try open("chapter1", tab: "progress", [["category": ["_0": id]]]); try pictures("category-\(id)", pages: 3)
        }
        try open("chapter4", tab: "progress", [["roadmap": [String: Any]()]]); try pictures("roadmap", pages: 2)
    }

    func testStory() throws {
        // The app remembers which part of the story was shown last, also from testSpoilers.
        try open("chapter1", tab: "story"); show("Missions"); try pictures("story", pages: 3); audit("story")
        try open("chapter1", tab: "story"); show("Choices"); try pictures("choices", pages: 4)
        try open("chapter1", tab: "story"); show("Endings"); try pictures("endings")
        tap("Show the endings"); try pictures("endings-open", pages: 3)
        for id in ["m20-tourist-trap", "m44-boobie-time", "m59-the-cartel-heist"] {
            try open("chapter1", tab: "story", [["mission": ["_0": id]]]); try pictures("mission-\(id)", pages: 4)
        }
        audit("mission")
        try open("chapter1", tab: "story", [["flowchart": ["chapter": 1]]]); try picture("flowchart")
        try open("chapter1", tab: "story", [["mission": ["_0": "m20-tourist-trap"]]], textSize: "UICTContentSizeCategoryAccessibilityL")
        try pictures("mission-large-text", pages: 5)
        // The recap opens with the last mission of a chapter, not with its point of no return.
        try open("chapter1-end", tab: "story", [["mission": ["_0": "m22-discharge-time"]]])
        tap("Mark done"); sleep(4); try pictures("recap", pages: 3)
    }

    /// What is still ahead stays covered on the Choices page, in the flowchart and in search until somebody asks for it.
    func testSpoilers() throws {
        try open("chapter5", tab: "story", [["flowchart": ["chapter": 5]]]); try picture("flowchart-chapter5"); audit("flowchart")
        app.swipeUp(velocity: .slow); sleep(1); try picture("flowchart-chapter5-ahead")
        XCTAssert(app.descendants(matching: .any)["Still ahead"].firstMatch.exists, "signs without words")
        XCTAssertFalse(app.descendants(matching: .any)["Best ending: family reunited"].firstMatch.exists, "no ending before the last mission")
        tap("Show what is still ahead"); try picture("flowchart-chapter5-ask")
        tap("Show"); try picture("flowchart-chapter5-open")
        XCTAssert(app.descendants(matching: .any)["Best ending: family reunited"].firstMatch.exists, "opened on request")
        // Now names the options of the next mission, but not what comes of them.
        try open("chapter4", tab: "now")
        try reveal("now.branches").tap()
        let outcomes = app.buttons["Show the outcomes of Making Gainz"].firstMatch
        for _ in 0..<10 where !(outcomes.exists && outcomes.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
        try picture("now-choice")
        let option = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Take the steroids'")).firstMatch
        XCTAssertEqual(option.label, "Take the steroids", "the option without its outcome")
        tap("Show the outcomes of Making Gainz"); try picture("now-choice-open")
        XCTAssert(option.label.count > "Take the steroids".count, "the outcome after a tap")
        try open("chapter1", tab: "story"); show("Choices")
        let gate = app.buttons["Show the decisions of Just Like Paradise"].firstMatch
        for _ in 0..<16 where !(gate.exists && gate.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
        try picture("choices-rest")
        XCTAssert(gate.exists, "the last decision of the chapter is still ahead")
        try open("chapter5", tab: "search")
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 5) { field.tap(); field.typeText("defend jason"); sleep(3); try picture("search-covered") }
        try open("chapter4", tab: "progress"); show("Trophies"); try pictures("trophies-chapter4", pages: 2)
        try open("chapter4", tab: "progress", [["trophy": ["_0": "t-dime-on-the-dollar"]]]); try picture("trophy-money")
    }

    func testEntries() throws {
        let entries = (try? String(contentsOf: states.appendingPathComponent("entries.txt"), encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
        for id in entries { try open("chapter1", tab: "search", [["item": ["_0": id]]]); try pictures("entry-\(id)", pages: 2) }
        try open("chapter1", tab: "search", [["missable": ["_0": "miss-balcony-meditation"]]]); try pictures("missable", pages: 2)
        try open("chapter1", tab: "search"); try picture("search"); audit("search")
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 5) { field.tap(); field.typeText("flamingo 13"); sleep(3); try picture("search-results") }
    }

    /// The ring of something that can be missed asks which of the two it was; its page has a button for each.
    func testMissed() throws {
        try open("chapter1", tab: "now")
        try reveal("now.deadlines").tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Read the magazines'")).firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
        guard row.exists else { return XCTFail("nothing left to miss on Now") }
        // The row is one element for VoiceOver, so the ring is a place in it.
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.5)).tap(); sleep(1); try picture("missed-now-menu")
        tap("Missed"); try picture("missed-now-marked")
        XCTAssertFalse(row.exists, "what was missed leaves Now")
        tap("Undo"); XCTAssert(row.waitForExistence(timeout: 5), "and comes back with Undo")
        try open("chapter1", tab: "search", [["missable": ["_0": "miss-mags-jason-house"]]]); try picture("missed-page-open")
        tap("Mark as missed"); try picture("missed-page-by-hand")
        XCTAssert(app.buttons["Mark as open"].exists, "the player's own mark can be taken back")
        try open("missed", tab: "search", [["item": ["_0": "optional-ring-the-bell"]]]); try pictures("missed-page-too-late", pages: 2)
        XCTAssert(app.buttons["Mark as done"].exists, "what the story has closed can only be done after all")
        tap("Show on map"); sleep(4); try picture("missed-map")
        try open("missed", tab: "story", [["mission": ["_0": "m20-tourist-trap"]]]); try pictures("missed-mission", pages: 4)
        try open("missed", tab: "progress", [["category": ["_0": "optional"]]])
        let filter = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Missed'")).firstMatch
        for _ in 0..<8 where !(filter.exists && filter.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
        if filter.exists { filter.tap(); sleep(2) }
        try picture("missed-list")
        try open("missed", tab: "search", [["item": ["_0": "optional-ring-the-bell"]]], textSize: "UICTContentSizeCategoryAccessibilityL"); try picture("missed-page-large-text")
        try open("chapter1", tab: "search", [["missable": ["_0": "miss-mags-jason-house"]]], textSize: "UICTContentSizeCategoryAccessibilityL"); try picture("missed-page-open-large-text")
    }

    func testSheets() throws {
        try open("chapter1", tab: "now")
        tap("now.settings"); try pictures("settings", pages: 4); audit("settings")
        try open("chapter1", tab: "now"); tap("Ask"); try picture("ask")
        try open(nil, tab: "now")
        let offer = app.buttons["now.position"].firstMatch
        if offer.waitForExistence(timeout: 5) { offer.tap(); sleep(2); try pictures("position", pages: 2) }
    }
}
