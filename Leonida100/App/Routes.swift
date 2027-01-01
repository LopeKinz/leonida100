import Foundation

enum AppTab: String, Codable, CaseIterable { case now, map, progress, story, search }

/// Every screen that can be pushed. Ids only, so a path survives data updates and relaunches.
enum Route: Hashable, Codable {
    case mission(String)
    case category(String)
    case item(String)
    case missable(String)
    case trophy(String)
    /// The way to the platinum trophy, step by step.
    case roadmap
    case chapterPlan
    case planFrom(String)
    case missionGuide
    case codeBook(String)
    case flowchart(chapter: Int)
}

/// What the Map tab shows instead of the player's own layers.
enum MapFocus: Hashable, Codable {
    case category(String)
    case item(String)
    case mission(String)
    case missable(String)
    /// A name on the map; the player's own layers stay.
    case place(String)
    /// Exact pins for a chapter trip or a search result.
    case stops([String], selected: String?)
}
