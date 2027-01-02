import Foundation

enum AppTab: String, Codable, CaseIterable { case now, map, progress, story, search }

enum ChapterList: String, Codable {
    case deadlines, missions, activities
}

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
    case chapterList(ChapterList)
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
    /// Exact pins from the guide or search, independent of the player's saved tour.
    case stops([String], selected: String?)
    case trip([String], selected: String?)
    case tripPreview([String], selected: String?)
}
