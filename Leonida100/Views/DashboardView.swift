import SwiftUI

struct DashboardView: View {
    let data: GameData
    @EnvironmentObject var progress: ProgressStore
    @EnvironmentObject var dataStore: DataStore
    @State private var confirmReset = false
    @State private var showProfiles = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Button {
                        showProfiles = true
                    } label: {
                        Label(progress.active.name, systemImage: "person.crop.circle")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    ring
                    groups
                    stats
                    trophiesLink
                    tips
                    dataInfo
                }
                .padding()
            }
            .screenBackground()
            .navigationTitle("Leonida 100%")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        SearchView(data: data)
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Profiles & backup") { showProfiles = true }
                        Link("Suggest a feature", destination: Feedback.feature)
                        Link("Report missing data", destination: Feedback.data)
                        Button("Reset this profile", role: .destructive) { confirmReset = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showProfiles) { ProfilesView(data: data) }
            .confirmationDialog("Reset all progress of “\(progress.active.name)”?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) { progress.reset() }
            }
        }
    }

    private var ring: some View {
        let value = progress.overall(data)
        return ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: 18)
            Circle()
                .trim(from: 0, to: value / 100)
                .stroke(AngularGradient(colors: [Theme.magenta, Theme.cyan, Theme.magenta], center: .center),
                        style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(duration: 0.8), value: value)
            VStack(spacing: 2) {
                Text(String(format: "%.1f%%", value))
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                Text("A Long Road")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 210, height: 210)
        .padding(.vertical, 8)
    }

    private var groups: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(data.checklist.groups) { group in
                let weight = data.checklist.categories.filter { $0.group == group.id }.reduce(0) { $0 + $1.weight }
                let value = progress.groupFraction(group.id, data)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(group.name).font(.headline)
                        Spacer()
                        Text("\(Int(value * 100))% · weight \(weight)%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ProgressBar(value: value)
                }
            }
        }
        .glassCard()
    }

    private var stats: some View {
        let cats = data.checklist.categories
        let done = cats.filter { progress.isComplete($0) }.count
        let chapter = data.chapterName(progress.currentChapter)
        return HStack {
            stat("\(done)/\(cats.count)", "categories")
            stat("~\(Int(progress.remainingHours(data).rounded())) h", "remaining")
            stat(chapter, "current")
        }
        .glassCard()
    }

    private var trophiesLink: some View {
        let all = data.trophies.trophies
        let earned = all.filter { progress.isChecked($0.id) }.count
        return NavigationLink {
            TrophiesView(data: data)
        } label: {
            HStack {
                Image(systemName: "trophy.fill").foregroundStyle(Theme.cyan)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Trophies \(earned)/\(all.count)").font(.headline)
                    ProgressBar(value: Double(earned) / Double(max(all.count, 1)))
                }
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .glassCard()
        }
        .buttonStyle(.plain)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var tips: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick tips").font(.headline)
            ForEach(data.checklist.quickTips, id: \.self) { tip in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "sparkle").foregroundStyle(Theme.magenta)
                    Text(tip).font(.subheadline)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private var dataInfo: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Data").font(.headline)
                Spacer()
                if dataStore.refreshing {
                    ProgressView()
                } else {
                    Button("Update") { Task { await dataStore.refresh() } }
                        .font(.subheadline.weight(.semibold))
                }
            }
            Text("\(dataStore.sourceLabel) · updated \(data.manifest.updated.prefix(10))")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let error = dataStore.lastError {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
            Text("Fan-made guide compiled from public sources. Unverified details are marked as such.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                Link(destination: Feedback.data) { Label("Report missing data", systemImage: "exclamationmark.bubble") }
                Link(destination: Feedback.feature) { Label("Suggest a feature", systemImage: "lightbulb") }
            }
            .font(.caption.weight(.semibold))
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}

/// GitHub issue forms: app ideas go to the app repo, content gaps to the data repo.
enum Feedback {
    static let feature = URL(string: "https://github.com/LopeKinz/leonida100/issues/new?labels=enhancement&title=Feature%3A%20")!
    static let data = URL(string: "https://github.com/LopeKinz/leonida100-data/issues/new?title=Missing%20data%3A%20&body=What%20is%20missing%20or%20wrong%3F%0A%0ACategory%20%2F%20mission%20%2F%20map%20layer%3A%0A%0ASource%20(link%20to%20guide%2C%20video%20or%20screenshot)%3A%0A")!
}
