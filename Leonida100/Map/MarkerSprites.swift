import SwiftUI
import UIKit

/// Finished marker images, drawn once per symbol and state.
@MainActor
final class MarkerSprites {
    static let shared = MarkerSprites()
    private var images: [String: UIImage] = [:]

    /// The layer's own symbol in a dark disc. Found: teal ring and a small check. Missed: a small cross.
    func marker(_ layer: MapLayerInfo, _ outcome: Playthrough.Outcome, data: GameData) -> UIImage {
        // Asked for every marker in every frame: the finished image comes before building the address.
        if let image = images["\(layer.key) \(outcome.rawValue) true"] { return image }
        let url = data.iconURL(layer), symbol = SymbolStore.shared.image(url)
        if symbol == nil { SymbolStore.shared.request(url) }
        return image("\(layer.key) \(outcome.rawValue) \(symbol != nil)", diameter: 34) { context, disc in
            self.drawDisc(context, disc, ring: outcome == .done ? .go : .inkSecondary.opacity(0.45))
            if let symbol {
                let scale = 22 / max(symbol.size.width, symbol.size.height, 1)
                let size = CGSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
                symbol.draw(in: CGRect(x: disc.midX - size.width / 2, y: disc.midY - size.height / 2, width: size.width, height: size.height),
                            blendMode: .normal, alpha: outcome == .open ? 1 : 0.6)
            } else {
                UIColor(layer.dotColor).setFill()
                UIBezierPath(ovalIn: disc.insetBy(dx: 11, dy: 11)).fill()
            }
            if outcome != .open { self.drawBadge(at: CGPoint(x: disc.maxX - 4, y: disc.minY + 4), isCheck: outcome == .done) }
        }
    }

    /// Number of markers; the ring fills up with those that are found or missed. A check at the end needs at least one that is found.
    func cluster(count: Int, found: Int, missed: Int) -> UIImage {
        let part = found + missed == count ? 12 : min(11, Int((Double(found + missed) / Double(count) * 12).rounded(.up)))
        let digits = String(count).count
        return image("cluster \(count) \(part) \(found > 0)", diameter: [36, 38, 44, 50][min(3, digits - 1)]) { context, disc in
            self.drawDisc(context, disc, ring: .inkSecondary.opacity(0.45))
            if part > 0 {
                let arc = UIBezierPath(arcCenter: CGPoint(x: disc.midX, y: disc.midY), radius: disc.width / 2 - 1.25, startAngle: -.pi / 2,
                                       endAngle: -.pi / 2 + .pi / 6 * CGFloat(part), clockwise: true)
                arc.lineWidth = 2.5
                UIColor(found > 0 ? Color.go : .missed).setStroke()
                arc.stroke()
            }
            let text = NSAttributedString(string: String(count), attributes: [
                .font: UIFont.systemFont(ofSize: digits < 3 ? 21 : 23, weight: .heavy, width: .compressed),
                .foregroundColor: UIColor(part == 12 && found > 0 ? Color.go : .ink),
            ])
            let size = text.size()
            text.draw(at: CGPoint(x: disc.midX - size.width / 2, y: disc.midY - size.height / 2))
            if part == 12 { self.drawBadge(at: CGPoint(x: disc.maxX - 4, y: disc.minY + 4), isCheck: found > 0) }
        }
    }

    private func image(_ key: String, diameter: CGFloat, draw: (CGContext, CGRect) -> Void) -> UIImage {
        if let image = images[key] { return image }
        let side = diameter + 20  // room for the shadow and the check
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { renderer in
            draw(renderer.cgContext, CGRect(x: 10, y: 10, width: diameter, height: diameter))
        }
        if images.count > 400 { images = [:] }  // about 50 MB; a frame needs fewer than 200
        images[key] = image
        return image
    }

    private func drawDisc(_ context: CGContext, _ disc: CGRect, ring: Color) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 2), blur: 6, color: UIColor.black.withAlphaComponent(0.4).cgColor)
        UIColor(Color.well).setFill()
        UIBezierPath(ovalIn: disc).fill()
        context.restoreGState()
        let line = UIBezierPath(ovalIn: disc.insetBy(dx: 1, dy: 1))
        line.lineWidth = 2
        UIColor(ring).setStroke()
        line.stroke()
    }

    private func drawBadge(at center: CGPoint, isCheck: Bool) {
        UIColor(Color.well).setFill()
        UIBezierPath(ovalIn: CGRect(x: center.x - 9, y: center.y - 9, width: 18, height: 18)).fill()
        UIColor(isCheck ? Color.go : .missed).setFill()
        UIBezierPath(ovalIn: CGRect(x: center.x - 7.5, y: center.y - 7.5, width: 15, height: 15)).fill()
        let mark = UIBezierPath()
        func line(_ points: [(CGFloat, CGFloat)]) {
            mark.move(to: CGPoint(x: center.x + points[0].0, y: center.y + points[0].1))
            for point in points.dropFirst() { mark.addLine(to: CGPoint(x: center.x + point.0, y: center.y + point.1)) }
        }
        if isCheck {
            line([(-3.5, 0.3), (-1, 2.8), (3.6, -2.6)])
        } else {
            line([(-2.6, -2.6), (2.6, 2.6)])
            line([(-2.6, 2.6), (2.6, -2.6)])
        }
        mark.lineWidth = 2.2
        mark.lineCapStyle = .round
        mark.lineJoinStyle = .round
        UIColor(isCheck ? Color.inkOnColor : .ink).setStroke()
        mark.stroke()
    }
}

extension MapLayerInfo {
    /// The layer's colour in the data, else one derived from its key, the same on every launch.
    var dotColor: Color {
        if let color = Color(hexString: color) { return color }
        let sum = key.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return Color(hue: Double(sum % 360) / 360, saturation: 0.6, brightness: 1)
    }
}
