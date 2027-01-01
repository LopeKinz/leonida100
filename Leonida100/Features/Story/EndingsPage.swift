import SwiftUI

/// How the story can end. Closed until you ask for it once.
struct EndingsPage: View {
    let data: GameData
    @AppStorage("showsEndings") private var isRevealed = false

    var body: some View {
        if isRevealed {
            BestEndingPlan(data: data)
            allEndings
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("This page gives away the ending").headingFont().foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                Text("It lists every ending, who survives and what the best one needs. Some of that has to be ready before the final missions.")
                    .font(.body)
                    .foregroundStyle(.inkSecondary)
                Button("Show the endings", systemImage: "eye.fill") { withAnimation(.snappy(duration: 0.3)) { isRevealed = true } }
                    .buttonStyle(.primary)
                    .padding(.top, 12)
            }
            .padding(.horizontal, Space.margin)
            .padding(.top, Space.section)
        }
    }

    @ViewBuilder private var allEndings: some View {
        let choices = data.choices
        // The data keeps its remark on how many endings there are in the same list.
        let remarks = choices.endings.filter { $0.name.hasPrefix(ui("How many")) }
        let endings = choices.endings.filter { !$0.name.hasPrefix(ui("How many")) }
        SectionHeader(ui("All endings"), detail: "\(endings.count)").padding(.top, Space.section)
        ForEach(endings) { EndingRow(ending: $0) }
        PageSection(ui("Good to know")) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(distinct([choices.endingsNote] + remarks.map(\.requirements) + endings.prefix(1).map(\.trophies)), id: \.self) {
                    Text($0).font(.callout).foregroundStyle(.inkSecondary)
                }
                SourceFooter(sources: distinct(choices.bestEnding.sources + choices.endings.flatMap(\.sources)))
            }
            .padding(.horizontal, Space.margin)
        }
    }
}

/// Everything the best ending needs, in the order you need it. The ticks belong to the playthrough.
private struct BestEndingPlan: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress

    private struct Step: Identifiable {
        let id: String
        let text: String
    }

    var body: some View {
        let best = data.choices.bestEnding
        let savings = best.savings.formatted(.number.locale(AppLanguage.current.locale))
        let before = [Step(id: "best-ending-jason", text: best.jason), Step(id: "best-ending-lucia", text: best.lucia),
                      Step(id: "best-ending-relationship", text: best.relationship),
                      Step(id: "best-ending-savings", text: ui("Pay $%@ into Family Savings.", savings))]
        let after = [Step(id: "best-ending-mendez", text: best.mendez), Step(id: "best-ending-bridge", text: best.bridge)]
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(ui("The best ending"), detail: ui("%lld of %lld", (before + after).filter(isDone).count, before.count + after.count)).padding(.bottom, 10)
            ForEach(before) { stop($0, above: road(to: $0, in: before) ?? .none) }
            RoadStop(above: before.last.map(isDone) == true ? .lit : .open, below: .open) {
                HazardGate()
            } content: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Point of no return").headingFont(20)
                    Text(best.deadline).font(.subheadline)
                }
                .foregroundStyle(.caution)
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
            ForEach(after) { stop($0, above: road(to: $0, in: after) ?? .open, isLast: $0.id == after.last?.id) }
            TipLine(text: best.note).padding(.horizontal, Space.margin).padding(.top, 16)
        }
        .padding(.top, Space.section)
    }

    private func isDone(_ step: Step) -> Bool { progress.active.checked.contains(step.id) }

    /// Lit once the step before is done; nil for the first one.
    private func road(to step: Step, in steps: [Step]) -> RoadPiece? {
        guard let i = steps.firstIndex(where: { $0.id == step.id }), i > 0 else { return nil }
        return isDone(steps[i - 1]) ? .lit : .open
    }

    private func stop(_ step: Step, above: RoadPiece, isLast: Bool = false) -> some View {
        let isDone = isDone(step)
        return RoadStop(above: above, below: isLast ? .none : isDone ? .lit : .open) {
            TickButton(isOn: isDone, label: step.text, ring: .road, size: 30, onRoad: true) { toggle(step) }
        } content: {
            Text(step.text)
                .font(.body.weight(.semibold))
                .foregroundStyle(isDone ? .inkTertiary : .ink)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { toggle(step) }
                .accessibilityHidden(true)
        }
    }

    private func toggle(_ step: Step) {
        withAnimation(.snappy(duration: 0.35)) {
            progress.undoable(isDone(step) ? ui("Step is open again") : ui("Step done")) { progress.toggle(step.id) }
        }
    }
}

private struct EndingRow: View {
    let ending: Ending

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(ending.name).headingFont(22).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            if let outcome = ending.outcome { Text(outcome).font(.body).foregroundStyle(.ink) }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "key.fill").foregroundStyle(.road).accessibilityLabel("How to get it")
                Text(ending.requirements).foregroundStyle(.inkSecondary)
            }
            .font(.callout)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 16)
        .padding(.horizontal, Space.margin)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin) }
    }
}
