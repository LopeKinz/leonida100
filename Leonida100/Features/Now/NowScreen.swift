import SwiftUI

/// The first screen: what to do next, how to start it, and what is lost by starting it now.
struct NowScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var topInset: CGFloat = 59

    var body: some View {
        let play = progress.play(data), profile = play.profile
        let options = play.missionOptions
        let next = options.map(\.mission)
        let active = MissionGuide(play)
        let isFresh = profile.checked.isEmpty && profile.counts.values.allSatisfy { $0 == 0 }
        RootPage(tab: .now, hasHero: true) {
            NowHero(data: data, isStoryDone: next.isEmpty, topInset: topInset)
            if progress.saveError != nil { SaveWarning() }
            if isFresh && active == nil { PositionOffer().transition(.opacity) }
            if !profile.tripIDs.isEmpty && active == nil {
                TripResume(play: play).padding(.horizontal, Space.margin).padding(.top, 8)
            }
            if let active {
                ActiveGuidePanel(play: play, guide: active).padding(.top, 8)
            } else if let mission = next.first {
                if let first = options.first, options.count > 1 {
                    Label(first.explanation, systemImage: "arrow.triangle.branch")
                        .font(.subheadline.weight(.medium)).foregroundStyle(first.lost == 0 ? Color.go : .caution)
                        .padding(.horizontal, Space.margin).padding(.vertical, 8)
                }
                ZStack(alignment: .top) {
                    NextMissionCard(data: data, mission: mission)
                        .id(mission.id)
                        .transition(reduceMotion ? .opacity : .push(from: .trailing))
                }
                .padding(.top, 8)
                AlsoPossible(data: data, missions: Array(next.dropFirst()))
            } else {
                AfterStoryCard(data: data).padding(.top, 8)
            }
            if play.canRoam {
                Button { router.open(.chapterPlan) } label: { Label("Chapter plan", systemImage: "map.fill") }
                    .buttonStyle(.secondary)
                    .padding(.horizontal, Space.margin)
                    .padding(.top, 16)
            }
            if active == nil { TimelyJobs(play: play) }
            BeforeYouGo(data: data)
            if active == nil { ChoicesAhead(data: data, missions: next) }
            OpenSideQuests(data: data)
            if next.isEmpty {
                LeftForHundred(data: data)
            } else {
                OpenActivities(data: data)
            }
            TrophiesInReach(data: data, isStoryDone: next.isEmpty)
            if !next.isEmpty, !isFresh {
                Button { router.sheet = .position } label: {
                    Text("Not where you are? Set your position")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.row)
                .padding(.horizontal, Space.margin)
                .padding(.top, Space.section)
            }
        }
        .navigationTitle("Now")
        .toolbar(.hidden, for: .navigationBar)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { if $0 > 0 { topInset = $0 } }
    }
}

/// Ticks that do not reach the disk would be gone after a restart: say so where every visit starts.
private struct SaveWarning: View {
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.sheet = .playthroughs } label: {
            Label("Your progress is not being saved. Tap for details.", systemImage: "exclamationmark.triangle.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.caution)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .padding(.vertical, 4)
    }
}

private struct NowHero: View {
    let data: GameData
    let isStoryDone: Bool
    let topInset: CGFloat
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let play = progress.play(data)
        // The map keeps its height at every text size: larger text goes on below it, and the band between the controls and
        // the title always has room for the arrow and the next stop.
        title(play)
            .padding(.top, topInset + 135)
            .background(alignment: .top) {
                ZStack {
                    RouteMap(data: data, progress: play.roadProgress, insets: EdgeInsets(top: topInset + 46, leading: 40, bottom: 67, trailing: 40))
                        .animation(reduceMotion ? nil : .smooth(duration: 1), value: play.roadProgress)
                    scrim
                }
                .frame(height: topInset + 206)
            }
            .overlay(alignment: .top) { controls.padding(.top, topInset).frame(maxHeight: .infinity, alignment: .top).staysOnPull() }
    }

    /// Like `HeroScrim`, but dark only behind the title and the clock, not in the band between them.
    private var scrim: some View {
        ZStack {
            LinearGradient(stops: [.init(color: .page.opacity(0), location: 0), .init(color: .page.opacity(0.85), location: 0.4), .init(color: .page, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 88)
                .frame(maxHeight: .infinity, alignment: .bottom)
            LinearGradient(colors: [.page.opacity(0.78), .page.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: topInset + 40)
                .frame(maxHeight: .infinity, alignment: .top)
                .staysOnPull()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var controls: some View {
        HStack {
            Button { router.sheet = .playthroughs } label: {
                Label(progress.active.name, systemImage: "gearshape.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .floatingGlass(in: Capsule())
            .accessibilityLabel("Playthrough")
            .accessibilityValue(progress.active.name)
            .accessibilityHint("Opens playthroughs and settings")
            Spacer(minLength: 16)
            GlassButton(title: ui("Ask"), symbol: "sparkles", size: 44) { router.sheet = .ask }
        }
        .padding(.horizontal, Space.margin)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func title(_ play: Playthrough) -> some View {
        let count = isStoryDone ? (done: play.storyDone, total: data.missions.count) : play.progress(ofChapter: play.chapter)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(isStoryDone ? ui("Story done") : data.chapter(play.chapter)?.name ?? ui("Chapter %lld", play.chapter))
                    .signFont(31)
                    .foregroundStyle(.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Text(isStoryDone ? ui("The whole road is behind you") : distance(count.total - count.done, chapter: play.chapter))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.inkSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CountLabel(value: "\(count.done)", needed: "\(count.total)", size: 31, isDone: true).fixedSize()
        }
        .padding(.horizontal, Space.margin)
        .padding(.bottom, 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func distance(_ left: Int, chapter: Int) -> String {
        guard left > 0 else { return ui("Every mission here is done") }
        let missions = left == 1 ? ui("1 mission") : ui("%lld missions", left)
        guard let next = data.chapter(chapter + 1) else { return missions + ui(" to the end") }
        return ui("%@ to %@", missions, next.place?.label ?? next.shortLabel)
    }
}

/// First launch: somebody in the middle of the story should not have to start at mission 1.
private struct PositionOffer: View {
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.sheet = .position } label: {
            HStack(spacing: 12) {
                FactSymbol(name: "location.north.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Already playing?").font(.body.weight(.semibold)).foregroundStyle(.ink)
                    Text("Pick your last mission. Every one before it gets ticked.").font(.subheadline).foregroundStyle(.inkSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.track, lineWidth: 1.5))
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }
}

/// No mission left: how far it is to 100 %, or that it is done.
private struct AfterStoryCard: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    // The switches of the Progress tab.
    @AppStorage("fastest100") private var isFastest = false
    @AppStorage("progressPage") private var progressPage = "checklist"

    var body: some View {
        let play = progress.play(data), trophies = data.trophies.trophies.count, earned = play.earnedTrophies
        VStack(alignment: .leading, spacing: 6) {
            if play.isFinished {
                Text("100%").signFont(72).foregroundStyle(.go)
                Text("Everything on the list is done.").font(.title3.weight(.semibold)).foregroundStyle(.ink)
                Text(earned == trophies ? ui("All %lld trophies are yours too.", trophies) : ui("%lld of %lld trophies earned.", earned, trophies))
                    .foregroundStyle(.inkSecondary)
                if earned < trophies {
                    Button("Show the way to platinum") { router.open(.roadmap) }.buttonStyle(.secondary).padding(.top, 10)
                }
            } else {
                let hours = max(1, play.hoursToGo), open = data.checklist.categories.count - play.completeCategories
                Text("\(100 - play.percentDone)% to go").signFont(50).foregroundStyle(.ink)
                Text("About \(hours) \(hours == 1 ? ui("hour") : ui("hours")) in \(open) \(open == 1 ? ui("category") : ui("categories")).")
                    .foregroundStyle(.inkSecondary)
                Button("Show the fastest way") {
                    isFastest = true
                    progressPage = "checklist"
                    router.paths[.progress] = []
                    router.select(.progress)
                }
                .buttonStyle(.primary)
                .padding(.top, 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.margin)
        .background(.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}
