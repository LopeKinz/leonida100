import Foundation

/// Loads the game data: cached GitHub copy, else the copy bundled with the app,
/// then refreshes from GitHub in the background. A remote set is only cached
/// after every file decoded, so a broken push can never brick the app.
@MainActor
final class DataStore: ObservableObject {
    /// Raw base URL of the data repository's data/ folder. Change this if the repo moves.
    nonisolated static let remoteBase = URL(string: "https://raw.githubusercontent.com/LopeKinz/leonida100-data/main/data/")!

    @Published private(set) var data: GameData?
    @Published private(set) var sourceLabel = "Bundled"
    @Published private(set) var refreshing = false
    @Published private(set) var lastError: String?

    private let cacheDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("data", isDirectory: true)
    }()

    /// Called once at launch: local data first (decoded off the main thread, the map
    /// data is several MB), then the GitHub check.
    func start() async {
        if data == nil {
            let cache = cacheDir
            let bundleDir = Bundle.main.url(forResource: "data", withExtension: nil)
            let result: (GameData?, String, String?) = await Task.detached(priority: .userInitiated) {
                if let cached = try? Self.decode(readFile: { try Data(contentsOf: cache.appendingPathComponent($0)) }) {
                    return (cached, "GitHub (cached)", nil)
                }
                guard let bundleDir else { return (nil, "Bundled", "Bundled data folder missing") }
                do {
                    return (try Self.decode(readFile: { try Data(contentsOf: bundleDir.appendingPathComponent($0)) }), "Bundled", nil)
                } catch {
                    return (nil, "Bundled", "Bundled data invalid: \(error)")
                }
            }.value
            data = result.0
            sourceLabel = result.1
            lastError = result.2
        }
        await refresh()
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let manifestData = try await Self.fetchStatic("manifest.json")
            let manifest = try JSONDecoder().decode(Manifest.self, from: manifestData)
            // The map data alone is several MB: skip the download when nothing changed.
            if manifest.updated == data?.manifest.updated && manifest.files == data?.manifest.files {
                lastError = nil
                return
            }
            var files: [String: Data] = ["manifest.json": manifestData]
            try await withThrowingTaskGroup(of: (String, Data).self) { group in
                for name in manifest.files {
                    group.addTask { (name, try await Self.fetchStatic(name)) }
                }
                for try await (name, body) in group { files[name] = body }
            }
            let downloaded = files
            let fresh = try await Task.detached(priority: .userInitiated) {
                try Self.decode { name in
                    guard let body = downloaded[name] else { throw URLError(.fileDoesNotExist) }
                    return body
                }
            }.value
            try save(files)
            data = fresh
            sourceLabel = "GitHub"
            lastError = nil
        } catch {
            lastError = "Update failed: \(error.localizedDescription)"
        }
    }

    nonisolated private static func fetchStatic(_ name: String) async throws -> Data {
        var request = URLRequest(url: remoteBase.appendingPathComponent(name))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        let (body, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return body
    }

    private func save(_ files: [String: Data]) throws {
        let fm = FileManager.default
        let tmp = cacheDir.deletingLastPathComponent().appendingPathComponent("data-new", isDirectory: true)
        try? fm.removeItem(at: tmp)
        for (name, body) in files {
            let url = tmp.appendingPathComponent(name)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try body.write(to: url)
        }
        try? fm.removeItem(at: cacheDir)
        try fm.moveItem(at: tmp, to: cacheDir)
    }

    nonisolated private static func decode(readFile: (String) throws -> Data) throws -> GameData {
        let manifest = try load(Manifest.self, "manifest.json", readFile)
        var mapPoints: [String: [MapPoint]] = [:]
        for name in manifest.files where name.hasPrefix("map/") && name != "map/index.json" {
            for layer in try load(MapFile.self, name, readFile).layers { mapPoints[layer.key, default: []] += layer.points }
        }
        let map = manifest.files.contains("map/index.json") ? try load(MapIndex.self, "map/index.json", readFile).mergingDuplicateLayers() : nil
        var items: [String: ItemFile] = [:]
        for name in manifest.files where name.hasPrefix("items/") {
            let file = try load(ItemFile.self, name, readFile)
            items[file.category] = file
        }
        return GameData(
            manifest: manifest,
            checklist: try load(ChecklistFile.self, "checklist.json", readFile),
            itemsByCategory: items,
            chapters: try load(ChaptersFile.self, "chapters.json", readFile),
            missions: try load(MissionsFile.self, "missions.json", readFile),
            missables: try load(MissablesFile.self, "missables.json", readFile),
            trophies: try load(TrophiesFile.self, "trophies.json", readFile),
            choices: try load(ChoicesFile.self, "choices.json", readFile),
            map: map,
            mapPoints: mapPoints
        )
    }

    nonisolated private static func load<T: Decodable>(_ type: T.Type, _ name: String, _ readFile: (String) throws -> Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: try readFile(name))
        } catch {
            throw NSError(domain: "Data", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(name): \(error)"])
        }
    }
}
