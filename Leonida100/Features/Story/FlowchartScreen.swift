import SwiftUI
import UIKit

/// Every fork of one chapter as a road network: pinch, pan, tap a mission to open it.
struct FlowchartScreen: View {
    let data: GameData
    let chart: Flowchart
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @AppStorage(SpoilerGate.key) private var revealed = 0
    @State private var asksToReveal = false
    @ScaledMetric(relativeTo: .subheadline) private var textScale: CGFloat = 1

    var body: some View {
        let chapter = data.chapter(chart.chapter), play = progress.play(data), isRevealed = SpoilerGate.isRevealed(chart.chapter, in: revealed)
        let isAhead = !isRevealed && play.isAhead(chart), hidden = isRevealed ? [] : play.hiddenNodes(in: chart)
        Group {
            if let chapter, isAhead {
                ScrollView { SpoilerGate(chapter: chapter) }
            } else {
                roads(hidden: hidden)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !isAhead, !hidden.isEmpty { Button("Show what is still ahead", systemImage: "eye") { asksToReveal = true } }
            }
        }
        .alert("Show what is still ahead?", isPresented: $asksToReveal) {
            Button("Show") { revealed |= 1 << chart.chapter }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It gives away parts of the story.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.page.ignoresSafeArea())
        .navigationTitle(chapter?.name ?? ui("Flowchart"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func roads(hidden: Set<String>) -> some View {
        let scale = min(max(textScale, 1), 1.8), layout = FlowLayout(chart), play = progress.play(data)
        let missions = Dictionary(chart.nodes.compactMap { node in mission(of: node).map { (node.id, $0) } }, uniquingKeysWith: { a, _ in a })
        let passed = Set(missions.filter { play.isDone($0.value.id) }.keys)
        let current = passed.isEmpty ? nil : layout.rows.firstIndex { $0.contains { missions[$0.id] != nil && !passed.contains($0.id) } }
        return ZoomPan(size: CGSize(width: layout.width * scale, height: layout.height * scale), minZoom: 13 / (FlowLayout.text * scale),
                focusY: CGFloat(current ?? 0) * FlowLayout.pitch * scale) {
            FlowRoads(layout: layout, scale: scale, missions: missions, passed: passed, hidden: hidden) { router.open(.mission($0.id)) }
        }
        // Not behind the navigation bar: the signs would run through the title.
        .ignoresSafeArea(edges: .bottom)
    }

    /// Ids carry the mission number: M8 the mission, D8 its decision. Outcomes (R, P, E) stay
    /// without one, because the app does not know which way you went.
    private func mission(of node: FlowNode) -> Mission? {
        guard let first = node.id.first, !"RPE".contains(first),
              let number = Int(node.id.drop { !$0.isNumber }.prefix { $0.isNumber }) else { return nil }
        // Numbers run through the whole story; the first chart starts with the prologue.
        return data.missions.first { $0.number == number }
    }
}

// MARK: - Layout

/// Rows from top to bottom: a node sits below its last predecessor. Roads that skip rows get
/// their own lane there, so they never run behind a node.
private struct FlowLayout {
    static let text: CGFloat = 15
    static let node = CGSize(width: 160, height: 92)
    static let gap = CGSize(width: 16, height: 54)
    static let pitch = node.height + gap.height

    /// The two nodes a road connects.
    struct Road {
        let from: String
        let to: String
    }

    struct Slot: Identifiable {
        let id: String
        /// nil = a lane for a passing road.
        let node: FlowNode?
        let road: Road?
        let width: CGFloat
        /// Centre, from the middle of the chart.
        var x: CGFloat = 0
    }

    /// The part of a road between two rows.
    struct Hop {
        let from: String
        let to: String
        let label: String?
        let road: Road
    }

    private(set) var rows: [[Slot]] = []
    /// Hops from each row to the next one.
    private(set) var hops: [[Hop]] = []
    private(set) var width: CGFloat = 0
    var height: CGFloat { CGFloat(rows.count) * Self.pitch - Self.gap.height + 48 }

    init(_ chart: Flowchart) {
        var row = Dictionary(chart.nodes.map { ($0.id, 0) }, uniquingKeysWith: { a, _ in a })
        // Longest path; capped at the node count so a loop in the data cannot hang it.
        for _ in chart.nodes {
            var changed = false
            for edge in chart.edges {
                guard let from = row[edge.from], let to = row[edge.to], to <= from, from + 1 < chart.nodes.count else { continue }
                row[edge.to] = from + 1
                changed = true
            }
            if !changed { break }
        }
        // Remarks without any road go to the end.
        let connected = Set(chart.edges.flatMap { [$0.from, $0.to] }), end = (row.values.max() ?? 0) + 1
        for node in chart.nodes where !connected.contains(node.id) && !connected.isEmpty { row[node.id] = end }

        rows = Array(repeating: [], count: (row.values.max() ?? 0) + 1)
        hops = Array(repeating: [], count: rows.count)
        for node in chart.nodes { rows[row[node.id] ?? 0].append(Slot(id: node.id, node: node, road: nil, width: Self.node.width)) }
        for (index, edge) in chart.edges.enumerated() {
            guard let start = row[edge.from], let end = row[edge.to], start < end else { continue }
            let road = Road(from: edge.from, to: edge.to)
            var last = edge.from
            for r in start..<end {
                let label = r == start ? edge.label : nil, next = r + 1 == end ? edge.to : "lane-\(index)-\(r)"
                if r + 1 < end { rows[r + 1].append(Slot(id: next, node: nil, road: road, width: label == nil ? 28 : 104)) }
                hops[r].append(Hop(from: last, to: next, label: label, road: road))
                last = next
            }
        }
        for r in rows.indices { place(r) }
    }

    /// Centres a row and sorts it by where its roads come from, which keeps them from crossing.
    private mutating func place(_ r: Int) {
        if r > 0 {
            let above = Dictionary(rows[r - 1].map { ($0.id, $0.x) }, uniquingKeysWith: { a, _ in a })
            let row = rows[r], incoming = hops[r - 1]
            let origin = row.map { slot -> CGFloat in
                let from = incoming.filter { $0.to == slot.id }.compactMap { above[$0.from] }
                return from.isEmpty ? 0 : from.reduce(0, +) / CGFloat(from.count)
            }
            rows[r] = row.indices.sorted { (origin[$0], $0) < (origin[$1], $1) }.map { row[$0] }
        }
        let total = rows[r].reduce(0) { $0 + $1.width } + Self.gap.width * CGFloat(max(0, rows[r].count - 1))
        var x = -total / 2
        for i in rows[r].indices {
            rows[r][i].x = x + rows[r][i].width / 2
            x += rows[r][i].width + Self.gap.width
        }
        width = max(width, total + 2 * Self.gap.width)
    }
}

// MARK: - Drawing

private struct FlowRoads: View {
    let layout: FlowLayout
    let scale: CGFloat
    let missions: [String: Mission]
    let passed: Set<String>
    /// Signs without words, because they tell what is still ahead.
    let hidden: Set<String>
    let open: (Mission) -> Void

    var body: some View {
        let ways = spokenWays
        VStack(spacing: 0) {
            ForEach(layout.rows.indices, id: \.self) { r in
                HStack(spacing: FlowLayout.gap.width * scale) {
                    ForEach(layout.rows[r]) { slot in
                        Group {
                            if let node = slot.node {
                                FlowSign(node: node, mission: missions[node.id], isPassed: passed.contains(node.id), isHidden: hidden.contains(node.id), ways: ways[node.id] ?? "", scale: scale, open: open)
                            } else if let road = slot.road {
                                RoadBand(roads: [.init(start: 0, end: 0, isLit: isLit(road))]).accessibilityHidden(true)
                            }
                        }
                        .frame(width: slot.width * scale, height: FlowLayout.node.height * scale)
                    }
                }
                .zIndex(1)
                if r < layout.rows.count - 1 { band(r) }
            }
        }
        .padding(.vertical, 24 * scale)
        .frame(width: layout.width * scale)
    }

    /// The roads between two rows, with what you choose written on them.
    private func band(_ r: Int) -> some View {
        let from = centres(r), to = centres(r + 1), hops = layout.hops[r]
        return RoadBand(roads: hops.map { .init(start: from[$0.from] ?? 0, end: to[$0.to] ?? 0, isLit: isLit($0.road)) })
            .overlay {
                ForEach(hops.indices, id: \.self) { i in
                    if let label = hops[i].label, !hidden.contains(hops[i].road.from) {
                        Text(label)
                            .font(.system(size: FlowLayout.text * scale, weight: .semibold))
                            .foregroundStyle(.ink)
                            .padding(.horizontal, 6 * scale)
                            .background(.page, in: Capsule())
                            .fixedSize()
                            .offset(x: to[hops[i].to] ?? 0, y: -3 * scale)
                    }
                }
            }
            .frame(height: FlowLayout.gap.height * scale)
            .accessibilityHidden(true)
    }

    private func centres(_ r: Int) -> [String: CGFloat] {
        Dictionary(layout.rows[r].map { ($0.id, $0.x * scale) }, uniquingKeysWith: { a, _ in a })
    }

    private func isLit(_ road: FlowLayout.Road) -> Bool { passed.contains(road.from) && passed.contains(road.to) }

    /// The ways on from each node in words, for VoiceOver.
    private var spokenWays: [String: String] {
        let names = Dictionary(layout.rows.joined().compactMap { slot in slot.node.map { ($0.id, hidden.contains($0.id) ? ui("something still ahead") : $0.label) } }, uniquingKeysWith: { a, _ in a })
        return Dictionary(grouping: layout.hops.joined().filter { $0.from == $0.road.from && !hidden.contains($0.from) }, by: \.from).mapValues { hops in
            hops.map { hop in
                let name = names[hop.road.to] ?? ""
                return hop.label.map { "\($0): \(name)" } ?? ui("Leads to %@", name)
            }.joined(separator: ". ")
        }
    }
}

/// Cased roads from the top edge to the bottom edge; positions count from the middle.
private struct RoadBand: View {
    struct Road {
        let start: CGFloat
        let end: CGFloat
        let isLit: Bool
    }

    let roads: [Road]

    var body: some View {
        Canvas { context, size in
            let paths = roads.map { road in
                Path { path in
                    let start = size.width / 2 + road.start, end = size.width / 2 + road.end
                    path.move(to: CGPoint(x: start, y: 0))
                    path.addCurve(to: CGPoint(x: end, y: size.height), control1: CGPoint(x: start, y: size.height * 0.6), control2: CGPoint(x: end, y: size.height * 0.4))
                }
            }
            for path in paths { context.stroke(path, with: .color(.well), lineWidth: 16) }
            for path in paths { context.stroke(path, with: .color(.road), lineWidth: 10) }
            for (path, road) in zip(paths, roads) {
                if road.isLit {
                    context.stroke(path, with: .color(.go), lineWidth: 10)
                } else {
                    context.stroke(path, with: .color(.ink.opacity(0.55)), style: StrokeStyle(lineWidth: 1.6, dash: [6, 7]))
                }
            }
        }
    }
}

private struct FlowSign: View {
    let node: FlowNode
    let mission: Mission?
    let isPassed: Bool
    let isHidden: Bool
    let ways: String
    let scale: CGFloat
    let open: (Mission) -> Void

    private var isDecision: Bool { node.kind == "decision" }
    private var isGate: Bool { node.label.hasPrefix(ui("Point of no return")) }
    private var textColor: Color { isGate ? .caution : isHidden ? .inkTertiary : mission == nil && !isDecision ? .inkSecondary : .ink }
    private var text: Text { !isHidden ? Text(node.label) : isDecision ? Text("Decision") : Text(Image(systemName: "eye.slash.fill")) }
    private var spoken: String { isHidden ? (isDecision ? ui("Decision, still ahead") : ui("Still ahead")) : isDecision ? ui("Decision, %@", node.label) : node.label }
    private var fill: Color { isGate || isDecision ? .well : mission == nil ? .page : .surface }
    private var badge: String? { isPassed ? "checkmark" : isDecision ? "arrow.triangle.branch" : nil }

    var body: some View {
        if let mission {
            Button { open(mission) } label: { sign }
                .buttonStyle(.row)
                .accessibilityLabel(isDecision || isHidden ? spoken : ui("Mission %lld, %@", mission.number, node.label))
                .accessibilityValue([isPassed ? ui("Done") : ui("Not done"), ways].filter { !$0.isEmpty }.joined(separator: ". "))
                .accessibilityHint("Opens the mission")
        } else {
            sign
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
                .accessibilityValue(ways)
        }
    }

    private var sign: some View {
        let shape = RoundedRectangle(cornerRadius: 16 * scale, style: .continuous)
        return text
            .font(.system(size: FlowLayout.text * scale, weight: mission == nil ? Font.Weight.medium : .semibold))
            .foregroundStyle(textColor)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8 * scale)
            .padding(.top, (badge == nil ? 6 : 15) * scale)
            .padding(.bottom, (isGate ? 11 : 6) * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(fill, in: shape)
            .overlay(alignment: .bottom) {
                if isGate { HazardStripes(stripe: 9).fill(.caution).frame(height: 8 * scale).clipped() }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(isPassed ? Color.go : isDecision ? .road : .track, lineWidth: isPassed || isDecision ? 2.5 : 1.5) }
            .overlay(alignment: .top) { disc.offset(y: -13 * scale) }
    }

    @ViewBuilder private var disc: some View {
        if let badge {
            Image(systemName: badge)
                .font(.system(size: 13 * scale, weight: .heavy))
                .foregroundStyle(.inkOnColor)
                .frame(width: 26 * scale, height: 26 * scale)
                .background(isPassed ? Color.go : .road, in: Circle())
                .overlay(Circle().stroke(Color.well, lineWidth: 3).padding(-1.5))
        }
    }
}

// MARK: - Pinch and pan

/// The system's own scroll view, because it zooms around the fingers.
private struct ZoomPan<Content: View>: UIViewRepresentable {
    let size: CGSize
    let minZoom: CGFloat
    /// Height in the content that starts in the upper third of the screen.
    let focusY: CGFloat
    @ViewBuilder let content: Content

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let host: UIHostingController<Content>

        init(_ content: Content) {
            host = UIHostingController(rootView: content)
            host.safeAreaRegions = []
            host.view.backgroundColor = .clear
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { host.view }
    }

    func makeCoordinator() -> Coordinator { Coordinator(content) }

    func makeUIView(context: Context) -> CentringScrollView {
        let view = CentringScrollView()
        view.delegate = context.coordinator
        view.maximumZoomScale = 2
        view.contentInsetAdjustmentBehavior = .always
        view.showsHorizontalScrollIndicator = false
        view.indicatorStyle = .white
        view.addSubview(context.coordinator.host.view)
        return view
    }

    func updateUIView(_ view: CentringScrollView, context: Context) {
        context.coordinator.host.rootView = content
        view.focusY = focusY
        view.minimumZoomScale = min(1, minZoom)
        guard view.chartSize != size else { return }
        view.chartSize = size
        view.zoomScale = 1
        context.coordinator.host.view.frame = CGRect(origin: .zero, size: size)
        view.contentSize = size
    }
}

private final class CentringScrollView: UIScrollView {
    var chartSize = CGSize.zero
    var focusY: CGFloat = 0
    private var isPlaced = false

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = max(0, (bounds.width - contentSize.width) / 2)
        if abs(contentInset.left - side) > 0.5 { contentInset = UIEdgeInsets(top: 0, left: side, bottom: 0, right: side) }
        guard !isPlaced, window != nil, bounds.height > 0, contentSize.height > 0 else { return }
        isPlaced = true
        let top = -adjustedContentInset.top, bottom = max(top, contentSize.height + adjustedContentInset.bottom - bounds.height)
        contentOffset = CGPoint(x: (contentSize.width - bounds.width) / 2, y: min(max(top, focusY - bounds.height * 0.3), bottom))
    }
}
