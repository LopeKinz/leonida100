import SwiftUI

/// Only direct links and explicitly associated pins belong on a detail screen.
struct GlitchLinks: View {
    let play: Playthrough
    let ids: [String]
    var isCurrent = false
    var onMap = false
    @Environment(Router.self) private var router

    private var notes: [GameGlitch] {
        var seen = Set<String>()
        let matches = ids.flatMap { play.data.glitches(for: $0) }
        return matches.filter { seen.insert($0.id).inserted && !play.covers($0) }
            .sorted { $0.urgency < $1.urgency }
    }

    var body: some View {
        let matches = notes
        if !matches.isEmpty {
            let warnings = isCurrent ? matches.filter(play.shouldWarn) : []
            let remaining = matches.filter { row in !warnings.contains { $0.id == row.id } }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(warnings) { note in warning(note) }
                if remaining.count == 1, let single = remaining.first {
                    link(single)
                } else if !remaining.isEmpty {
                    DisclosureGroup {
                        ForEach(remaining) { note in link(note) }
                    } label: {
                        let fixed = remaining.allSatisfy { $0.status == .patched }
                        Label(fixed ? ui("Past fixes · %lld", remaining.count) : ui("Tips and issues · %lld", remaining.count),
                              systemImage: fixed ? "checkmark.seal" : "lightbulb")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary)
                            .frame(minHeight: 44)
                    }
                    .tint(.go)
                }
            }
            .padding(.horizontal, onMap ? 0 : Space.margin)
            .padding(.top, onMap ? 0 : 12)
        }
    }

    private func link(_ note: GameGlitch) -> some View {
        let context = play.data.mission(note.afterMission).map { ui("After mission %lld", $0.number) + " · " } ?? ""
        return FactLink(label: context + note.label, symbol: note.symbol, text: note.title) {
            router.open(.glitch(note.id))
        }
    }

    private func warning(_ note: GameGlitch) -> some View {
        Button { router.open(.glitch(note.id)) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(note.risk.title + " · " + note.status.title, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.caution)
                    Text(note.title).font(.headline).foregroundStyle(.ink)
                    Text(note.summary).font(.subheadline).foregroundStyle(.inkSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.caution).accessibilityHidden(true)
            }
            .padding(12)
            .background(.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityIdentifier("glitch.warning.\(note.id)")
    }
}
