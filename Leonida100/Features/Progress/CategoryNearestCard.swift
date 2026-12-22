import SwiftUI

/// The entries found last in each category, so the next one can be close by. Lives as long as the app runs.
@MainActor @Observable
final class CategoryTrail {
    static let shared = CategoryTrail()
    private var found: [String: [String]] = [:]

    func add(_ id: String, in category: String, player: UUID) { found["\(player) \(category)", default: []].append(id) }

    /// The last one that is still ticked.
    func last(in category: String, profile: Profile) -> String? {
        found["\(profile.id) \(category)"]?.last { profile.checked.contains($0) }
    }
}

/// Tells an open category when its list has to be built anew.
struct CategoryChanges: View {
    let data: GameData
    let category: ChecklistCategory
    /// Many ticks changed at once (a reset or an import), or the fastest way got shorter without a tick here.
    let onBulkChange: () -> Void
    @Environment(ProgressStore.self) private var progress
    @AppStorage("fastest100") private var isFastest = false

    /// What the counter has beyond the ticks of this list.
    private var countedByHand: Int {
        guard isFastest else { return 0 }
        let profile = progress.active
        return data.items(in: category.id).reduce(profile.counts[category.id] ?? 0) { $0 - (profile.checked.contains($1.id) ? $1.amount ?? 1 : 0) }
    }

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .onChange(of: countedByHand) { onBulkChange() }
            .onChange(of: progress.active.checked) { old, new in
                if abs(new.count - old.count) > 1 { onBulkChange() }
            }
    }
}

/// The one card of the screen: where to go next.
struct CategoryNearestCard: View {
    let data: GameData
    let category: ChecklistCategory
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("fastest100") private var isFastest = false
    @State private var skipped: Set<String> = []

    var body: some View {
        let play = progress.play(data), lister = CategoryLister(play: play, category: category)
        let candidates = isFastest && play.isComplete(category) ? [] : lister.candidates
        let last = CategoryTrail.shared.last(in: category.id, profile: play.profile).flatMap { data.item($0) }
        // Skipped ones come back once nothing else is left.
        let fresh = candidates.filter { !skipped.contains($0.id) }
        if let next = lister.nearest(of: fresh.isEmpty ? candidates : fresh, to: last) {
            VStack(alignment: .leading, spacing: 0) {
                picture(next.item, spots: lister.preview(next.item, from: last))
                VStack(alignment: .leading, spacing: 14) {
                    facts(next.item, metres: next.metres)
                    HStack(spacing: 12) {
                        Button {
                            progress.tick(next.item, data: data)
                        } label: {
                            Label(category.doneWord, systemImage: "checkmark")
                        }
                        .buttonStyle(.primary)
                        .accessibilityLabel("\(category.doneWord): \(next.item.title)")
                        if candidates.count > 1 {
                            Button("Skip") { withAnimation(.snappy(duration: 0.3)) { skip(next.item, isLast: fresh.count <= 1) } }
                                .buttonStyle(.secondary)
                                .accessibilityHint("Shows the next one")
                        }
                    }
                }
                .padding(16)
            }
            .background(.surface)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, Space.margin)
            .padding(.top, 28)
        }
    }

    private func skip(_ item: Item, isLast: Bool) {
        if isLast { skipped = [item.id] } else { skipped.insert(item.id) }
    }

    @ViewBuilder private func picture(_ item: Item, spots: [CGPoint]) -> some View {
        let photo = data.markers(of: item).lazy.compactMap { Net.loadable($0.point.images?.first) }.first
        if let photo {
            Button { router.open(.item(item.id)) } label: { banner { RemotePhoto(url: photo) } }
                .buttonStyle(.row)
                .accessibilityHidden(true)
                .overlay(alignment: .bottomTrailing) {
                    mapButton(item) {
                        MapPreview(data: data, spots: spots)
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(.surface, lineWidth: 3).padding(-3))
                    }
                    .padding(12)
                }
        } else {
            mapButton(item) { banner { MapPreview(data: data, spots: spots) } }
        }
    }

    /// A fixed frame that a filled photo cannot stretch.
    private func banner<Picture: View>(@ViewBuilder _ picture: () -> Picture) -> some View {
        Color.clear.frame(maxWidth: .infinity).frame(height: 190).overlay { picture() }.clipped().contentShape(Rectangle())
    }

    private func mapButton<Preview: View>(_ item: Item, @ViewBuilder preview: () -> Preview) -> some View {
        Button { router.showOnMap(.item(item.id)) } label: { preview() }
            .buttonStyle(.row)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Show \(item.title) on the map")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { router.showOnMap(.item(item.id)) }
    }

    private func facts(_ item: Item, metres: Double?) -> some View {
        let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 12))
        return Button { router.open(.item(item.id)) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(metres == nil ? "Next one" : "Nearest one").font(.subheadline).foregroundStyle(.inkSecondary)
                line {
                    Text(item.title).signFont(36, weight: .black).foregroundStyle(.ink).frame(maxWidth: .infinity, alignment: .leading)
                    if let metres { Text(distance(metres)).font(.headline).foregroundStyle(.caution).monospacedDigit().fixedSize() }
                }
                if let region = item.region { Text(region).placeFont(.body).foregroundStyle(.inkSecondary) }
                if let location = item.location { Text(location).font(.callout).foregroundStyle(.ink).padding(.top, 2) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the details")
    }

    private func distance(_ metres: Double) -> String {
        metres < 5 ? "Same place" : metres < 995 ? "\(Int((metres / 10).rounded()) * 10) m" : String(format: "%.1f km", metres / 1000)
    }
}

extension ChecklistCategory {
    var doneWord: String { isCollected ? "Found" : "Done" }
}
