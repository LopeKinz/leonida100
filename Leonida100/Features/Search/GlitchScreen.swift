import SwiftUI

struct GlitchScreen: View {
    let data: GameData
    let note: GameGlitch
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var revealedFor: UUID?

    var body: some View {
        let play = progress.play(data)
        if play.covers(note) && revealedFor != progress.activeID {
            DetailPage(title: ui("Hidden glitch report")) {
                VStack(alignment: .leading, spacing: 16) {
                    Label("Spoiler hidden", systemImage: "eye.slash.fill")
                        .font(.headline).foregroundStyle(.go)
                    Text("This report concerns a later part of the game. Revealing it does not change your progress.")
                        .foregroundStyle(.ink)
                    Button("Reveal this report") { revealedFor = progress.activeID }
                        .buttonStyle(.secondary)
                }.padding(Space.margin)
            } content: {
            } tools: {
            }
        } else {
            DetailPage(title: note.title) {
                heading
            } content: {
                advice
                locations
                related(play)
                sources
            } tools: {
                ReportMenu(name: note.title, id: note.id)
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(note.label, systemImage: note.symbol).font(.subheadline.weight(.bold))
                .foregroundStyle(note.isWarning || note.status == .disputed ? Color.caution : Color.go)
            EntryTitle(name: note.title)
            Text(note.summary).font(.body).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if note.status == .patched {
                Label("Rockstar lists this as fixed. If it still happens, check for a game update.", systemImage: "checkmark.seal")
                    .font(.callout).foregroundStyle(.inkSecondary)
            } else if note.isWarning {
                VStack(alignment: .leading, spacing: 5) {
                    Label(note.risk.title, systemImage: "exclamationmark.triangle.fill")
                        .font(.headline).foregroundStyle(.caution)
                    Text("Save in a separate slot in GTA VI first. A Leonida backup only restores your companion data.")
                        .font(.callout).foregroundStyle(.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14).background(.surface, in: RoundedRectangle(cornerRadius: 16))
            }
            if note.status == .reported || note.status == .disputed {
                Text(note.status == .disputed
                     ? ui("Sources disagree. Check your game version and keep your original save.")
                     : ui("Player report. Results may differ on your game version."))
                    .font(.subheadline).foregroundStyle(.inkSecondary)
            }
            markMenu
            Hairline()
        }
        .padding(.horizontal, Space.margin).padding(.top, 12)
    }

    private var markMenu: some View {
        let mark = progress.active.glitchMarks[note.id]
        return Menu {
            ForEach(GlitchMark.allCases, id: \.self) { choice in
                Button { progress.setGlitchMark(choice, for: note.id, data: data) } label: {
                    Label(choice.title, systemImage: choice == mark ? "checkmark" : choice.symbol)
                }
            }
            if mark != nil {
                Button("Clear my mark", role: .destructive) { progress.setGlitchMark(nil, for: note.id, data: data) }
            }
        } label: {
            HStack(spacing: 8) {
                Label(mark?.title ?? ui("Save or record result"), systemImage: mark?.symbol ?? "bookmark")
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
            }
            .font(.headline).foregroundStyle(.go).multilineTextAlignment(.leading).frame(minHeight: 44)
        }
        .accessibilityIdentifier("glitch.mark")
    }

    @ViewBuilder private var advice: some View {
        if note.status != .patched, let steps = note.steps {
            PageSection(note.kind == .bug ? ui("What to do") : ui("How it works")) {
                Text(steps).foregroundStyle(.ink).textSelection(.enabled).padding(.horizontal, Space.margin)
            }
        }
        if let remedy = note.remedy {
            PageSection(ui("If you get stuck")) {
                Text(remedy).foregroundStyle(.ink).textSelection(.enabled).padding(.horizontal, Space.margin)
            }
        }
    }

    @ViewBuilder private var locations: some View {
        if !note.pins.isEmpty {
            PageSection(ui("On the map")) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(note.pins, id: \.self) { id in
                        if let marker = data.marker(id) {
                            FactLink(label: data.nearestName(to: marker.point) ?? marker.layer.name,
                                     symbol: "mappin.circle.fill", text: marker.point.displayTitle ?? marker.layer.name) {
                                router.showOnMap(.stops(note.pins, selected: id))
                            }
                        }
                    }
                }
                .padding(.horizontal, Space.margin)
            }
        }
    }

    private func route(_ id: String) -> Route? {
        if data.mission(id) != nil { return .mission(id) }
        if data.item(id) != nil { return .item(id) }
        if data.category(id) != nil { return .category(id) }
        if data.missable(id) != nil { return .missable(id) }
        if data.trophy(id) != nil { return .trophy(id) }
        return nil
    }

    private var relatedIDs: [String] {
        guard let gate = note.afterMission else { return note.targets }
        return [gate] + note.targets.filter { $0 != gate }
    }

    @ViewBuilder private func related(_ play: Playthrough) -> some View {
        let ids = relatedIDs
        if !ids.isEmpty {
            PageSection(ui("Related entries")) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(ids, id: \.self) { id in
                        if let name = data.glitchTargetName(id) {
                            if let route = route(id) {
                                FactLink(label: context(id), symbol: "arrow.turn.down.right", text: name, isDone: play.completedGlitchTarget(id)) {
                                    router.open(route)
                                }
                            } else {
                                Label(name, systemImage: "mappin").foregroundStyle(.inkSecondary)
                            }
                        }
                    }
                }
                .padding(.horizontal, Space.margin)
            }
        }
    }

    private func context(_ id: String) -> String {
        if let mission = data.mission(id) {
            return note.afterMission == id ? ui("After mission %lld", mission.number) : ui("Mission %lld", mission.number)
        }
        if data.trophy(id) != nil { return ui("Trophies") }
        return data.category(ofItem: id)?.name ?? ui("Checklist")
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 8) {
            Hairline()
            if let date = note.formattedDate {
                Text(note.status == .patched ? ui("Fix dated %@", date) : ui("Report dated %@", date))
                    .font(.subheadline).foregroundStyle(.inkSecondary)
            }
            if note.origin != nil {
                Label("Automatically added from the linked source", systemImage: "arrow.triangle.2.circlepath")
                    .font(.footnote).foregroundStyle(.inkTertiary)
            }
            if let ids = note.sourceIDs, !ids.isEmpty {
                Text("Open GTA 6 Map · fbritoferreira · CC BY 4.0").font(.footnote).foregroundStyle(.inkSecondary)
                Text(ids.joined(separator: " · ")).font(.caption).foregroundStyle(.inkTertiary).textSelection(.enabled)
            }
            SourceFooter(sources: note.sources)
        }
        .padding(.horizontal, Space.margin).padding(.top, Space.section)
    }
}
