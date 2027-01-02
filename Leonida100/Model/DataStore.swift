import CryptoKit
import Foundation
import Observation

/// Loads the game data: the newer of the copy bundled with the app and the one saved from
/// GitHub, then looks for updates. A download is only saved after every file decoded, so a
/// broken push can never break the app.
@MainActor @Observable
final class DataStore {
    /// Raw base URL of the data repository's data/ folder. Change this if the repo moves.
    nonisolated static let remoteBase = URL(string: "https://raw.githubusercontent.com/LopeKinz/leonida100-data/main/data/")!

    private(set) var data: GameData?
    private(set) var refreshing = false
    /// Why the data could not be loaded or updated, in the player's words.
    private(set) var problem: String?
    /// GitHub has data that only a newer version of the app can read.
    private(set) var needsNewerApp = false
    private(set) var lastCheck: Date?
    private(set) var lastDownload: (changed: Int, total: Int)?
    private(set) var changedGlitches = Set<String>()
    /// Spawn areas of the map files that are decoded on demand, by layer key.
    private(set) var spawns: [String: [SpawnPoint]] = [:]
    private(set) var loadingLayers = false

    @ObservationIgnored private var requestedFiles = Set<String>()
    @ObservationIgnored private let saved = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("data", isDirectory: true)

    /// Local data, decoded off the main thread.
    func load(language: AppLanguage) async {
        guard data?.language != language else { return }
        let previous = data
        let folders = (saved, Bundle.main.url(forResource: "data", withExtension: nil))
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try Self.newest(saved: folders.0, bundled: folders.1, language: language)
            }.value
            guard !Task.isCancelled, language == AppLanguage.current else { return }
            if let data, data !== previous, data.manifest.updated > result.manifest.updated { return await load(language: language) }
            if previous != nil { requestedFiles = []; spawns = [:] }
            data = result
            problem = nil
        } catch {
            Log.data.error("local data unreadable: \(String(describing: error), privacy: .public)")
            problem = ui("The game data in this app could not be read. Connect to the internet and try again.")
        }
    }

    nonisolated private static func newest(saved: URL, bundled: URL?, language: AppLanguage) throws -> GameData {
        func updated(_ folder: URL?) -> String? {
            guard let folder, let body = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")) else { return nil }
            return (try? JSONDecoder().decode(Manifest.self, from: body))?.updated
        }
        // On a tie the bundled copy wins: it was made for this version of the app.
        let savedFirst = (updated(saved) ?? "") > (updated(bundled) ?? "")
        var failure: Error = CocoaError(.fileNoSuchFile)
        for folder in savedFirst ? [saved, bundled] : [bundled, saved] {
            guard let folder else { continue }
            do {
                return try GameData(directory: folder, language: language) { try Data(contentsOf: folder.appendingPathComponent($0)) }
            } catch { failure = error }
        }
        throw failure
    }

    /// Looks for updates if that has not happened in the last hours.
    func refreshIfStale() async {
        if let lastCheck, lastCheck.timeIntervalSinceNow > -6 * 3600 { return }
        await refresh()
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let body = try await Self.fetch("manifest.json")
            let manifest = try JSONDecoder().decode(Manifest.self, from: body)
            needsNewerApp = manifest.schemaVersion > GameData.supportedSchema
            // The map data alone is several MB: skip the download when nothing changed.
            if needsNewerApp || !manifest.shouldDownload(over: data?.manifest) {
                lastCheck = Date()
                if data != nil { problem = nil }
                return
            }
            guard manifest.hasConsistentFiles, manifest.files.allSatisfy(Self.isSafe) else { throw URLError(.cannotParseResponse) }
            let folderURL = data?.directory
            let local = try await Task.detached(priority: .utility) {
                try Self.reusableFiles(in: folderURL, for: manifest)
            }.value
            var files = local
            files["manifest.json"] = body
            let missing = manifest.files.filter { local[$0] == nil }
            try await withThrowingTaskGroup(of: (String, Data).self) { group in
                var iterator = missing.makeIterator()
                for _ in 0..<min(6, missing.count) {
                    if let name = iterator.next() { group.addTask { (name, try await Self.fetch(name)) } }
                }
                while let (name, bytes) = try await group.next() {
                    guard manifest.sha256?[name].map({ Self.digest(bytes) == $0 }) ?? true else {
                        // A CDN can still serve the previous revision. Keep the known-good local copy.
                        throw URLError(.cannotDecodeContentData)
                    }
                    files[name] = bytes
                    if let next = iterator.next() { group.addTask { (next, try await Self.fetch(next)) } }
                }
            }
            try Task.checkCancellation()
            let downloaded = files, folder = saved
            let refreshed = try await Task.detached(priority: .userInitiated) {
                let fresh = try GameData(directory: folder, language: AppLanguage.current) { name in
                    guard let body = downloaded[name] else { throw URLError(.fileDoesNotExist) }
                    return body
                }
                try Self.save(downloaded, to: folder)
                return fresh
            }.value
            changedGlitches = data.map { refreshed.changedGlitches(since: $0) } ?? []
            data = refreshed
            if data?.language != AppLanguage.current { await load(language: AppLanguage.current) }
            lastCheck = Date()
            lastDownload = (missing.count, manifest.files.count)
            requestedFiles = []
            spawns = [:]
            problem = nil
        } catch where error.isCancellation {
            return
        } catch {
            Log.data.error("refresh failed: \(String(describing: error), privacy: .public)")
            // A failed connection is tried again soon, broken data only after the usual hours.
            if !(error is URLError) { lastCheck = Date() }
            problem = data == nil ? ui("The game data could not be downloaded. Check your connection and try again.") : error.plainMessage
        }
    }

    /// Compare the actual bytes, including files from older bundles without a hash list.
    nonisolated private static func reusableFiles(in folder: URL?, for manifest: Manifest) throws -> [String: Data] {
        guard let folder, let digests = manifest.sha256 else { return [:] }
        var result: [String: Data] = [:]
        for (name, hash) in digests {
            try Task.checkCancellation()
            if let bytes = try? Data(contentsOf: folder.appendingPathComponent(name)), digest(bytes) == hash {
                result[name] = bytes
            }
        }
        return result
    }

    nonisolated private static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    /// File names come from the download: nothing may point outside the data folder.
    nonisolated static func isSafe(_ name: String) -> Bool {
        name.hasSuffix(".json") && !name.hasPrefix("/") && !name.contains("..")
            && name.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || "-_./".unicodeScalars.contains($0)) }
    }

    nonisolated private static func fetch(_ name: String) async throws -> Data {
        try await Net.data(from: remoteBase.appendingPathComponent(name), limit: 20_000_000, policy: .reloadIgnoringLocalCacheData)
    }

    nonisolated private static func save(_ files: [String: Data], to folder: URL) throws {
        let fm = FileManager.default
        var new = folder.deletingLastPathComponent().appendingPathComponent("data-new", isDirectory: true)
        try? fm.removeItem(at: new)
        for (name, body) in files {
            let url = new.appendingPathComponent(name)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try body.write(to: url)
        }
        // It can be downloaded again, so it does not belong in the device backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? new.setResourceValues(values)
        if fm.fileExists(atPath: folder.path) {
            _ = try fm.replaceItemAt(folder, withItemAt: new)
        } else {
            try fm.moveItem(at: new, to: folder)
        }
    }

    // MARK: - Spawn areas

    /// Decodes the map files behind the given layers if that has not happened yet.
    func loadLayers(_ keys: Set<String>) {
        guard let data else { return }
        let files = Set((data.map?.layers ?? []).filter { keys.contains($0.key) }.map(\.file))
            .intersection(data.lazyFiles).subtracting(requestedFiles)
        guard !files.isEmpty else { return }
        requestedFiles.formUnion(files)
        loadingLayers = true
        Task {
            let folder = data.directory
            let loaded: [String: [SpawnPoint]] = await Task.detached(priority: .userInitiated) {
                var points: [String: [SpawnPoint]] = [:]
                for file in files {
                    guard let body = try? Data(contentsOf: folder.appendingPathComponent(file)),
                          let map = try? JSONDecoder().decode(MapFile<SpawnPoint>.self, from: body) else { continue }
                    for layer in map.layers { points[layer.key, default: []] += layer.points }
                }
                return points
            }.value
            loadingLayers = false
            guard self.data === data else { return }  // replaced by an update meanwhile
            spawns.merge(loaded) { _, new in new }
        }
    }
}
