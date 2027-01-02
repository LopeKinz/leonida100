import SwiftUI

/// Heading, search and filters above the entries of a category.
struct CategoryListHeader: View {
    let data: GameData
    let category: ChecklistCategory
    @Binding var filter: CategoryFilter
    @Binding var query: String
    var isSearching: FocusState<Bool>.Binding
    @Environment(ProgressStore.self) private var progress
    @AppStorage("fastest100") private var isFastest = false

    private var isStory: Bool { category.id == "story" }

    var body: some View {
        let play = progress.play(data), lister = CategoryLister(play: play, category: category), items = isStory ? [] : data.items(in: category.id)
        let count = isStory ? data.missions.count : items.count, done = isStory ? play.storyDone : items.filter { play.isDone($0.id) }.count
        let missed = items.filter { lister.filter(of: $0) == .missed }.count
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(isStory ? ui("All missions") : isFastest ? ui("Fastest order") : ui("All entries"), detail: isFastest && !isStory ? nil : "\(count)")
            if !isStory { FastestToggle(text: ui("Only as many as you still need, in the quickest order.")) }
            if count > 30 { searchField }
            if query.isEmpty && (isStory || !isFastest) {
                FilterBar(options: [(value: .open, name: ui("Open"), count: count - done - missed), (value: .done, name: category.doneWord, count: done)]
                              + (missed > 0 || filter == .missed ? [(value: .missed, name: ui("Missed"), count: missed)] : [])
                              + [(value: .all, name: ui("All"), count: nil)], selection: $filter)
            }
        }
        .padding(.top, Space.section)
        .padding(.bottom, 4)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.inkSecondary).accessibilityHidden(true)
            TextField("Search", text: $query, prompt: Text("Name or place").foregroundStyle(.inkTertiary))
                .foregroundStyle(.ink)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused(isSearching)
                .frame(minHeight: 44)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.inkSecondary).frame(width: 44, height: 44) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 14)
        .background(.well, in: Capsule())
        .padding(.horizontal, Space.margin)
    }
}

struct CategoryGroupHeading: View {
    let name: String
    let count: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(.headline).foregroundStyle(.inkSecondary)
            Spacer(minLength: 12)
            Text("\(count)").font(.subheadline).foregroundStyle(.inkTertiary).monospacedDigit()
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 24)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A mission in the story category, built like an entry row.
struct CategoryMissionRow: View {
    let data: GameData
    let mission: Mission
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        let isDone = progress.active.checked.contains(mission.id)
        let stage = progress.play(data).stage(for: mission.id)
        let parts = !isDone && (stage?.hasParts == true || progress.active.missionStages[mission.id] != nil)
        let locked = parts && stage?.isWaiting == true && progress.active.missionStages[mission.id] == nil
        let status = isDone ? ui("Done") : locked ? ui("Not open yet") : parts ? stage?.status ?? ui("Not done") : ui("Not done")
        HStack(spacing: 6) {
            if parts {
                Button { router.open(.mission(mission.id)) } label: {
                    Image(systemName: stage?.pause == nil ? "list.number" : "pause.circle")
                        .foregroundStyle(.go).frame(width: 44, height: 44)
                }.buttonStyle(.row)
            } else {
                TickButton(isOn: isDone, label: mission.name) { progress.tick(mission, data: data) }
            }
            Button { router.open(.mission(mission.id)) } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mission.name).font(.body.weight(.semibold)).foregroundStyle(isDone ? .inkTertiary : .ink)
                        Text(parts ? status : mission.region).placeFont().foregroundStyle(.inkSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    CharacterDots(character: mission.character, size: 24)
                }
                .frame(minHeight: 60)
            }
            .buttonStyle(.row)
        }
        .padding(.leading, Space.margin - 8)
        .padding(.trailing, Space.margin)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin + 42) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(mission.name), \(mission.region), \(mission.character)")
        .accessibilityValue(status)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.open(.mission(mission.id)) }
        .accessibilityActions {
            if !parts {
                Button(isDone ? ui("Mark as open") : ui("Mark as done")) { progress.tick(mission, data: data) }
            }
        }
    }
}

/// What the list leaves out although it counts.
struct CategoryListNote: View {
    let data: GameData
    let category: ChecklistCategory
    @Environment(Router.self) private var router

    var body: some View {
        let feeders = data.checklist.categories.filter { $0.countsTowards?.contains(category.id) == true }
        let listed = data.items(in: category.id).reduce(0) { $0 + ($1.amount ?? 1) }
        VStack(alignment: .leading, spacing: 4) {
            ForEach(feeders) { feeder in
                Button { router.open(.category(feeder.id)) } label: {
                    Text("“\(feeder.name)” counts here too. \(Text("Open").foregroundStyle(.go))")
                        .foregroundStyle(.inkSecondary)
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.row)
            }
            if category.id != "story" && feeders.isEmpty && listed < category.required {
                Text("The list has \(listed) of the \(category.required) you need. Count the others with +.").foregroundStyle(.inkSecondary)
            } else if let total = category.total, listed > total {
                Text("The list has \(listed) places, the game counts \(total). If one does not count, correct the number with −.").foregroundStyle(.inkSecondary)
            }
        }
        .font(.subheadline)
        .padding(.horizontal, Space.margin)
        .padding(.top, 14)
    }
}
