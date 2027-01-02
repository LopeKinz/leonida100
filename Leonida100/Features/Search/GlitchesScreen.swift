import SwiftUI

/// Relevant warnings stay at the top. Browsing the rest never changes the chosen trip.
struct GlitchesScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var scope = GlitchScope.all
    @State private var query = ""
    @State private var showLater = false
    @State private var onlyUpdated = false
    @State private var index: GlitchIndex?
    @State private var help = false

    var body: some View {
        let play = progress.play(data)
        let matching = index?.matches(query)
        let rows = scope.ordered(play.glitchSuggestions.filter { row in
            scope.accepts(row, mark: play.profile.glitchMarks[row.id]) && (matching?.contains(row.id) ?? true)
                && (!onlyUpdated || store.changedGlitches.contains(row.id))
        })
        let visible = rows.filter { !$0.covered }
        let hidden = rows.filter(\.covered)
        let pins = Array(Set(visible.flatMap(\.note.pins))).sorted()
        DetailPage(title: ui("Glitches & fixes"), isLong: true) {
            controls(count: rows.count, pins: pins)
        } content: {
            if rows.isEmpty {
                empty
            } else {
                ForEach(visible) { row in
                    GlitchRow(data: data, row: row, mark: play.profile.glitchMarks[row.id])
                }
                if !hidden.isEmpty {
                    if !visible.isEmpty && query.isEmpty {
                        Button { showLater.toggle() } label: {
                            HStack(spacing: 10) {
                                Label(ui("%lld later reports hidden", hidden.count), systemImage: "eye.slash.fill")
                                Spacer()
                                Image(systemName: showLater ? "chevron.up" : "chevron.down")
                            }
                            .multilineTextAlignment(.leading).font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 54).foregroundStyle(.inkSecondary)
                        }
                        .buttonStyle(.row)
                        .padding(.horizontal, Space.margin)
                    }
                    if showLater || visible.isEmpty || !query.isEmpty {
                        ForEach(hidden) { row in
                            GlitchRow(data: data, row: row, mark: play.profile.glitchMarks[row.id])
                        }
                    }
                }
            }
        } tools: {
            Button { help = true } label: { Label("About these reports", systemImage: "info.circle") }
                .alert("About these reports", isPresented: $help) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Reports refresh with the map data. Rockstar fixes are labelled separately. The app cannot detect your game version. Your marks stay in this playthrough and its backups.")
                }
        }
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await store.refresh() }
        .task(id: ObjectIdentifier(data)) {
            if store.changedGlitches.isEmpty { onlyUpdated = false }
            let fresh = await Task.detached(priority: .userInitiated) { [data] in GlitchIndex(data) }.value
            if !Task.isCancelled { index = fresh }
        }
        .onChange(of: progress.activeID) { scope = .all; query = ""; showLater = false; onlyUpdated = false }
        .onChange(of: scope) { showLater = false }
    }

    private func controls(count: Int, pins: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Glitches & fixes").signFont(32).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            if !store.changedGlitches.isEmpty {
                Toggle(ui("%lld new or updated reports", store.changedGlitches.count), isOn: $onlyUpdated)
                    .tint(.go).font(.subheadline.weight(.semibold)).foregroundStyle(.ink)
                    .accessibilityIdentifier("glitches.recent")
            }
            if let message = store.problem {
                Text(message).font(.footnote).foregroundStyle(.caution)
            }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.inkSecondary)
                TextField("Mission, problem or trick", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().foregroundStyle(.ink)
                    .accessibilityIdentifier("glitches.query")
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel("Clear").foregroundStyle(.inkSecondary)
                }
            }
            .padding(.leading, 14).padding(.trailing, 4)
            .frame(minHeight: 48).background(.surface, in: RoundedRectangle(cornerRadius: 16))
            HStack(spacing: 8) {
                shortcut(.current, title: ui("For me"), icon: "person.fill", id: "glitches.current")
                shortcut(.latest, title: ui("Latest tricks"), icon: "clock", id: "glitches.latest")
            }
            HStack {
                Menu {
                    Picker("Filter", selection: $scope) {
                        ForEach(GlitchScope.allCases, id: \.self) { filter in
                            Text(ui(filter.rawValue)).tag(filter)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(ui(scope.rawValue))
                        Text(String(count)).monospacedDigit()
                        Image(systemName: "chevron.down").font(.footnote.bold())
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                    .multilineTextAlignment(.leading).frame(minHeight: 44)
                }
                .accessibilityIdentifier("glitches.scope")
                Spacer(minLength: 4)
                if !pins.isEmpty {
                    Button { router.showOnMap(.stops(pins, selected: nil)) } label: {
                        Label(ui("%lld on map", pins.count), systemImage: "map.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.row)
                    .accessibilityIdentifier("glitches.map")
                }
            }
            Hairline()
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 8)
    }

    private func shortcut(_ value: GlitchScope, title: String, icon: String, id: String) -> some View {
        let selected = scope == value
        return Button { scope = selected ? .all : value } label: {
            Label(title, systemImage: selected ? "checkmark" : icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? Color.go : Color.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Color.go.opacity(0.12) : Color.surface,
                            in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No matching report").font(.headline).foregroundStyle(.ink)
            if scope == .marked && query.isEmpty {
                Text("Open a report to save it or record whether it worked for you.").foregroundStyle(.inkSecondary)
            }
            if data.glitches.isEmpty {
                Button("Check now") { Task { await store.refresh() } }
                    .frame(minHeight: 44).foregroundStyle(.go).disabled(store.refreshing)
            } else {
                Button("All reports") { scope = .all; query = ""; onlyUpdated = false }
                    .frame(minHeight: 44).foregroundStyle(.go)
            }
        }
        .padding(Space.margin)
    }
}

private struct GlitchRow: View {
    let data: GameData
    let row: Playthrough.GlitchSuggestion
    let mark: GlitchMark?
    @Environment(Router.self) private var router

    private var title: String {
        guard row.covered else { return row.note.title }
        if let m = row.note.targets.compactMap(data.mission).first {
            return ui("Hidden report for mission %lld", m.number)
        }
        return data.chapter(row.note.chapter).map { ui("Hidden report · %@", $0.shortLabel) } ?? ui("Hidden glitch report")
    }

    var body: some View {
        let note = row.note
        Button { router.open(.glitch(note.id)) } label: {
            HStack(spacing: 12) {
                Image(systemName: row.covered ? "eye.slash" : note.symbol)
                    .font(.headline).frame(width: 28)
                    .foregroundStyle(row.covered ? Color.inkTertiary : note.isWarning ? Color.caution : Color.go)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    if let reason = row.reason, !row.covered {
                        Text(reason).font(.footnote.weight(.semibold)).foregroundStyle(.go)
                    }
                    Text(title).font(.headline).foregroundStyle(.ink)
                    Text(row.covered ? ui("Open to reveal") : note.datedLabel)
                        .font(.subheadline).foregroundStyle(.inkSecondary)
                    if let mark, !row.covered {
                        Label(mark.title, systemImage: mark.symbol)
                            .font(.footnote.weight(.medium)).foregroundStyle(.inkSecondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track)
            }
            .multilineTextAlignment(.leading).frame(minHeight: 56).padding(.vertical, 12)
        }
        .buttonStyle(.row)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, 40) }
        .padding(.horizontal, Space.margin)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("glitches.\(note.id)")
    }
}
