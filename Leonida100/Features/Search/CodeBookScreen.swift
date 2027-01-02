import SwiftUI

struct CodeBookScreen: View {
    let data: GameData
    @State private var book: CodeBook?
    @State private var scope = CodeBook.Scope.safes
    @State private var hideFound = false
    @State private var help = false
    @State private var query: String
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    init(data: GameData, filter: String) {
        self.data = data
        _query = State(initialValue: filter)
    }

    var body: some View {
        let play = progress.play(data)
        let current = query.isEmpty ? book?.results(scope: .current, query: "", play: play, hideFound: true) ?? [] : []
        let focused = scope == .current && query.isEmpty
        let inMission = play.activeMission != nil || play.activeQuest != nil
        let rows = focused ? current : book?.results(scope: scope, query: query, play: play, hideFound: hideFound) ?? []
        let pins = rows.compactMap { data.marker($0.id) == nil ? nil : $0.id }
        DetailPage(title: ui("Safe codes"), isLong: true) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Safe codes").signFont(34).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.inkSecondary)
                    TextField("Search all codes and clues", text: $query, prompt: Text("Search all codes and clues").foregroundColor(.inkSecondary))
                        .textInputAutocapitalization(.never).autocorrectionDisabled().foregroundStyle(.ink)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                        }.accessibilityLabel("Clear").foregroundStyle(.inkSecondary)
                    }
                }
                .padding(.leading, 14).padding(.trailing, 4)
                .frame(minHeight: 48).background(.surface, in: RoundedRectangle(cornerRadius: 16))
                HStack {
                    Menu {
                        ForEach(CodeBook.Scope.allCases.filter { $0 != .current || !current.isEmpty }, id: \.self) { section in
                            Button {
                                query = ""
                                scope = section
                            } label: {
                                if query.isEmpty && scope == section {
                                    Label(ui(section.rawValue), systemImage: "checkmark")
                                } else { Text(ui(section.rawValue)) }
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text(ui(query.isEmpty ? scope.rawValue : CodeBook.Scope.all.rawValue))
                            Image(systemName: "chevron.down").font(.footnote.bold())
                        }
                        .multilineTextAlignment(.leading).font(.headline).foregroundStyle(.go).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("codes.scope")
                    Spacer(minLength: 4)
                    if pins.isEmpty {
                        Text(String(rows.count)).font(.headline.monospacedDigit()).foregroundStyle(.inkSecondary)
                    } else {
                        Button { router.showOnMap(focused && inMission ? .guide(pins, selected: nil) : .stops(pins, selected: nil)) } label: {
                            Label(ui("%lld on map", pins.count), systemImage: "map.fill")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.row)
                        .accessibilityIdentifier("codes.map")
                    }
                }
                if focused {
                    Button("Safes with codes") { scope = .safes }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.go).frame(minHeight: 44)
                } else if scope != .mission || !query.isEmpty {
                    Toggle("Hide found", isOn: $hideFound).tint(.go).foregroundStyle(.ink).frame(minHeight: 44)
                }
                Hairline()
                if scope == .safes && !current.isEmpty {
                    Button { scope = .current } label: {
                        HStack(spacing: 10) {
                            Label(inMission ? ui("Active mission") : ui("Active trip"), systemImage: inMission ? "play.fill" : "flag.fill")
                            Spacer(minLength: 0)
                            Text("Current codes")
                            Image(systemName: "chevron.right").font(.footnote.bold())
                        }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                        .multilineTextAlignment(.leading).frame(minHeight: 44)
                    }
                    .buttonStyle(.row).accessibilityIdentifier("codes.current")
                }
            }
            .padding(.horizontal, Space.margin).padding(.vertical, 12)
        } content: {
            if book == nil {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if rows.isEmpty {
                EmptyHint(title: focused ? ui("No open codes left") : ui("No matching codes"), text: ui("Try another filter or look up a place by name."), symbol: "lock")
                    .padding(Space.margin)
            } else {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 0) {
                        if let marker = data.marker(row.id) {
                            GuidePinRow(data: data, marker: marker, id: row.id, ids: focused ? pins : [row.id],
                                        origin: nil, district: row.context, guided: focused && inMission)
                        } else if let route = row.route {
                            Button { router.open(route) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    if focused && !inMission {
                                        Label("Trip destination", systemImage: "flag.checkered").font(.footnote.weight(.bold)).foregroundStyle(.go)
                                    } else if row.id == play.profile.activeMissionID {
                                        Label("Active mission", systemImage: "play.fill").font(.footnote.weight(.bold)).foregroundStyle(.go)
                                    }
                                    Text(row.name).font(.headline).foregroundStyle(.ink)
                                    if let context = row.context { Text(context).font(.footnote).foregroundStyle(.inkSecondary) }
                                    Text(row.codes.joined(separator: "\n")).monospacedDigit().foregroundStyle(.go)
                                }
                                .multilineTextAlignment(.leading)
                                .padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.row)
                        } else if let report = row.report {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Reported · no exact pin", systemImage: "exclamationmark.triangle")
                                    .font(.footnote.weight(.semibold)).foregroundStyle(.caution)
                                Text(report.name).font(.headline).foregroundStyle(.ink)
                                Text(report.codes.joined(separator: " / ")).font(.headline.monospacedDigit()).foregroundStyle(.go)
                                Text(report.note).font(.subheadline).foregroundStyle(.inkSecondary)
                                SourceFooter(sources: report.sources)
                            }
                            .padding(.vertical, 14)
                        }
                        Hairline()
                    }
                    .padding(.horizontal, Space.margin)
                }
            }
        } tools: {
            Button { help = true } label: { Label("Code tips", systemImage: "info.circle") }
                .alert("Code tips", isPresented: $help) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Keep leading zeros. If a number varies, check the scene and save your own combination under place actions.")
                }
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: ObjectIdentifier(data)) {
            let fresh = await Task.detached(priority: .userInitiated) { [data] in CodeBook(data: data) }.value
            if !Task.isCancelled { book = fresh }
        }
        .onChange(of: progress.activeID) { query = ""; scope = .safes; hideFound = false }
    }
}
