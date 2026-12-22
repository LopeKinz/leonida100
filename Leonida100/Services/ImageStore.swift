import Foundation
import ImageIO
import Observation
import UIKit

/// The source map's symbols (small PNGs), fetched once and kept by the session's disk cache.
@MainActor @Observable
final class SymbolStore {
    static let shared = SymbolStore()

    private(set) var revision = 0
    @ObservationIgnored private var images: [URL: UIImage] = [:]
    @ObservationIgnored private var requested = Set<URL>()
    @ObservationIgnored private var announcing = false

    func image(_ url: URL?) -> UIImage? { url.flatMap { images[$0] } }

    func request(_ url: URL?) {
        guard let url = Net.loadable(url?.absoluteString), requested.insert(url).inserted else { return }
        Task {
            do {
                guard let image = UIImage(data: try await Net.data(from: url, limit: 1_000_000)) else { return }
                images[url] = image
                announce(after: .milliseconds(50))
            } catch {
                // The server has no such picture: asking again would not change that.
                if (error as? URLError)?.code == .badServerResponse { return }
                try? await Task.sleep(for: .seconds(20))
                requested.remove(url)  // may be asked for again
                announce(after: .zero)
            }
        }
    }

    private func announce(after delay: Duration) {
        guard !announcing else { return }
        announcing = true
        Task {
            try? await Task.sleep(for: delay)
            announcing = false
            revision += 1
        }
    }
}

/// In-game photos (2560 x 1440), scaled down while decoding so a detail page needs
/// about 1 MB of memory instead of 15.
@MainActor
final class PhotoStore {
    static let shared = PhotoStore()

    private var loading: [URL: Task<UIImage, Error>] = [:]
    private let memory: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.totalCostLimit = 60_000_000
        return cache
    }()

    func cached(_ url: URL) -> UIImage? { memory.object(forKey: url as NSURL) }

    func load(_ url: URL) async throws -> UIImage {
        if let image = cached(url) { return image }
        let task = loading[url] ?? Task {
            let body = try await Net.data(from: url, limit: 12_000_000)
            return try await Task.detached(priority: .userInitiated) { try Self.downsample(body, to: 1290) }.value
        }
        loading[url] = task
        defer { loading[url] = nil }
        let image = try await task.value
        memory.setObject(image, forKey: url as NSURL, cost: Int(image.size.width * image.size.height) * 4)
        return image
    }

    nonisolated private static func downsample(_ body: Data, to pixels: Int) throws -> UIImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        guard let source = CGImageSourceCreateWithData(body as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw URLError(.cannotDecodeContentData)
        }
        return UIImage(cgImage: image)
    }
}
