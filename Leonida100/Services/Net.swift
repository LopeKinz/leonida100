import Foundation
import os

/// Everything the app loads by itself goes through this session: no cookies, own disk cache.
enum Net {
    /// Hosts the app contacts without a tap. PRIVACY.md names the same ones; a data file can
    /// never make the app talk to anyone else.
    static let hosts: Set<String> = ["raw.githubusercontent.com", "jeanropke.github.io", "map-tiles.b-cdn.net"]

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 8_000_000, diskCapacity: 200_000_000, directory: folder("http"))
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    static func folder(_ name: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(name, isDirectory: true)
    }

    /// Tiles, symbols and photos: https and a known host only.
    static func loadable(_ string: String?) -> URL? {
        guard let url = webURL(string), let host = url.host(), hosts.contains(host.lowercased()) else { return nil }
        return url
    }

    /// Symbols and photos never change under the same address, so a saved copy is always good enough.
    static func data(from url: URL, limit: Int, policy: URLRequest.CachePolicy = .returnCacheDataElseLoad) async throws -> Data {
        let request = URLRequest(url: url, cachePolicy: policy)
        let (body, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            // A saved error page would be served forever.
            session.configuration.urlCache?.removeCachedResponse(for: request)
            throw URLError(.badServerResponse)
        }
        guard body.count <= limit else { throw URLError(.dataLengthExceedsMaximum) }
        return body
    }
}

/// Links people tap come from the downloaded data files: only https addresses may be used,
/// never other schemes (tel:, sms:, app deep links) a tampered file could slip in.
func webURL(_ string: String?) -> URL? {
    guard let string, let url = URL(string: string), url.scheme?.lowercased() == "https", url.host() != nil else { return nil }
    return url
}

enum Log {
    static let subsystem = "com.leonida100.app"
    static let data = Logger(subsystem: subsystem, category: "data")
    static let map = Logger(subsystem: subsystem, category: "map")
    static let progress = Logger(subsystem: subsystem, category: "progress")
}

extension Error {
    /// The work was stopped on purpose; nothing to report.
    var isCancellation: Bool { self is CancellationError || (self as? URLError)?.code == .cancelled }

    /// What happened and what it means, in the player's words.
    var plainMessage: String {
        if self is GameData.LoadError { return "The download did not look right, so nothing was changed." }
        switch (self as? URLError)?.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return "You are offline. Everything you have opened before still works."
        case .timedOut, .cannotConnectToHost, .cannotFindHost:
            return "The server did not answer. Try again in a minute."
        case .dataLengthExceedsMaximum, .cannotParseResponse, .badServerResponse, .cannotDecodeContentData:
            return "The download did not look right, so nothing was changed."
        default:
            return "Something unexpected happened. Your progress is safe."
        }
    }
}

/// Keeps a cache folder below its budget: oldest files go first. Inside LiveContainer the
/// system never clears caches, so the app has to.
enum DiskCache {
    static let tileBudget = 250_000_000

    static func size(of folder: URL) -> Int { files(in: folder).reduce(0) { $0 + $1.size } }

    static func trim(_ folder: URL, to budget: Int) {
        var files = files(in: folder), total = files.reduce(0) { $0 + $1.size }
        guard total > budget else { return }
        files.sort { $0.date < $1.date }
        for file in files where total > budget * 8 / 10 {
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    private static func files(in folder: URL) -> [(url: URL, size: Int, date: Date)] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys)?.allObjects as? [URL] ?? []
        return all.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), let size = values.fileSize else { return nil }
            return (url, size, values.contentModificationDate ?? .distantPast)
        }
    }
}
