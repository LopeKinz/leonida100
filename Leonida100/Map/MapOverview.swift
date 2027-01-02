import Foundation

/// A schematic for the part of the map whose street tiles have not loaded. The glow comes
/// from the bundled point coordinates, independent of filters. It makes no claims about roads.
struct MapOverview: Sendable {
    static let side = 512
    let pixels: Data

    /// One inexpensive pass while GameData is built off the main thread. Use a summed-area
    /// table to measure density at two distances without visiting every pin for every pixel.
    init(points: [String: [MapPoint]]) {
        let n = Self.side, stride = n + 1
        var counts = [Int](repeating: 0, count: stride * stride)
        for layer in points.values {
            for point in layer where (0...1).contains(point.x) && (0...1).contains(point.y) {
                let x = min(n - 1, Int(point.x * Double(n)))
                let y = min(n - 1, Int(point.y * Double(n)))
                counts[(y + 1) * stride + x + 1] = 1
            }
        }
        for y in 1...n {
            var sum = 0
            for x in 1...n {
                let i = y * stride + x
                sum += counts[i]
                counts[i] = sum + counts[i - stride]
            }
        }
        func density(_ x: Int, _ y: Int, _ r: Int) -> Int {
            let a = max(x - r, 0), b = min(x + r + 1, n)
            let top = max(y - r, 0) * stride, bottom = min(y + r + 1, n) * stride
            return counts[bottom + b] - counts[bottom + a] - counts[top + b] + counts[top + a]
        }
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        for y in 0..<n {
            for x in 0..<n {
                let wide = density(x, y, 10), near = density(x, y, 2)
                let light = 78 * wide / (wide + 12) + 60 * near / (near + 3) + 45 * density(x, y, 0)
                bytes[(y * n + x) * 4 + 3] = UInt8(light)
            }
        }
        pixels = Data(bytes)
    }

    /// Step in map units, anchored to the map so the grid moves with the pins.
    static func gridStep(for camera: MapCamera) -> Double {
        pow(2, (log2(64 / camera.scale)).rounded(.up))
    }
}
