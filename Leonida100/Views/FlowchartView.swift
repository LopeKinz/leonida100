import SwiftUI

/// Draws a chapter flowchart top-to-bottom: each node sits on the layer of its longest
/// path from a root, nodes of one layer are spread horizontally.
struct FlowchartView: View {
    let chart: Flowchart
    let title: String

    private let nodeSize = CGSize(width: 170, height: 64)
    private let gap = CGSize(width: 24, height: 56)

    private var positions: [String: CGPoint] {
        var layer: [String: Int] = [:]
        for node in chart.nodes { layer[node.id] = 0 }
        // Longest-path layering; capped at node count so a cycle cannot loop forever.
        for _ in 0..<chart.nodes.count {
            var changed = false
            for edge in chart.edges {
                guard let from = layer[edge.from], let to = layer[edge.to] else { continue }
                if to < from + 1 && from + 1 < chart.nodes.count {
                    layer[edge.to] = from + 1
                    changed = true
                }
            }
            if !changed { break }
        }
        var rows: [Int: [String]] = [:]
        for node in chart.nodes { rows[layer[node.id] ?? 0, default: []].append(node.id) }
        let widest = rows.values.map(\.count).max() ?? 1
        let canvasWidth = CGFloat(widest) * (nodeSize.width + gap.width)
        var result: [String: CGPoint] = [:]
        for (row, ids) in rows {
            let rowWidth = CGFloat(ids.count) * (nodeSize.width + gap.width)
            let startX = (canvasWidth - rowWidth) / 2 + (nodeSize.width + gap.width) / 2
            for (i, id) in ids.enumerated() {
                result[id] = CGPoint(x: startX + CGFloat(i) * (nodeSize.width + gap.width),
                                     y: CGFloat(row) * (nodeSize.height + gap.height) + nodeSize.height / 2 + 16)
            }
        }
        return result
    }

    var body: some View {
        let pos = positions
        let width = (pos.values.map(\.x).max() ?? 0) + nodeSize.width / 2 + 16
        let height = (pos.values.map(\.y).max() ?? 0) + nodeSize.height / 2 + 16

        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    for edge in chart.edges {
                        guard let a = pos[edge.from], let b = pos[edge.to] else { continue }
                        let start = CGPoint(x: a.x, y: a.y + nodeSize.height / 2)
                        let end = CGPoint(x: b.x, y: b.y - nodeSize.height / 2)
                        var path = Path()
                        path.move(to: start)
                        path.addCurve(to: end,
                                      control1: CGPoint(x: start.x, y: start.y + gap.height),
                                      control2: CGPoint(x: end.x, y: end.y - gap.height))
                        context.stroke(path, with: .color(.white.opacity(0.35)), lineWidth: 1.5)
                        var arrow = Path()
                        arrow.move(to: CGPoint(x: end.x - 5, y: end.y - 8))
                        arrow.addLine(to: end)
                        arrow.addLine(to: CGPoint(x: end.x + 5, y: end.y - 8))
                        context.stroke(arrow, with: .color(.white.opacity(0.5)), lineWidth: 1.5)
                    }
                }
                .frame(width: width, height: height)

                ForEach(chart.edges.indices, id: \.self) { i in
                    let edge = chart.edges[i]
                    if let label = edge.label, let a = pos[edge.from], let b = pos[edge.to] {
                        Text(label)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.cyan)
                            .padding(.horizontal, 4)
                            .background(Theme.bg.opacity(0.9), in: Capsule())
                            .frame(maxWidth: 140)
                            .fixedSize()
                            .position(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 + 8)
                    }
                }

                ForEach(chart.nodes) { node in
                    if let p = pos[node.id] {
                        let decision = node.kind == "decision"
                        Text(node.label)
                            .font(.caption.weight(decision ? .bold : .regular))
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.7)
                            .padding(6)
                            .frame(width: nodeSize.width, height: nodeSize.height)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12)
                                .stroke(decision ? Theme.magenta : Theme.cyan.opacity(0.5), lineWidth: decision ? 2 : 1))
                            .position(p)
                    }
                }
            }
            .frame(width: width, height: height)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).stroke(Theme.cyan, lineWidth: 1).frame(width: 14, height: 10)
                    Text("Step").font(.caption2)
                    RoundedRectangle(cornerRadius: 3).stroke(Theme.magenta, lineWidth: 2).frame(width: 14, height: 10)
                    Text("Decision").font(.caption2)
                }
            }
        }
    }
}
