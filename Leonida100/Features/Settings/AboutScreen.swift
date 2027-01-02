import SwiftUI
import UIKit

/// What the app is, who made the data, and what it does with yours.
struct AboutScreen: View {
    let data: GameData

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Leonida 100%").signFont(34).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                    Text("A free companion for one full playthrough of Grand Theft Auto VI: what to do next, what you can still lose, and where everything is.")
                }
                .padding(.horizontal, Space.margin)
                .padding(.top, 12)
                PageSection(ui("Unofficial fan project")) {
                    Text("Fans make this app. It is not affiliated with, endorsed or sponsored by Rockstar Games or Take-Two Interactive. Grand Theft Auto and GTA are trademarks of Take-Two Interactive Software, Inc. Names, pictures and the map belong to their owners.")
                        .padding(.horizontal, Space.margin)
                }
                PageSection(ui("Thanks and sources")) { sources.padding(.horizontal, Space.margin) }
                PageSection(ui("Privacy")) { PrivacyText().padding(.horizontal, Space.margin) }
                PageSection(ui("Version")) { VersionInfo(data: data).padding(.horizontal, Space.margin) }
            }
            .font(.body)
            .foregroundStyle(.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 40)
        }
        .pageBackground()
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let map = data.map {
                Text("The map, its symbols and photos come from GTAVIMap, the markers from \(map.source). Thank you.")
                Text(map.license).font(.subheadline).foregroundStyle(.inkSecondary)
                if let url = webURL(map.sourceUrl) { AboutLink(title: ui("Open GTAVIMap"), symbol: "map", url: url) }
                AboutLink(title: ui("Visit Open GTA 6 Map"), symbol: "map", url: URL(string: "https://github.com/fbritoferreira/gta6")!)
            }
            Text("Missions, side quests, trophies and tips are put together from public guides. Every entry lists its sources. Guides can be wrong: report a mistake from the menu at the top of an entry.")
            if AppLanguage.current == .de {
                SettingsNote(ui("Some German guide titles are editorial translations. Search also understands the original names."))
            }
            AboutLink(title: ui("Game data on GitHub"), symbol: "doc.text", url: URL(string: Feedback.dataRepo)!)
        }
    }
}

private struct AboutLink: View {
    let title: String
    let symbol: String
    let url: URL

    var body: some View {
        Link(destination: url) { Label(title, systemImage: symbol).font(.body.weight(.semibold)).frame(minHeight: 44) }
            .foregroundStyle(.go)
    }
}

private struct PrivacyText: View {
    /// The same servers as `Net.hosts`.
    private let hosts = [("raw.githubusercontent.com", ui("Game data")), ("jeanropke.github.io", ui("Map symbols")), ("map-tiles.b-cdn.net", ui("The map and photos"))]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("The app collects nothing. No account, no ads, no tracking. Your progress is saved on this iPhone, in its own backup if you make one, and in the files you export.")
            Text("It loads data from three servers. Like every web server, they see your IP address and which file is requested, and nothing about your progress.")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(hosts, id: \.0) { host in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(host.1).font(.body.weight(.semibold))
                        Text(verbatim: host.0).font(.subheadline).foregroundStyle(.inkSecondary)
                    }
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .combine)
                    Hairline()
                }
            }
            Text("Answers use your offline guide and progress. Optional Apple Intelligence summaries run on this iPhone. Links to sources and videos open outside the app.")
            AboutLink(title: ui("Full privacy policy"), symbol: "hand.raised", url: Feedback.privacy)
        }
    }
}

private struct VersionInfo: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(DataStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(diagnostics).font(.subheadline).foregroundStyle(.inkSecondary).textSelection(.enabled)
            ShareLink(item: diagnostics) {
                Label("Share these details", systemImage: "square.and.arrow.up").font(.body.weight(.semibold)).frame(minHeight: 44)
            }
            .foregroundStyle(.go)
            Text("Add them when you report a problem. They contain nothing but the lines above.").font(.footnote).foregroundStyle(.inkTertiary)
        }
    }

    private var diagnostics: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "unknown", build = info?["CFBundleVersion"] as? String ?? "unknown"
        var lines = [ui("App: %@ (%@)", version, build),
                     ui("Game data: %@, format %lld", data.manifest.updated, data.manifest.schemaVersion),
                     ui("Device: %@, iOS %@", UIDevice.current.model, UIDevice.current.systemVersion),
                     ui("Text size: %@", String(describing: textSize)),
                     ui("Playthroughs: %lld", progress.profiles.count),
                     ui("Current one: chapter %lld, %@", progress.currentChapter, tickCount(progress.active.checked.count))]
        if let problem = store.problem { lines.append(ui("Data problem: %@", problem)) }
        if let error = progress.saveError { lines.append(ui("Save problem: %@", error)) }
        if progress.rescuedFile != nil { lines.append(ui("Old progress file could not be read")) }
        return lines.joined(separator: "\n")
    }
}
