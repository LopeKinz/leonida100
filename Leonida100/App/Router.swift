import SwiftUI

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
    case missionGuide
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

enum AppSheet: Hashable, Identifiable {
    case playthroughs
    case ask
    /// "Where are you in the story?"
    case position
    case recap(chapter: Int)

    var id: Self { self }
}

/// Where the player is in the app. One stack per tab, one sheet at a time.
@MainActor @Observable
final class Router {
    private(set) var tab: AppTab = .now
    var paths: [AppTab: [Route]] = [:]
    var sheet: AppSheet?
    var mapFocus: MapFocus?
    /// Goes up when the selected tab is tapped again on its first page.
    private(set) var scrollToTop: [AppTab: Int] = [:]

    /// Pushes a screen onto the current tab.
    func open(_ route: Route) { paths[tab, default: []].append(route) }

    func showOnMap(_ focus: MapFocus) {
        sheet = nil
        mapFocus = focus
        paths[.map] = []
        tab = .map
    }

    /// Tapping the current tab again goes back to its first page, then to the top of it.
    func select(_ new: AppTab) {
        if new != tab {
            tab = new
        } else if paths[new]?.isEmpty == false {
            paths[new] = []
        } else {
            scrollToTop[new, default: 0] += 1
        }
    }

    func path(_ tab: AppTab) -> Binding<[Route]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }

    // MARK: - Relaunch

    private struct Saved: Codable {
        let tab: AppTab
        let paths: [AppTab: [Route]]
        let date: Date
    }

    private static let key = "lastPlace"

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(Saved(tab: tab, paths: paths, date: Date())), forKey: Self.key)
    }

    /// Back to where you were if that was within the last hour; otherwise the app opens on Now.
    func restore() {
        guard let body = UserDefaults.standard.data(forKey: Self.key), let saved = try? JSONDecoder().decode(Saved.self, from: body),
              saved.date.timeIntervalSinceNow > -3600 else { return }
        // Used once: should that screen ever crash, the next start is on Now again.
        UserDefaults.standard.removeObject(forKey: Self.key)
        tab = saved.tab
        paths = saved.paths
    }
}
