import SwiftUI

/// A stretch of the vertical road next to a row.
enum RoadPiece { case none, open, lit }

/// One stop on a vertical road that runs through consecutive rows without a gap. The part
/// behind you is lit; ticking a stop drives the light on to the next one.
struct RoadStop<Marker: View, Content: View>: View {
    let above: RoadPiece
    let below: RoadPiece
    /// How far down the middle of the marker is, to put it beside the first line of a long text; nil = halfway.
    var markerY: CGFloat?
    @ViewBuilder let marker: Marker
    @ViewBuilder let content: Content

    private let column: CGFloat = 44
    /// The 30 pt marker, not its 44 pt touch area, sits on the page margin.
    private let inset = Space.margin - 7

    var body: some View {
        HStack(alignment: markerY == nil ? .center : .top, spacing: 10) {
            marker.frame(width: column).alignmentGuide(.top) { $0.height / 2 - (markerY ?? $0.height / 2) }
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, inset)
        .padding(.trailing, Space.margin)
        .background(alignment: .leading) {
            VStack(spacing: 0) {
                RoadSegment(piece: above).frame(height: markerY)
                RoadSegment(piece: below)
            }
            .frame(width: column)
            .padding(.leading, inset)
        }
    }
}

private struct RoadSegment: View {
    let piece: RoadPiece
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Rectangle().fill(.well).frame(width: 16)
            Rectangle().fill(.road).frame(width: 10)
            VerticalLine()
                .stroke(Color.ink.opacity(0.55), style: StrokeStyle(lineWidth: 1.6, dash: [6, 7]))
            Rectangle().fill(.go).frame(width: 10)
                .scaleEffect(y: piece == .lit ? 1 : 0, anchor: .top)
        }
        .frame(maxHeight: .infinity)
        .opacity(piece == .none ? 0 : 1)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: piece)
        .accessibilityHidden(true)
    }
}

private struct VerticalLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
    }
}

// MARK: - Barrier

/// Diagonal warning stripes. Reserved for points of no return.
struct HazardStripes: Shape {
    var stripe: CGFloat = 14

    func path(in rect: CGRect) -> Path {
        Path { path in
            var x = rect.minX - rect.height
            while x < rect.maxX {
                path.move(to: CGPoint(x: x, y: rect.maxY))
                path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
                path.addLine(to: CGPoint(x: x + rect.height + stripe, y: rect.minY))
                path.addLine(to: CGPoint(x: x + stripe, y: rect.maxY))
                path.closeSubpath()
                x += stripe * 2
            }
        }
    }
}

/// Full-width band between two strips of barrier tape.
struct HazardBand<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            tape
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.margin)
                .padding(.vertical, 12)
            tape
        }
        .background(.well)
    }

    private var tape: some View {
        HazardStripes().fill(.caution).frame(height: 7).clipped().accessibilityHidden(true)
    }
}

/// The end of a plan: here the road is closed behind you.
struct HazardGate: View {
    var body: some View {
        HazardStripes(stripe: 7)
            .fill(.caution)
            .background(.well)
            .frame(width: 32, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.page, lineWidth: 4).padding(-2))
            .accessibilityHidden(true)
    }
}
