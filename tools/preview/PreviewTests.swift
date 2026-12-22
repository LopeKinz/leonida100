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

    private func audit(_ name: String) throws {
        var lines: [String] = []
        try app.performAccessibilityAudit { issue in
            lines.append("\(name): \(issue.compactDescription) | \(issue.element?.label ?? "-") | \(issue.element?.frame.debugDescription ?? "-")")
            return true
        }
        let file = output.appendingPathComponent("accessibility.txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try (old + lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private func tap(_ label: String) {
        let button = app.buttons[label].firstMatch
        if button.waitForExistence(timeout: 5) { button.tap(); sleep(2) } else { print("PREVIEW: no button “\(label)”") }
    }

    func testNow() throws {
        try open(nil, tab: "now"); try pictures("now-first-launch", pages: 2)
        try open("chapter1", tab: "now"); try pictures("now-chapter1", pages: 5); try audit("now")
        try open("chapter4", tab: "now"); try pictures("now-chapter4", pages: 3)
        try open("storydone", tab: "now"); try pictures("now-story-done", pages: 3)
        try open("complete", tab: "now"); try pictures("now-complete", pages: 2)
        try open("chapter1", tab: "now", textSize: "UICTContentSizeCategoryAccessibilityL"); try pictures("now-large-text", pages: 4)
    }

    func testMap() throws {
        try open("chapter1", tab: "map"); try picture("map"); try audit("map")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.45)).doubleTap(); sleep(3)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.45)).doubleTap(); sleep(4); try picture("map-closer")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(3); try picture("map-tapped")
        try open("chapter1", tab: "story", [["mission": ["_0": "m20-tourist-trap"]]])
        tap("Show on map"); sleep(3); try picture("map-mission")
        try open("chapter1", tab: "progress", [["category": ["_0": "flamingos"]]])
        tap("Show on map"); sleep(4); try picture("map-flamingos")
    }

    func testProgress() throws {
        try open("chapter1", tab: "progress"); try pictures("progress", pages: 4); try audit("progress")
        app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast)
        tap("Trophies"); try pictures("trophies", pages: 3); try audit("trophies")
        for id in ["flamingos", "hoops", "fence-jewel", "animals", "story"] {
            try open("chapter1", tab: "progress", [["category": ["_0": id]]]); try pictures("category-\(id)", pages: 3)
        }
        try open("chapter4", tab: "progress", [["roadmap": [String: Any]()]]); try pictures("roadmap", pages: 2)
        try open("complete", tab: "progress"); try pictures("progress-complete")
    }

    func testStory() throws {
        try open("chapter1", tab: "story"); try pictures("story", pages: 3); try audit("story")
        tap("Choices"); try pictures("choices", pages: 4)
        tap("Endings"); try pictures("endings", pages: 1)
        for id in ["m20-tourist-trap", "m44-boobie-time", "m59-the-cartel-heist"] {
            try open("chapter1", tab: "story", [["mission": ["_0": id]]]); try pictures("mission-\(id)", pages: 4)
        }
        try audit("mission")
        try open("chapter1", tab: "story", [["flowchart": ["chapter": 1]]]); try picture("flowchart")
        try open("chapter1", tab: "story", [["mission": ["_0": "m20-tourist-trap"]]], textSize: "UICTContentSizeCategoryAccessibilityL")
        try pictures("mission-large-text", pages: 5)
        tap("Mark done"); sleep(4); try pictures("recap", pages: 2)
    }

    func testEntries() throws {
        let entries = (try? String(contentsOf: states.appendingPathComponent("entries.txt"), encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
        for id in entries { try open("chapter1", tab: "search", [["item": ["_0": id]]]); try pictures("entry-\(id)", pages: 2) }
        try open("chapter1", tab: "search", [["missable": ["_0": "miss-balcony-meditation"]]]); try pictures("missable", pages: 2)
        try open("chapter1", tab: "search"); try picture("search"); try audit("search")
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 5) { field.tap(); field.typeText("flamingo 13"); sleep(3); try picture("search-results") }
    }

    func testSheets() throws {
        try open("chapter1", tab: "now")
        tap("Playthrough"); try pictures("settings", pages: 4); try audit("settings")
        try open("chapter1", tab: "now"); tap("Ask"); try picture("ask")
        try open(nil, tab: "now")
        let offer = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'position' OR label CONTAINS[c] 'Already playing'")).firstMatch
        if offer.waitForExistence(timeout: 5) { offer.tap(); sleep(2); try pictures("position", pages: 2) }
    }
}
