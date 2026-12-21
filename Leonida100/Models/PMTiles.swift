import Foundation
import UIKit

/// Minimal reader for a remote PMTiles v3 archive (https://github.com/protomaps/PMTiles/blob/main/spec/v3/spec.md):
/// header + directories via HTTP range requests, tiles fetched one by one.
actor PMTilesArchive {
    nonisolated let url: URL

    private struct Header {
        let rootOffset, rootLength, leafOffset, dataOffset: UInt64
        let internalCompression: UInt8
    }

    private struct Entry {
        let tileId: UInt64
        let offset: UInt64
        let length: UInt64
        let runLength: UInt64
    }

    private var header: Header?
    private var directories: [UInt64: [Entry]] = [:]

    init(url: URL) { self.url = url }

    func tile(z: Int, x: Int, y: Int) async throws -> Data? {
        let h = try await loadHeader()
        let id = Self.tileId(z: z, x: x, y: y)
        var dirOffset = h.rootOffset
        var dirLength = h.rootLength
        for _ in 0..<4 {
            let entries = try await directory(offset: dirOffset, length: dirLength, compression: h.internalCompression)
            guard let entry = Self.find(entries, id) else { return nil }
            if entry.runLength > 0 {
                return try await range(h.dataOffset + entry.offset, entry.length)
            }
            dirOffset = h.leafOffset + entry.offset
            dirLength = entry.length
        }
        return nil
    }

    private func loadHeader() async throws -> Header {
        if let header { return header }
        let b = [UInt8](try await range(0, 127))
        guard b.count >= 127, String(bytes: b[0..<7], encoding: .ascii) == "PMTiles", b[7] == 3 else {
            throw URLError(.cannotParseResponse)
        }
        func u64(_ at: Int) -> UInt64 { (0..<8).reduce(UInt64(0)) { $0 | UInt64(b[at + $1]) << (8 * UInt64($1)) } }
        let h = Header(rootOffset: u64(8), rootLength: u64(16), leafOffset: u64(40), dataOffset: u64(56),
                       internalCompression: b[97])
        header = h
        return h
    }

    private func directory(offset: UInt64, length: UInt64, compression: UInt8) async throws -> [Entry] {
        if let cached = directories[offset] { return cached }
        var raw = try await range(offset, length)
        if compression == 2 { raw = try Self.gunzip(raw) }
        let entries = try Self.parseDirectory([UInt8](raw))
        directories[offset] = entries
        return entries
    }

    private func range(_ offset: UInt64, _ length: UInt64) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("bytes=\(offset)-\(offset + length - 1)", forHTTPHeaderField: "Range")
        request.timeoutInterval = 20
        let (body, response) = try await URLSession.shared.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 206 || status == 200 else {
            throw URLError(.badServerResponse)
        }
        return body
    }

    private static func parseDirectory(_ b: [UInt8]) throws -> [Entry] {
        var pos = 0
        func varint() throws -> UInt64 {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while true {
                guard pos < b.count, shift < 64 else { throw URLError(.cannotParseResponse) }
                let byte = b[pos]
                pos += 1
                result |= UInt64(byte & 0x7f) << shift
                if byte & 0x80 == 0 { return result }
                shift += 7
            }
        }
        let n = Int(try varint())
        var ids = [UInt64](repeating: 0, count: n)
        var runs = ids, lengths = ids, offsets = ids
        var last: UInt64 = 0
        for i in 0..<n { last += try varint(); ids[i] = last }
        for i in 0..<n { runs[i] = try varint() }
        for i in 0..<n { lengths[i] = try varint() }
        for i in 0..<n {
            let v = try varint()
            offsets[i] = (v == 0 && i > 0) ? offsets[i - 1] + lengths[i - 1] : v &- 1
        }
        return (0..<n).map { Entry(tileId: ids[$0], offset: offsets[$0], length: lengths[$0], runLength: runs[$0]) }
    }

    private static func find(_ entries: [Entry], _ id: UInt64) -> Entry? {
        var lo = 0, hi = entries.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if entries[mid].tileId < id { lo = mid + 1 } else if entries[mid].tileId > id { hi = mid - 1 } else { return entries[mid] }
        }
        guard hi >= 0 else { return nil }
        let e = entries[hi]
        if e.runLength == 0 || id - e.tileId < e.runLength { return e }
        return nil
    }

    /// Hilbert-curve tile id as defined by the PMTiles spec.
    static func tileId(z: Int, x: Int, y: Int) -> UInt64 {
        var acc: UInt64 = 0
        for i in 0..<z { acc += UInt64(1) << UInt64(2 * i) }
        var tx = x, ty = y, d: UInt64 = 0
        var s = (1 << z) / 2
        while s > 0 {
            let rx = (tx & s) > 0 ? 1 : 0
            let ry = (ty & s) > 0 ? 1 : 0
            d += UInt64(s) * UInt64(s) * UInt64((3 * rx) ^ ry)
            if ry == 0 {
                if rx == 1 {
                    tx = s - 1 - tx
                    ty = s - 1 - ty
                }
                swap(&tx, &ty)
            }
            s /= 2
        }
        return acc + d
    }

    /// Strips the gzip wrapper; Apple's `.zlib` algorithm decodes raw DEFLATE.
    private static func gunzip(_ data: Data) throws -> Data {
        let b = [UInt8](data)
        guard b.count > 18, b[0] == 0x1f, b[1] == 0x8b else { return data }
        let flags = b[3]
        var pos = 10
        if flags & 0x04 != 0 { pos += 2 + Int(b[pos]) + Int(b[pos + 1]) << 8 }
        if flags & 0x08 != 0 { while pos < b.count && b[pos] != 0 { pos += 1 }; pos += 1 }
        if flags & 0x10 != 0 { while pos < b.count && b[pos] != 0 { pos += 1 }; pos += 1 }
        if flags & 0x02 != 0 { pos += 2 }
        guard pos < b.count - 8 else { throw URLError(.cannotDecodeContentData) }
        let deflate = Data(b[pos..<(b.count - 8)]) as NSData
        return try deflate.decompressed(using: .zlib) as Data
    }
}

/// Loads and caches map tiles for the SwiftUI map; bumps `revision` so the canvas redraws.
@MainActor
final class TileLoader: ObservableObject {
    @Published private(set) var revision = 0
    private var archive: PMTilesArchive?
    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 250
        return c
    }()
    private var inFlight = Set<String>()
    private var missing = Set<String>()

    func use(_ url: URL) {
        if archive?.url != url {
            archive = PMTilesArchive(url: url)
            cache.removeAllObjects()
            missing.removeAll()
        }
    }

    func image(z: Int, x: Int, y: Int) -> UIImage? {
        cache.object(forKey: "\(z)/\(x)/\(y)" as NSString)
    }

    func request(z: Int, x: Int, y: Int) {
        let key = "\(z)/\(x)/\(y)"
        guard let archive, cache.object(forKey: key as NSString) == nil,
              !inFlight.contains(key), !missing.contains(key) else { return }
        inFlight.insert(key)
        Task {
            defer { inFlight.remove(key) }
            do {
                if let body = try await archive.tile(z: z, x: x, y: y), let image = UIImage(data: body) {
                    cache.setObject(image, forKey: key as NSString)
                    revision += 1
                } else {
                    missing.insert(key)
                }
            } catch {
                // Network hiccup: leave it out of `missing` so the next pan retries.
            }
        }
    }
}

/// Marker symbols, fetched once per launch (URLCache keeps them on disk between launches).
@MainActor
final class IconLoader: ObservableObject {
    @Published private(set) var revision = 0
    private var images: [URL: UIImage] = [:]
    private var requested = Set<URL>()

    func image(_ url: URL?) -> UIImage? { url.flatMap { images[$0] } }

    func request(_ url: URL?) {
        guard let url, !requested.contains(url) else { return }
        requested.insert(url)
        Task {
            guard let result = try? await URLSession.shared.data(from: url), let image = UIImage(data: result.0) else {
                requested.remove(url)  // retry on next request
                return
            }
            images[url] = image
            revision += 1
        }
    }
}
