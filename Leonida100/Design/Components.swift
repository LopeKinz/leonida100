import SwiftUI
import UIKit

/// Heading of a section on a scrolling page.
struct SectionHeader: View {
    let title: String
    var detail: String?

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).headingFont().foregroundStyle(.ink)
            Spacer(minLength: 12)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.inkTertiary).monospacedDigit() }
        }
        .padding(.horizontal, Space.margin)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Mission number on a road sign.
struct MissionShield: View {
    let number: Int
    var size: CGFloat = 36

    var body: some View {
        Text("\(number)")
            .signFont(size, weight: .black)
            .foregroundStyle(.inkOnColor)
            .lineLimit(1)
            .padding(.horizontal, size * 0.28)
            .frame(minWidth: size * 1.45, minHeight: size * 1.55)
            .background {
                let shape = UnevenRoundedRectangle(topLeadingRadius: size * 0.38, bottomLeadingRadius: size * 0.56,
                                                   bottomTrailingRadius: size * 0.56, topTrailingRadius: size * 0.38, style: .continuous)
                shape.fill(.ink)
                shape.inset(by: 4).stroke(Color.inkOnColor, lineWidth: 1.8)
            }
            .fixedSize()
            .accessibilityLabel("Mission \(number)")
    }
}

/// Who plays: J and L discs in their own colours.
struct CharacterDots: View {
    let character: String
    var size: CGFloat = 28

    private var people: [(String, Color)] {
        [("Jason", .jason), ("Lucia", .lucia)].filter { character.contains($0.0) }
    }

    var body: some View {
        HStack(spacing: -size * 0.28) {
            ForEach(people, id: \.0) { person in
                Text(person.0.prefix(1))
                    .font(.system(size: size * 0.56, weight: .heavy))
                    .foregroundStyle(.inkOnColor)
                    .frame(width: size, height: size)
                    .background(person.1, in: Circle())
                    .overlay(Circle().stroke(Color.page, lineWidth: 2).padding(-1))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(character)
    }
}

/// Symbol plus text on one line of facts.
struct FactRow<Icon: View, Content: View>: View {
    @ViewBuilder let icon: Icon
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            icon.frame(width: 30)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 40)
        .padding(.vertical, 3)
    }
}

extension FactRow where Icon == FactSymbol {
    init(symbol: String, @ViewBuilder content: () -> Content) {
        self.init(icon: { FactSymbol(name: symbol) }, content: content)
    }
}

struct FactSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(.inkSecondary)
            .accessibilityHidden(true)
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(.hairline).frame(height: 1).accessibilityHidden(true) }
}

/// Small outlined warning, e.g. "Trophy at risk".
struct CautionTag: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.footnote.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .foregroundStyle(.caution)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.caution, lineWidth: 1.5))
    }
}

/// A tip with a bulb, never in a box.
struct TipLine: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "lightbulb.fill").foregroundStyle(.caution).accessibilityLabel("Tip")
            Text(text).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Counters

/// "19 of 91" with the number in sign lettering.
struct CountLabel: View {
    let value: String
    let needed: String
    var size: CGFloat = 26
    var isDone = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .signFont(size)
                .foregroundStyle(isDone ? Color.go : .ink)
                .contentTransition(.numericText())
            Text("of \(needed)").font(.subheadline).foregroundStyle(.inkTertiary)
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// Bar of a counter: done, still needed, and hatched what you may skip.
struct CountBar: View {
    let value: Int
    let needed: Int
    var total: Int?

    var body: some View {
        GeometryReader { geometry in
            let all = max(total ?? needed, needed, 1), width = geometry.size.width
            // One or two spares would be a sliver without stripes, so the hatched part gets at least 14 pt.
            let need = all > needed ? max(0, min(width * CGFloat(needed) / CGFloat(all), width - 3 - 14)) : width
            // Each part fills by its own share: the green ends where the needed part ends once you have enough.
            let done = CGFloat(min(value, needed)) / CGFloat(max(needed, 1))
            let extra = CGFloat(max(0, min(value, all) - needed)) / CGFloat(max(all - needed, 1))
            let filled = value <= 0 ? 0 : max(8, need * done + (width - need) * extra)
            ZStack(alignment: .leading) {
                if all > needed {
                    HazardStripes(stripe: 2.5)
                        .fill(.track)
                        .frame(width: max(0, width - need - 3))
                        .clipShape(Capsule())
                        .overlay(Capsule().strokeBorder(.track, lineWidth: 1))
                        .offset(x: need + 3)
                }
                Capsule().fill(Color.track.opacity(0.8)).frame(width: need)
                Capsule().fill(.go).frame(width: filled)
            }
        }
        .frame(height: 8)
        .animation(.snappy(duration: 0.45), value: value)
        .accessibilityHidden(true)
    }
}

/// One cell per entry, for lists small enough to see as a whole.
struct CellGrid: View {
    let value: Int
    let needed: Int
    let total: Int
    var doneWord = ui("Done")

    private let columns = 25
    private let gap: CGFloat = 0.38  // of a cell

    private var rows: Int { max(1, (total + columns - 1) / columns) }
    private var aspect: CGFloat {
        (CGFloat(columns) * (1 + gap) - gap) / (CGFloat(rows) * (1 + gap) - gap)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Canvas { context, size in
                let cell = size.width / (CGFloat(columns) * (1 + gap) - gap), step = cell * (1 + gap)
                for i in 0..<total {
                    let rect = CGRect(x: CGFloat(i % columns) * step, y: CGFloat(i / columns) * step, width: cell, height: cell)
                    let shape = Path(roundedRect: rect, cornerRadius: cell * 0.28)
                    if i < value {
                        context.fill(shape, with: .color(.go))
                    } else if i < needed {
                        context.fill(shape, with: .color(.track))
                    } else {
                        context.stroke(Path(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerRadius: cell * 0.24), with: .color(.track), lineWidth: 1.5)
                    }
                }
            }
            .aspectRatio(aspect, contentMode: .fit)
            HStack(spacing: 18) {
                legend(doneWord) { RoundedRectangle(cornerRadius: 3).fill(.go) }
                legend(ui("Needed")) { RoundedRectangle(cornerRadius: 3).fill(.track) }
                if total > needed { legend(ui("Spare")) { RoundedRectangle(cornerRadius: 3).strokeBorder(.track, lineWidth: 1.5) } }
            }
        }
        .accessibilityHidden(true)
    }

    private func legend<S: View>(_ text: String, @ViewBuilder swatch: () -> S) -> some View {
        HStack(spacing: 6) {
            swatch().frame(width: 11, height: 11)
            Text(text).font(.footnote).foregroundStyle(.inkSecondary).lineLimit(1).minimumScaleFactor(0.5)
        }
    }
}

// MARK: - Trophies

enum Grade: String, CaseIterable {
    case platinum = "Platinum", gold = "Gold", silver = "Silver", bronze = "Bronze"

    init(_ name: String) { self = Grade(rawValue: name) ?? .bronze }

    /// Highlight, body, rim.
    fileprivate var metal: (light: Color, mid: Color, rim: Color) {
        switch self {
        case .platinum: return (Color(hex: 0xF4FBFF), Color(hex: 0xA9C9DA), Color(hex: 0x8FB3C6))
        case .gold: return (Color(hex: 0xFFE9A8), Color(hex: 0xD9A441), Color(hex: 0xB9832B))
        case .silver: return (Color(hex: 0xFFFFFF), Color(hex: 0xA9AEC4), Color(hex: 0x858BA8))
        case .bronze: return (Color(hex: 0xF3C39B), Color(hex: 0xB06D40), Color(hex: 0x9A5B34))
        }
    }
}

/// A struck coin; unearned trophies are only its outline.
struct Medal<Face: View>: View {
    let grade: Grade
    var isEarned = true
    var size: CGFloat = 44
    @ViewBuilder let face: Face

    var body: some View {
        let metal = grade.metal
        ZStack {
            if isEarned {
                Circle().fill(LinearGradient(stops: [.init(color: metal.light, location: 0), .init(color: metal.mid, location: 0.55),
                                                     .init(color: metal.light, location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().strokeBorder(metal.light, lineWidth: size * 0.04)
                Circle().inset(by: size * 0.04).strokeBorder(metal.rim, lineWidth: size * 0.04)
            } else {
                Circle().fill(.well)
                Circle().strokeBorder(metal.mid.opacity(0.8), lineWidth: 2)
            }
            face.foregroundStyle(isEarned ? Color.inkOnColor : metal.mid)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension Medal where Face == Image {
    init(grade: Grade, isEarned: Bool) {
        self.init(grade: grade, isEarned: isEarned) { Image(systemName: "trophy.fill") }
    }
}

// MARK: - Images

/// Map symbol of a category or layer in a dark disc; an SF Symbol stands in until (or if ever) it loads.
struct SymbolDisc: View {
    let url: URL?
    let fallback: String
    var size: CGFloat = 44
    private let store = SymbolStore.shared

    var body: some View {
        let _ = store.revision
        ZStack {
            Circle().fill(.well)
            Circle().strokeBorder(Color.inkSecondary.opacity(0.22), lineWidth: 1.5)
            if let image = store.image(url) {
                Image(uiImage: image).renderingMode(.original).resizable().scaledToFit().padding(size * 0.18).accessibilityIgnoresInvertColors()
            } else {
                Image(systemName: fallback).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.ink)
            }
        }
        .frame(width: size, height: size)
        // Also after a failed try: the store then goes up a revision.
        .onChange(of: store.revision, initial: true) { store.request(url) }
        .accessibilityHidden(true)
    }
}

extension SymbolDisc {
    init(_ category: ChecklistCategory, data: GameData, size: CGFloat = 44) {
        self.init(url: data.iconURL(category), fallback: category.symbol, size: size)
    }
}

extension ChecklistCategory {
    /// SF Symbol for places where the game's own map symbol is not available.
    var symbol: String {
        switch id {
        case "story": return "book.fill"
        case "optional": return "questionmark"
        case "gangops": return "theatermasks.fill"
        case "bankjobs": return "building.columns.fill"
        case "payday": return "dollarsign"
        case "smash", "fence-jewel": return "diamond.fill"
        case "stickups": return "basket.fill"
        case "vaults": return "lock.fill"
        case "cards": return "rectangle.portrait.on.rectangle.portrait.fill"
        case "waink-loc": return "camera.viewfinder"
        case "underwater": return "water.waves"
        case "mags": return "magazine.fill"
        case "meditation": return "figure.mind.and.body"
        case "flamingos": return "bird.fill"
        case "playlists": return "music.note"
        case "styles": return "tshirt.fill"
        case "races": return "flag.checkered"
        case "racegold": return "medal.fill"
        case "shooting": return "scope"
        case "videogames": return "gamecontroller.fill"
        case "pool": return "8.circle.fill"
        case "minigolf": return "figure.golf"
        case "hoops": return "basketball.fill"
        case "drones": return "airplane"
        case "stunts": return "arrow.up.right"
        case "challenges": return "star.fill"
        case "bret": return "target"
        case "vehicles", "fence-veh": return "car.fill"
        case "weapons": return "shield.fill"
        case "animals": return "pawprint.fill"
        default: return "shippingbox.fill"
        }
    }
}

/// An in-game photo, scaled down while decoding. Fills the given frame.
struct RemotePhoto: View {
    let url: URL
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        // An overlay, because a filling photo is larger than its frame and would stretch the layout.
        Color.well.overlay {
            if let image {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity).accessibilityIgnoresInvertColors()
            } else if failed {
                VStack(spacing: 6) {
                    Image(systemName: "photo").font(.title2)
                    Text("Photo not available").font(.footnote).multilineTextAlignment(.center)
                }
                .foregroundStyle(.inkTertiary)
            } else {
                ProgressView().tint(.inkSecondary)
            }
        }
        .clipped()
        .task(id: url) {
            if let cached = PhotoStore.shared.cached(url) { image = cached; return }
            image = nil
            failed = false
            while !Task.isCancelled {
                do {
                    let loaded = try await PhotoStore.shared.load(url)
                    failed = false
                    withAnimation(.easeOut(duration: 0.25)) { image = loaded }
                    return
                } catch {
                    if Task.isCancelled { return }
                    failed = true
                    // The server has no such photo; anything else may be over in a moment.
                    if (error as? URLError)?.code == .badServerResponse { return }
                    try? await Task.sleep(for: .seconds(20))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(failed ? ui("Photo not available") : ui("Photo of the place"))
        .accessibilityAddTraits(.isImage)
    }
}

// MARK: - Page furniture

/// Where the facts come from: closed by default, never in the way.
struct SourceFooter: View {
    let sources: [String]
    var video: String?

    private var links: [URL] { sources.compactMap(webURL) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let url = webURL(video) {
                Link(destination: url) {
                    Label("Find videos on YouTube", systemImage: "play.rectangle.fill").frame(minHeight: 44)
                }
                .foregroundStyle(.ink)
            }
            if !links.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(links, id: \.self) { url in
                            Link(destination: url) {
                                Text(url.host()?.replacingOccurrences(of: "www.", with: "") ?? url.absoluteString)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                        }
                    }
                } label: {
                    Label(links.count == 1 ? ui("1 source") : ui("%lld sources", links.count), systemImage: "text.book.closed.fill").frame(minHeight: 44)
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(.inkSecondary)
        .tint(.inkSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Nothing here yet, with the way out.
struct EmptyHint: View {
    let title: String
    let text: String
    let symbol: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol).foregroundStyle(.ink)
        } description: {
            Text(text).foregroundStyle(.inkSecondary)
        }
    }
}

extension View {
    /// Night water behind a scrolling page.
    func pageBackground() -> some View {
        scrollContentBackground(.hidden).background(Color.page.ignoresSafeArea())
    }
}
