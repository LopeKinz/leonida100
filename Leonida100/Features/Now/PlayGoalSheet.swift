import SwiftUI

struct PlayGoalSheet: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(progress.activeName).font(.headline).foregroundStyle(.ink)
                    Text("The active guide, a trip you started and urgent warnings take priority.")
                        .font(.subheadline).foregroundStyle(.inkSecondary)
                    ForEach(PlayGoal.allCases, id: \.self) { goal in
                        choice(goal)
                    }
                    if !progress.active.later.isEmpty {
                        Button {
                            progress.restoreSuggestions()
                        } label: {
                            Label(ui("Suggest postponed tasks again · %lld", progress.active.later.count), systemImage: "arrow.counterclockwise")
                                .font(.callout.weight(.semibold))
                                .multilineTextAlignment(.leading).foregroundStyle(.go)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.row)
                    }
                }
                .padding(Space.margin)
            }
            .pageBackground()
            .navigationTitle("Play goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationBackground(.page)
    }

    private func choice(_ goal: PlayGoal) -> some View {
        var preview = progress.active
        preview.playGoal = goal
        let current = progress.active.playGoal == goal
        let next = Playthrough(data: data, profile: preview).nextTitle
        return Button {
            progress.setGoal(goal)
            dismiss()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: current ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(current ? Color.go : .inkSecondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(goal.title).font(.headline).foregroundStyle(.ink)
                    Text(description(goal)).font(.subheadline).foregroundStyle(.inkSecondary)
                    Text(ui("Up next · %@", next)).font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .background(.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityIdentifier("goal." + goal.rawValue)
    }

    private func description(_ goal: PlayGoal) -> String {
        switch goal {
        case .story: return ui("Choose an open mission that keeps options available and unlocks more activities.")
        case .chapter: return ui("Prioritize timed jobs, their prerequisites and side quests you can do now.")
        case .completion: return ui("Finish nearly complete categories, earn credit twice and keep working towards 100%.")
        }
    }
}
