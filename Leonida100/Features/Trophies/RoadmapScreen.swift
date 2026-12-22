import SwiftUI

/// The way to the platinum trophy as stops on one road.
struct RoadmapScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        let steps = data.trophies.steps ?? [], play = progress.play(data)
        let platinum = data.trophies.trophies.first { $0.grade == Grade.platinum.rawValue }.map(play.state)
        DetailPage(title: "The way to platinum") {
            VStack(alignment: .leading, spacing: 12) {
                Text("The way to platinum").signFont(48).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                if let goal = platinum?.goal {
                    Text(goal.line).font(.headline).foregroundStyle(.inkSecondary)
                    CountBar(value: goal.value, needed: goal.target)
                }
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, 12)
        } content: {
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    StepStop(number: index + 1, step: step, isFirst: index == 0, isLast: index == steps.count - 1 && platinum == nil)
                }
                if let platinum { PlatinumStop(state: platinum, above: steps.isEmpty ? .none : .open) }
            }
            .padding(.top, 20)
            PageSection("Good to know") {
                Text(data.trophies.notes).font(.body).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true).padding(.horizontal, Space.margin)
            }
        } tools: {
            ReportMenu(name: "The way to platinum", id: "roadmap")
        }
    }
}

private struct StepStop: View {
    let number: Int
    let step: RoadmapStep
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        RoadStop(above: isFirst ? .none : .open, below: isLast ? .none : .open) {
            Text("\(number)")
                .font(.system(size: 20, weight: .black).width(.compressed))
                .foregroundStyle(.inkOnColor)
                .frame(width: 32, height: 32)
                .background(.ink, in: Circle())
                .background(Circle().fill(.well).padding(-4))
                .accessibilityLabel("Step \(number)")
        } content: {
            VStack(alignment: .leading, spacing: 4) {
                Text(step.title).signFont(28).foregroundStyle(.ink)
                if let hours = step.hours { Label(hours, systemImage: "clock.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary) }
                Text(step.text).font(.body).foregroundStyle(.ink).padding(.top, 2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 16)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PlatinumStop: View {
    let state: TrophyState
    let above: RoadPiece
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.open(.trophy(state.id)) } label: {
            RoadStop(above: above, below: .none) {
                TrophyMedal(state: state)
            } content: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(state.trophy.name).signFont(28).foregroundStyle(.ink)
                        Text(state.isEarned ? "Earned" : state.trophy.howToGet).font(.body).foregroundStyle(state.isEarned ? Color.go : .inkSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track).accessibilityHidden(true)
                }
                .padding(.vertical, 16)
            }
        }
        .buttonStyle(.row)
    }
}
