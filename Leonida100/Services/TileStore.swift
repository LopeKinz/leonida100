import Foundation
import Observation
import UIKit

/// Map tiles of one style: memory, then disk, then the remote archive. Everything that shows
/// the map (map tab, hero, small previews) shares one store per style, and areas seen once
/// stay available offline.
@MainActor @Observable
final class TileStore {
    /// Goes up when new tiles can be drawn; tiles arriving together count once.
    private(set) var revision = 0
    /// The last tile request found no connection.
    private(set) var isOffline = false

    @ObservationIgnored private let archive: PMTilesArchive
    @ObservationIgnored private let folder: URL
    /// Newest last: what is on screen now is loaded before what was on screen a moment ago.
    @ObservationIgnored private var waiting: [Tile] = []
    @ObservationIgnored private var loading = Set<Tile>()
    @ObservationIgnored private var missing = Set<Tile>()
    /// Not saved on this phone and not loadable right now; asked for again after the pause.
    @ObservationIgnored private var unreachable = Set<Tile>()
    @ObservationIgnored private var announcing = false
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var pausedUntil = Date.distantPast
    @ObservationIgnored private weak var overviewSource: GameData?
    @ObservationIgnored private var overviewImage: UIImage?
    @ObservationIgnored private let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 96_000_000
        return cache
    }()

    struct Tile: Hashable, Sendable {
        let z: Int, x: Int, y: Int
        var name: String { "\(z)-\(x)-\(y)" }
    }

    static let root = Net.folder("tiles")
    private static let parallel = 8
    private static let queueLimit = 96

    private static var stores: [URL: TileStore] = [:]

    static func shared(_ url: URL) -> TileStore {
        if let store = stores[url] { return store }
        let store = TileStore(url: url)
        stores[url] = store
        return store
    }

    private init(url: URL) {
        archive = PMTilesArchive(url: url)
        // The archive name carries the map version, so a new map gets a new folder.
        folder = Self.root.appendingPathComponent(url.deletingPathExtension().lastPathComponent, isDirectory: true)
    }

    func image(_ tile: Tile) -> UIImage? { memory.object(forKey: tile.name as NSString) }

    /// Cache the alpha mask once per data set. Never write it over a downloaded tile.
    func overview(_ data: GameData) -> UIImage? {
        if overviewSource === data { return overviewImage }
        let n = MapOverview.side
        guard let source = CGDataProvider(data: data.mapOverview.pixels as CFData),
              let cg = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                               provider: source, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        overviewSource = data
        overviewImage = UIImage(cgImage: cg)
        return overviewImage
    }

    func request(_ tile: Tile) {
        guard !missing.contains(tile), !loading.contains(tile), !unreachable.contains(tile), image(tile) == nil else { return }
        waiting.removeAll { $0 == tile }
        waiting.append(tile)
        if waiting.count > Self.queueLimit { waiting.removeFirst(waiting.count - Self.queueLimit) }
        startNext()
    }

    /// Deletes the saved map areas; they load again when they are looked at.
    func clear() {
        memory.removeAllObjects()
        missing = []
        unreachable = []
        revision += 1
    }

    static func clearAll() async {
        let root = root
        await Task.detached { try? FileManager.default.removeItem(at: root) }.value
        for store in stores.values { store.clear() }
    }

    private func startNext() {
        while loading.count < Self.parallel, let tile = waiting.popLast() {
            loading.insert(tile)
            Task {
                do {
                    // While the connection is paused, saved tiles still load.
                    let (image, isDownload) = try await Self.load(tile, from: Date() >= pausedUntil ? archive : nil, folder: folder)
                    if let image {
                        memory.setObject(image, forKey: tile.name as NSString, cost: Int(image.size.width * image.size.height * image.scale * image.scale) * 4)
                        announce()
                    } else {
                        missing.insert(tile)
                    }
                    if isDownload {
                        failures = 0
                        if isOffline { isOffline = false }
                    }
                } catch {
                    unreachable.insert(tile)
                    pause()
                }
                loading.remove(tile)
                startNext()
            }
        }
    }

    /// Offline or a hiccup: waits a little longer after every failure instead of asking on each frame.
    private func pause() {
        guard Date() >= pausedUntil else { return }
        failures += 1
        let delay = min(60, 3 * pow(2, Double(failures)))
        pausedUntil = Date().addingTimeInterval(delay)
        if !isOffline { isOffline = true }
        Task {
            try? await Task.sleep(for: .seconds(delay))
            unreachable = []
            revision += 1  // redraw, which asks for the missing tiles again
        }
    }

    private func announce() {
        guard !announcing else { return }
        announcing = true
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            announcing = false
            revision += 1
        }
    }

    /// Without an archive only the saved copy counts. No image: the map has nothing there.
    nonisolated private static func load(_ tile: Tile, from archive: PMTilesArchive?, folder: URL) async throws -> (image: UIImage?, isDownload: Bool) {
        #if DEBUG && targetEnvironment(simulator)
        // Simulate a first visit offline without clearing the simulator's shared map cache.
        if ProcessInfo.processInfo.environment["PREVIEW_MAP_OFFLINE"] == "1" { throw URLError(.notConnectedToInternet) }
        #endif
        let file = folder.appendingPathComponent(tile.name)
        // Prepared here, off the main thread; otherwise the first draw would do it.
        if let body = try? Data(contentsOf: file), let image = UIImage(data: body) {
            return (await image.byPreparingForDisplay() ?? image, false)
        }
        guard let archive else { throw URLError(.notConnectedToInternet) }
        guard let body = try await archive.tile(z: tile.z, x: tile.x, y: tile.y), let image = UIImage(data: body) else { return (nil, true) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? body.write(to: file, options: .atomic)
        return (await image.byPreparingForDisplay() ?? image, true)
    }
}
