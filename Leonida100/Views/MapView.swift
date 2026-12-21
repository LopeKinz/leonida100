import SwiftUI

struct MapTab: View {
    let data: GameData

    var body: some View {
        NavigationStack {
            if data.map != nil {
                MapScreen(data: data, initialLayers: MapScreen.savedLayers ?? data.map?.defaultLayers ?? [], remembersLayers: true)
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

/// A place drawn on top of the layers, e.g. a mission start or a missable.
struct MapPin {
    let spot: MapSpot
    var symbol = "flag.fill"
    var color = Theme.magenta
}

/// A drawn marker: a single point or, when zoomed out, a cluster of nearby points.
private struct Marker {
    let position: CGPoint
    let layer: MapLayerInfo
    let point: MapPoint?
    let count: Int
    let found: Bool
    let mixed: Bool
}

extension ProgressStore {
    /// Map points that are also checklist entries share the entry's tick (and its counter).
    func isFound(_ point: MapPoint) -> Bool {
        guard let id = point.item ?? point.id else { return false }
        return isChecked(id)
    }

    func toggle(_ point: MapPoint, layer: MapLayerInfo, data: GameData) {
        if let item = point.item, let category = layer.category.flatMap(data.category) {
            toggle(item, category: category)
        } else if let id = point.id {
            toggle(id)
        }
    }
}

/// Zoomable game map. World coordinates are the unit square that maps onto the single
/// zoom-8 PMTiles tile (127, 127); deeper zoom levels subdivide it.
struct MapScreen: View {
    let data: GameData
    @EnvironmentObject var progress: ProgressStore
    @StateObject private var tiles = TileLoader()
    @StateObject private var icons = IconLoader()

    @State private var selectedLayers: Set<String>
    @State private var zoom: Double
    @State private var center: CGPoint
    @State private var dragStart: CGPoint?
    @State private var zoomStart: Double?
    @State private var hideFound = false
    @State private var showLayers = false
    @State private var selection: MapSelection?

    private static let baseTile = 127
    private static let minZoom = 8.0, maxZoom = 18.0
    /// Below this zoom, nearby markers merge into numbered clusters.
    private static let clusterZoom = 12.5

    /// Only the Map tab remembers its layer choice; maps opened from a category or search don't.
    private let remembersLayers: Bool
    private static let savedLayersKey = "mapLayers"

    static var savedLayers: Set<String>? {
        (UserDefaults.standard.array(forKey: savedLayersKey) as? [String]).map(Set.init)
    }

    /// Extra places drawn above all layers.
    private let pins: [MapPin]
    /// When set, only markers of these checklist entries are drawn.
    private let onlyItems: Set<String>?

    init(data: GameData, initialLayers: Set<String>, focus: MapPoint? = nil, remembersLayers: Bool = false,
         pins: [MapPin] = [], onlyItems: Set<String>? = nil) {
        self.data = data
        self.remembersLayers = remembersLayers
        self.pins = pins
        self.onlyItems = onlyItems
        _selectedLayers = State(initialValue: initialLayers)
        // Frame the focus point, else everything the caller asked to highlight.
        var spots = focus.map { [CGPoint(x: $0.x, y: $0.y)] } ?? pins.map { CGPoint(x: $0.spot.x, y: $0.spot.y) }
        if focus == nil, let onlyItems {
            spots += initialLayers.flatMap { data.mapPoints[$0] ?? [] }
                .filter { $0.item.map(onlyItems.contains) ?? false }
                .map { CGPoint(x: $0.x, y: $0.y) }
        }
        if let minX = spots.map(\.x).min(), let maxX = spots.map(\.x).max(),
           let minY = spots.map(\.y).min(), let maxY = spots.map(\.y).max() {
            let span = max(maxX - minX, maxY - minY, 0.004)
            // ~300 pt across for the highlighted area: 256 * 2^(zoom-8) * span = 300.
            _zoom = State(initialValue: focus != nil ? 14 : min(14, max(9, 8 + log2(300 / (256 * Double(span))))))
            _center = State(initialValue: CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2))
        } else {
            _zoom = State(initialValue: 9.6)
            _center = State(initialValue: CGPoint(x: 0.5, y: 0.55))
        }
    }

    private var scale: CGFloat { 256 * pow(2, CGFloat(zoom - 8)) }
    private var tileLevel: Int { min(16, max(8, Int((zoom + 1).rounded(.down)))) }
    private var layers: [MapLayerInfo] { (data.map?.layers ?? []).filter { selectedLayers.contains($0.key) } }

    var body: some View {
        GeometryReader { geo in
            let revision = tiles.revision + icons.revision
            Canvas { context, size in
                _ = revision
                drawTiles(context, size)
                drawMarkers(context, markers(size))
                drawPins(context, size)
            }
            .background(Color(red: 0.10, green: 0.16, blue: 0.22))
            .gesture(panGesture.simultaneously(with: zoomGesture))
            .simultaneousGesture(SpatialTapGesture().onEnded { tap(at: $0.location, size: geo.size) })
            .onAppear {
                requestTiles(geo.size)
                requestIcons()
            }
            .onChange(of: selectedLayers) {
                requestIcons()
                if remembersLayers { UserDefaults.standard.set(Array(selectedLayers), forKey: Self.savedLayersKey) }
            }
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
        .floatingGlass()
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
            let n = 1 << (level - 8)
            for x in range.0 { for y in range.1 { tiles.request(z: level, x: Self.baseTile * n + x, y: Self.baseTile * n + y) } }
        }
    }

    // MARK: - Markers

    private func markers(_ size: CGSize) -> [Marker] {
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -20, dy: -20)
        let clustering = zoom < Self.clusterZoom
        let cell: CGFloat = 40
        var result: [Marker] = []
        var cells: [Int: (sum: CGPoint, count: Int, first: Marker, mixed: Bool, allFound: Bool)] = [:]

        for layer in layers {
            for point in data.mapPoints[layer.key] ?? [] {
                if let onlyItems, !(point.item.map(onlyItems.contains) ?? false) { continue }
                let found = progress.isFound(point)
                if found && hideFound { continue }
                let p = toScreen(point.x, point.y, size)
                guard bounds.contains(p) else { continue }
                let marker = Marker(position: p, layer: layer, point: point, count: 1, found: found, mixed: false)
                guard clustering else {
                    result.append(marker)
                    continue
                }
                let key = Int(floor(p.x / cell)) * 100_000 + Int(floor(p.y / cell))
                if var c = cells[key] {
                    c.sum.x += p.x
                    c.sum.y += p.y
                    c.count += 1
                    c.mixed = c.mixed || c.first.layer.key != layer.key
                    c.allFound = c.allFound && found
                    cells[key] = c
                } else {
                    cells[key] = (p, 1, marker, false, found)
                }
            }
        }
        for c in cells.values {
            if c.count == 1 {
                result.append(c.first)
            } else {
                result.append(Marker(position: CGPoint(x: c.sum.x / CGFloat(c.count), y: c.sum.y / CGFloat(c.count)),
                                     layer: c.first.layer, point: nil, count: c.count, found: c.allFound, mixed: c.mixed))
            }
        }
        return result
    }

    private func drawTiles(_ context: GraphicsContext, _ size: CGSize) {
        // Coarser levels first so they show through until the sharp tiles arrive.
        for level in 8...tileLevel {
            guard let range = visibleRange(level: level, size: size) else { continue }
            let n = 1 << (level - 8)
            for x in range.0 {
                for y in range.1 {
                    guard let image = tiles.image(z: level, x: Self.baseTile * n + x, y: Self.baseTile * n + y) else { continue }
                    let origin = toScreen(Double(x) / Double(n), Double(y) / Double(n), size)
                    let side = scale / CGFloat(n)
                    // +0.5 hides hairline seams between tiles.
                    context.draw(Image(uiImage: image), in: CGRect(x: origin.x, y: origin.y, width: side + 0.5, height: side + 0.5))
                }
            }
        }
    }

    private func requestIcons() {
        for layer in layers { icons.request(data.map?.iconURL(layer)) }
    }

    private func drawMarkers(_ context: GraphicsContext, _ markers: [Marker]) {
        for m in markers {
            let color: Color = m.found ? .gray : (m.mixed ? .white : layerColor(m.layer.key))
            if !m.mixed, let icon = icons.image(data.map?.iconURL(m.layer)) {
                drawIcon(context, icon, m)
            } else if m.count > 1 {
                let r: CGFloat = min(22, 11 + CGFloat(m.count).squareRoot() * 1.5)
                let circle = Path(ellipseIn: CGRect(x: m.position.x - r, y: m.position.y - r, width: r * 2, height: r * 2))
                context.fill(circle, with: .color(color.opacity(0.9)))
                context.stroke(circle, with: .color(.black.opacity(0.7)), lineWidth: 2)
                context.draw(Text("\(m.count)").font(.caption2.bold()).foregroundColor(.black), at: m.position)
            } else if m.layer.group == "wildlife" {
                let r: CGFloat = zoom < 11 ? 2 : 3
                context.fill(Path(ellipseIn: CGRect(x: m.position.x - r, y: m.position.y - r, width: r * 2, height: r * 2)),
                             with: .color(color))
            } else {
                let r: CGFloat = zoom < 11 ? 4 : (zoom < 13 ? 6 : 8)
                let dot = Path(ellipseIn: CGRect(x: m.position.x - r, y: m.position.y - r, width: r * 2, height: r * 2))
                context.fill(dot, with: .color(color))
                context.stroke(dot, with: .color(.black.opacity(0.7)), lineWidth: 1.5)
            }
        }
    }

    private func drawPins(_ context: GraphicsContext, _ size: CGSize) {
        for pin in pins {
            let p = toScreen(pin.spot.x, pin.spot.y, size)
            let r: CGFloat = 15
            let disc = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            context.fill(disc, with: .color(pin.color))
            context.stroke(disc, with: .color(.white), lineWidth: 2)
            var symbol = context.resolve(Image(systemName: pin.symbol))
            symbol.shading = .color(.white)
            context.draw(symbol, in: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16))
            let label = context.resolve(Text(pin.spot.label).font(.caption.bold()).foregroundColor(.white))
            let w = label.measure(in: CGSize(width: 220, height: 40)).width + 12
            let below = CGPoint(x: p.x, y: p.y + r + 12)
            context.fill(Path(roundedRect: CGRect(x: below.x - w / 2, y: below.y - 10, width: w, height: 20), cornerRadius: 10),
                         with: .color(.black.opacity(0.75)))
            context.draw(label, at: below)
        }
    }

    /// The game's own symbol; clusters keep it and get a count badge, found markers fade.
    private func drawIcon(_ context: GraphicsContext, _ icon: UIImage, _ m: Marker) {
        var ctx = context
        if m.found { ctx.opacity = 0.35 }
        // Same as the source map: white/grey icons take the layer's color.
        if let tint = Color(hex: m.layer.color) { ctx.addFilter(.colorMultiply(tint)) }
        let side: CGFloat = m.count > 1 ? 30 : (zoom < 11 ? 18 : (zoom < 13 ? 24 : 30))
        ctx.draw(Image(uiImage: icon),
                 in: CGRect(x: m.position.x - side / 2, y: m.position.y - side / 2, width: side, height: side))
        guard m.count > 1 else { return }
        let badge = CGPoint(x: m.position.x + side / 2 - 2, y: m.position.y - side / 2 + 2)
        let label = context.resolve(Text("\(m.count)").font(.caption2.bold()).foregroundColor(.black))
        let w = max(16, label.measure(in: CGSize(width: 100, height: 20)).width + 8)
        let pill = Path(roundedRect: CGRect(x: badge.x - w / 2, y: badge.y - 8, width: w, height: 16), cornerRadius: 8)
        var plain = context
        if m.found { plain.opacity = 0.35 }
        plain.fill(pill, with: .color(.white))
        plain.draw(label, at: badge)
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

    private func tap(at location: CGPoint, size: CGSize) {
        let hit = markers(size)
            .map { ($0, hypot($0.position.x - location.x, $0.position.y - location.y)) }
            .filter { $0.1 < 26 }
            .min { $0.1 < $1.1 }?.0
        guard let hit else { return }
        if let point = hit.point {
            selection = MapSelection(layer: hit.layer, point: point)
        } else {
            // Cluster: zoom in around it.
            center = CGPoint(x: center.x + (hit.position.x - size.width / 2) / scale,
                             y: center.y + (hit.position.y - size.height / 2) / scale)
            zoom = min(Self.maxZoom, max(zoom + 2, Self.clusterZoom))
        }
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
                    if point.id != nil || point.item != nil {
                        CheckButton(checked: progress.isFound(point)) { progress.toggle(point, layer: layer, data: data) }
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
                    InfoLine(label: "100% checklist", text: "\(cat.name) (\(formatCount(progress.count(cat), cat)))"
                             + (point.item != nil ? " — ticking this also ticks the checklist entry." : ""))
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
    @EnvironmentObject var progress: ProgressStore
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

    /// "found/total" for trackable layers, plain total otherwise.
    private func countLabel(_ layer: MapLayerInfo) -> String {
        let points = data.mapPoints[layer.key] ?? []
        guard points.contains(where: { $0.id != nil || $0.item != nil }) else { return "\(layer.count)" }
        return "\(points.filter { progress.isFound($0) }.count)/\(layer.count)"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button("Show all") { selected = Set((data.map?.layers ?? []).map(\.key)) }
                            .buttonStyle(.bordered)
                        Button("Hide all") { selected.removeAll() }
                            .buttonStyle(.bordered)
                        Button("Default") { selected = data.map?.defaultLayers ?? [] }
                            .buttonStyle(.bordered)
                        Spacer()
                        Text("\(selected.count) of \(data.map?.layers.count ?? 0)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                ForEach(sections, id: \.0) { section in
                    Section {
                        ForEach(section.1) { layer in
                            Toggle(isOn: Binding(
                                get: { selected.contains(layer.key) },
                                set: { on in if on { selected.insert(layer.key) } else { selected.remove(layer.key) } }
                            )) {
                                HStack {
                                    LayerIcon(url: data.map?.iconURL(layer), color: layerColor(layer.key), tint: Color(hex: layer.color))
                                    Text(layer.name)
                                    Spacer()
                                    Text(countLabel(layer)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text(section.0)
                            Spacer()
                            let keys = Set(section.1.map(\.key))
                            let allOn = keys.isSubset(of: selected)
                            Button(allOn ? "None" : "All") {
                                if allOn { selected.subtract(keys) } else { selected.formUnion(keys) }
                            }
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// The layer's map symbol in lists, or its color dot when the layer has none.
struct LayerIcon: View {
    let url: URL?
    let color: Color
    var tint: Color? = nil

    var body: some View {
        AsyncImage(url: url) { image in
            // .original: inside buttons/list rows SwiftUI would otherwise paint it in the accent color.
            image.renderingMode(.original).resizable().scaledToFit().colorMultiply(tint ?? .white)
        } placeholder: {
            Circle().fill(color).frame(width: 10, height: 10)
        }
        .frame(width: 22, height: 22)
    }
}
