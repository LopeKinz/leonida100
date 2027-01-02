import Foundation

enum AppLanguage: String, CaseIterable {
    case en, de

    static var preferred: AppLanguage {
        Locale.preferredLanguages.first?.hasPrefix("de") == true ? .de : .en
    }

    static var current: AppLanguage {
        UserDefaults.standard.string(forKey: "appLanguage").flatMap(AppLanguage.init(rawValue:)) ?? preferred
    }

    var locale: Locale { Locale(identifier: rawValue) }
    var name: String { self == .de ? "Deutsch" : "English" }
    static let german = Bundle.main.path(forResource: "de", ofType: "lproj").flatMap(Bundle.init(path:))
}

/// String properties passed through our own controls do not get SwiftUI's LocalizedStringKey lookup.
func ui(_ key: String, _ arguments: CustomStringConvertible...) -> String {
    let bundle = AppLanguage.current == .de ? AppLanguage.german : nil
    let format = bundle?.localizedString(forKey: key, value: key, table: nil) ?? key
    guard !arguments.isEmpty else { return format }
    // Use the same keys as SwiftUI, passing all values (including integers) as text.
    let pattern = format.replacingOccurrences(of: "%lld", with: "%@")
    return String(format: pattern, arguments: arguments.map { $0.description })
}

/// Only player-facing fields are translated. IDs, unlock rules, character names, coordinates,
/// codes and the original text used in the save key of a mission hint must stay stable.
struct GameText {
    let translations: [String: String]
    /// Also accept an English title copied from a guide while using the German interface.
    private let originals: [String: String]

    init(translations: [String: String]) {
        self.translations = translations
        originals = Dictionary(translations.filter { $0.key != $0.value && $0.key.count < 125 }.map { ($0.value, $0.key) },
                               uniquingKeysWith: { $0 < $1 ? $0 + " " + $1 : $1 + " " + $0 })
    }

    func alias(_ title: String?) -> String? { title.flatMap { originals[$0] } }

    func callAsFunction(_ source: String) -> String { translations[source] ?? source }

    private static let prose: Set<String> = [
        "beforeContinuing", "bridge", "chapterNote", "characterNotes", "choice", "consequence", "countNote",
        "deadline", "desc", "description", "endingsNote", "fencingHowItWorks", "goal", "guideCodes", "hours",
        "howItChanges", "howItWorks", "howToGet", "immediate", "jason", "keeps", "location", "longTerm", "loses",
        "lowers", "lucia", "mendez", "missableReason", "needs", "note", "notes", "outcome", "profileNote",
        "question", "quickTips", "raises", "regionNote", "relationship", "requirements", "reward", "rewards", "roadmap", "summary", "text",
        "timing", "tip", "tips", "tools", "tracking", "trigger", "trivia", "trophies", "unlockNote", "unlocks", "wait"
    ]

    func localized(_ raw: Data, file: String) throws -> Data {
        guard !translations.isEmpty, file != "places.json", !file.hasPrefix("map/") || file == "map/index.json" else { return raw }
        var keys = Self.prose
        if file == "checklist.json" || file == "map/index.json" || file == "chapters.json" { keys.formUnion(["name", "groupName"]) }
        keys.formUnion(["region", "label"])
        if file == "chapters.json" { keys.insert("pointOfNoReturn") }
        if file == "missions.json" { keys.formUnion(["name", "title"]) }
        if file == "missables.json" { keys.formUnion(["title", "trophyRisk"]) }
        if file == "trophies.json" { keys.formUnion(["title", "name"]) }
        if file == "choices.json" { keys.formUnion(["title", "name", "label", "mission", "criminalProfiles"]) }
        if file.hasPrefix("items/") { keys.formUnion(["kind", "group", "title"]) }
        func replace(_ node: Any, key: String) -> Any {
            if let value = node as? String {
                return keys.contains(key) || key == "effects" ? self(value) : value
            }
            if let list = node as? [Any] {
                // Effects are rule tags. The fence filter matches English item names in its tips.
                // Fence rows and mission hint rows translate their strings at display time.
                if key == "effects" || key == "fences" { return list }
                return list.map { replace($0, key: key) }
            }
            if var object = node as? [String: Any] {
                for (field, value) in object { object[field] = replace(value, key: field) }
                return object
            }
            return node
        }
        let root = try JSONSerialization.jsonObject(with: raw)
        return try JSONSerialization.data(withJSONObject: replace(root, key: ""))
    }
}
