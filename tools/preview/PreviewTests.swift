import XCTest

/// Walks through the app in the simulator and leaves pictures and an accessibility report in
/// /tmp/preview. It asserts almost nothing: somebody looks at the pictures.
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
    private func open(_ state: String?, tab: String, _ path: [[String: Any]] = [], textSize: String? = nil) throws {
        app = XCUIApplication()
        let progress = FileManager.default.temporaryDirectory.appendingPathComponent("progress-\(UUID().uuidString).json")
        if let state { try FileManager.default.copyItem(at: states.appendingPathComponent(state + ".json"), to: progress) }
        app.launchEnvironment["PREVIEW_PROGRESS"] = progress.path
        let place: [String: Any] = ["tab": tab, "paths": [tab, path], "date": Date().timeIntervalSinceReferenceDate]
        let hex = try JSONSerialization.data(withJSONObject: place).map { String(format: "%02x", $0) }.joined()
        app.launchArguments = ["-lastPlace", "<\(hex)>"]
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

    /// Goes to another part of a tab. The switch is at the top, and the story opens at the current mission.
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
        try open("chapter1", tab: "story"); try pictures("story", pages: 3); audit("story")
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
        tap("Playthrough"); try pictures("settings", pages: 4); audit("settings")
        try open("chapter1", tab: "now"); tap("Ask"); try picture("ask")
        try open(nil, tab: "now")
        let offer = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'position' OR label CONTAINS[c] 'Already playing'")).firstMatch
        if offer.waitForExistence(timeout: 5) { offer.tap(); sleep(2); try pictures("position", pages: 2) }
    }
}

/// Swipes the same page many times, with the old lazy stack and with the new one, and counts how often it freezes.
@MainActor
final class HangTests: XCTestCase {
    private func stress(_ name: String, tab: String, _ route: [String: Any], state: String, variant: String) throws {
        continueAfterFailure = true
        let output = URL(fileURLWithPath: "/tmp/preview")
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let states = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("states")
        try? "\(name)-\(variant)".write(to: output.appendingPathComponent("current.txt"), atomically: true, encoding: .utf8)
        var swipes = 0, frozen = 0
        let begin = Date()
        while Date().timeIntervalSince(begin) < 330 {
            let progress = FileManager.default.temporaryDirectory.appendingPathComponent("progress-\(UUID().uuidString).json")
            try FileManager.default.copyItem(at: states.appendingPathComponent(state + ".json"), to: progress)
            let app = XCUIApplication()
            app.launchEnvironment["PREVIEW_PROGRESS"] = progress.path
            app.launchEnvironment["PREVIEW_VARIANT"] = variant
            let place: [String: Any] = ["tab": tab, "paths": [tab, [route]], "date": Date().timeIntervalSinceReferenceDate]
            let hex = try JSONSerialization.data(withJSONObject: place).map { String(format: "%02x", $0) }.joined()
            app.launchArguments = ["-lastPlace", "<\(hex)>"]
            app.launch()
            sleep(3)
            for step in 0..<14 {
                let start = Date()
                if step % 7 < 4 { app.swipeUp(velocity: .slow) } else { app.swipeDown(velocity: .slow) }
                swipes += 1
                if Date().timeIntervalSince(start) > 40 { frozen += 1; print("PREVIEW: \(name) \(variant) FROZE at swipe \(step) after launch"); break }
                if Date().timeIntervalSince(begin) > 330 { break }
            }
        }
        print("PREVIEW: RESULT \(name) \(variant): \(frozen) freezes in \(swipes) swipes")
        try? "x".write(to: output.appendingPathComponent("done-\(name)-\(variant).txt"), atomically: true, encoding: .utf8)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: output.appendingPathComponent("hang-\(name)-\(variant).png"))
    }

    private let bell: [String: Any] = ["item": ["_0": "optional-ring-the-bell"]], trap: [String: Any] = ["mission": ["_0": "m20-tourist-trap"]]
    func test1BellLazy() throws { try stress("bell", tab: "search", bell, state: "missed", variant: "lazy") }
    func test2BellNew() throws { try stress("bell", tab: "search", bell, state: "missed", variant: "new") }
    func test3TrapLazy() throws { try stress("trap", tab: "story", trap, state: "chapter1", variant: "lazy") }
    func test4TrapNew() throws { try stress("trap", tab: "story", trap, state: "chapter1", variant: "new") }
}
