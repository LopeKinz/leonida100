import SwiftUI

struct MapTab: View {
    let data: GameData

    var body: some View {
        NavigationStack {
            if data.map != nil {
                MapScreen(data: data, initialLayers: ["native_cocaine_flamingos"])
            } else {
                Text("No map data available.").foregroundStyle(.secondary)
            }
        }
    }
}

private struct MapSelection: Identifiable {
    let layer: MapLayerInfo
    let point: MapPoint
    var id: String { point.id ?? "\(layer.key)-\(point.x)-\(point.y)" }
}

/// Zoomable game map. World coordinates are the unit square that maps onto the single
/// zoom-8 PMTiles tile (127, 127); deeper zoom levels subdivide it.
struct MapScreen: View {
    let data: GameData
    @EnvironmentObject var progress: ProgressStore
    @StateObject private var tiles = TileLoader()

    @State private var selectedLayers: Set<String>
    @State private var zoom = 9.6
    @State private var center = CGPoint(x: 0.5, y: 0.55)
    @State private var dragStart: CGPoint?
    @State private var zoomStart: Double?
    @State private var hideFound = false
    @State private var showLayers = false
    @State private var selection: MapSelection?

    private static let baseTile = 127
    private static let minZoom = 8.0, maxZoom = 18.0

    init(data: GameData, initialLayers: Set<String>) {
        self.data = data
        _selectedLayers = State(initialValue: initialLayers)
    }

    private var scale: CGFloat { 256 * pow(2, CGFloat(zoom - 8)) }
    private var tileLevel: Int { min(16, max(8, Int((zoom + 1).rounded(.down)))) }
    private var layers: [MapLayerInfo] { (data.map?.layers ?? []).filter { selectedLayers.contains($0.key) } }

    var body: some View {
        GeometryReader { geo in
            let revision = tiles.revision
            Canvas { context, size in
                _ = revision
                drawTiles(context, size)
                drawPoints(context, size)
            }
            .background(Color(red: 0.10, green: 0.16, blue: 0.22))
            .gesture(panGesture.simultaneously(with: zoomGesture))
            .simultaneousGesture(SpatialTapGesture().onEnded { select(at: $0.location, size: geo.size) })
            .onAppear { requestTiles(geo.size) }
            .onChange(of: zoom) { requestTiles(geo.size) }
            .onChange(of: center) { requestTiles(geo.size) }
            .onChange(of: geo.size) { requestTiles(geo.size) }
        }
        .ignoresSafeArea(edges: .bottom)
        .navigationTitle("Map")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(hideFound ? "Show found" : "Hide found") { hideFound.toggle() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showLayers = true
                } label: {
                    Label("Layers (\(selectedLayers.count))", systemImage: "square.3.layers.3d")
                }
            }
        }
        .safeAreaInset(edge: .bottom) { attribution }
        .sheet(isPresented: $showLayers) {
            LayerPicker(data: data, selected: $selectedLayers)
        }
        .sheet(item: $selection) { sel in
            MarkerDetail(data: data, layer: sel.layer, point: sel.point)
                .presentationDetents([.medium, .large])
        }
    }

    private var attribution: some View {
        HStack {
            if let map = data.map, let url = URL(string: map.sourceUrl) {
                Link("Map data & tiles: \(map.source)", destination: url)
            }
        }
        .font(.caption2)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.bottom, 8)
    }

    // MARK: - Geometry

    private func toScreen(_ x: Double, _ y: Double, _ size: CGSize) -> CGPoint {
        CGPoint(x: (CGFloat(x) - center.x) * scale + size.width / 2,
                y: (CGFloat(y) - center.y) * scale + size.height / 2)
    }

    /// Tile index range (relative to the base tile) visible at a level.
    private func visibleRange(level: Int, size: CGSize) -> (ClosedRange<Int>, ClosedRange<Int>)? {
        let n = 1 << (level - 8)
        let half = CGSize(width: size.width / 2 / scale, height: size.height / 2 / scale)
        let x0 = max(0, Int(floor((center.x - half.width) * CGFloat(n))))
        let x1 = min(n - 1, Int(floor((center.x + half.width) * CGFloat(n))))
        let y0 = max(0, Int(floor((center.y - half.height) * CGFloat(n))))
        let y1 = min(n - 1, Int(floor((center.y + half.height) * CGFloat(n))))
        guard x0 <= x1, y0 <= y1 else { return nil }
        return (x0...x1, y0...y1)
    }

    private func requestTiles(_ size: CGSize) {
        guard let map = data.map, let url = URL(string: map.tiles.day) else { return }
        tiles.use(url)
        for level in Set([8, tileLevel]) {
            guard let range = visibleRange(level: level, size: size) else { continue }
            let (xs, ys) = range
            let n = 1 << (level - 8)
            for x in xs { for y in ys { tiles.request(z: level, x: Self.baseTile * n + x, y: Self.baseTile * n + y) } }
        }
    }

    // MARK: - Drawing

    private func drawTiles(_ context: GraphicsContext, _ size: CGSize) {
        // Coarser levels first so they show through until the sharp tiles arrive.
        for level in 8...tileLevel {
            guard let range = visibleRange(level: level, size: size) else { continue }
            let (xs, ys) = range
            let n = 1 << (level - 8)
            for x in xs {
                for y in ys {
                    guard let image = tiles.image(z: level, x: Self.baseTile * n + x, y: Self.baseTile * n + y) else { continue }
                    let origin = toScreen(Double(x) / Double(n), Double(y) / Double(n), size)
                    let side = scale / CGFloat(n)
                    // +0.5 hides hairline seams between tiles.
                    context.draw(Image(uiImage: image), in: CGRect(x: origin.x, y: origin.y, width: side + 0.5, height: side + 0.5))
                }
            }
        }
    }

    private func drawPoints(_ context: GraphicsContext, _ size: CGSize) {
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -12, dy: -12)
        for layer in layers {
            let color = layerColor(layer.key)
            let isWildlife = layer.group == "wildlife"
            for point in data.mapPoints[layer.key] ?? [] {
                let found = point.id.map { progress.isChecked($0) } ?? false
                if found && hideFound { continue }
                let p = toScreen(point.x, point.y, size)
                guard bounds.contains(p) else { continue }
                let r: CGFloat = isWildlife ? 3 : 7
                let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
                context.fill(dot, with: .color(found ? .gray : color))
                if !isWildlife {
                    context.stroke(dot, with: .color(.black.opacity(0.7)), lineWidth: 1.5)
                }
            }
        }
    }

    // MARK: - Interaction

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                let start = dragStart ?? center
                dragStart = start
                center = CGPoint(x: min(1, max(0, start.x - value.translation.width / scale)),
                                 y: min(1, max(0, start.y - value.translation.height / scale)))
            }
            .onEnded { _ in dragStart = nil }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = zoomStart ?? zoom
                zoomStart = start
                zoom = min(Self.maxZoom, max(Self.minZoom, start + log2(Double(value.magnification))))
            }
            .onEnded { _ in zoomStart = nil }
    }

    private func select(at location: CGPoint, size: CGSize) {
        var best: (MapSelection, CGFloat)?
        for layer in layers {
            for point in data.mapPoints[layer.key] ?? [] {
                if hideFound, let id = point.id, progress.isChecked(id) { continue }
                let p = toScreen(point.x, point.y, size)
                let d = hypot(p.x - location.x, p.y - location.y)
                if d < 24 && d < (best?.1 ?? .infinity) { best = (MapSelection(layer: layer, point: point), d) }
            }
        }
        selection = best?.0
    }
}

/// Stable color per layer (hashValue is randomized per launch).
func layerColor(_ key: String) -> Color {
    let sum = key.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
    return Color(hue: Double(sum % 360) / 360, saturation: 0.75, brightness: 1)
}

private struct MarkerDetail: View {
    let data: GameData
    let layer: MapLayerInfo
    let point: MapPoint
    @EnvironmentObject var progress: ProgressStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(point.title ?? layer.name).font(.title3.bold())
                        Text("\(layer.groupName) · \(layer.name)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let id = point.id {
                        CheckButton(checked: progress.isChecked(id)) { progress.toggle(id) }
                    }
                }
                if let images = point.images, !images.isEmpty {
                    TabView {
                        ForEach(images, id: \.self) { src in
                            AsyncImage(url: URL(string: src)) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFit()
                                } else if phase.error != nil {
                                    Label("Image unavailable", systemImage: "photo").foregroundStyle(.secondary)
                                } else {
                                    ProgressView()
                                }
                            }
                        }
                    }
                    .tabViewStyle(.page)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                InfoLine(label: "Description", text: point.desc)
                InfoLine(label: "Door code", text: point.code, color: Theme.magenta)
                if let id = layer.category, let cat = data.category(id) {
                    InfoLine(label: "100% checklist", text: "\(cat.name) (\(formatCount(progress.count(cat), cat)))")
                }
                if layer.group == "wildlife" {
                    InfoLine(label: "Wildlife", text: "Spawn area of this species. Study it with the camera for the Animals line.")
                }
                if let map = data.map, let url = URL(string: map.sourceUrl) {
                    Link("Open GTAVIMap", destination: url).font(.subheadline.weight(.semibold))
                }
            }
            .padding()
        }
        .background(Theme.bg.ignoresSafeArea())
    }
}

private struct LayerPicker: View {
    let data: GameData
    @Binding var selected: Set<String>
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var sections: [(String, [MapLayerInfo])] {
        let all = (data.map?.layers ?? []).filter {
            search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.groupName.localizedCaseInsensitiveContains(search)
        }
        let checklist = all.filter { $0.category != nil && $0.group != "wildlife" }
        let rest = Dictionary(grouping: all.filter { $0.category == nil || $0.group == "wildlife" }, by: \.groupName)
            .sorted { $0.key < $1.key }
        return (checklist.isEmpty ? [] : [("100% checklist", checklist)]) + rest.map { ($0.key, $0.value) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(sections, id: \.0) { section in
                    Section {
                        ForEach(section.1) { layer in
                            Toggle(isOn: Binding(
                                get: { selected.contains(layer.key) },
                                set: { on in if on { selected.insert(layer.key) } else { selected.remove(layer.key) } }
                            )) {
                                HStack {
                                    Circle().fill(layerColor(layer.key)).frame(width: 10, height: 10)
                                    Text(layer.name)
                                    Spacer()
                                    Text("\(layer.count)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text(section.0)
                            Spacer()
                            Button("All") { section.1.forEach { selected.insert($0.key) } }
                                .font(.caption)
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "Search layers")
            .screenBackground()
            .navigationTitle("Layers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear") { selected.removeAll() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
