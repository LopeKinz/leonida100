import SwiftUI

/// The number the game counts, corrected by hand where needed, and how it relates to the goal.
struct CategoryCounter: View {
    let category: ChecklistCategory
    let isComplete: Bool
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isTyping = false
    @State private var typed = ""
    @State private var presses = 0

    private var value: Int { progress.active.counts[category.id] ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if category.isMoney {
                number
                HStack(alignment: .bottom, spacing: 12) { goal; Spacer(minLength: 0); amountButton }
                HStack(spacing: 8) { ForEach([-1_000, 1_000, 10_000], id: \.self) { moneyStep($0) } }
            } else if typeSize.isAccessibilitySize {
                number
                goal
                stepper
            } else {
                // Three digits do not leave room for everything on one line.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom, spacing: 12) { number; goal; Spacer(minLength: 0); stepper }
                    VStack(alignment: .leading, spacing: 18) {
                        number
                        HStack(alignment: .bottom, spacing: 12) { goal; Spacer(minLength: 0); stepper }
                    }
                }
            }
            let total = category.total ?? category.required
            if !category.isMoney && total <= 150 {
                CellGrid(value: value, needed: category.required, total: total, doneWord: category.doneWord)
            } else {
                CountBar(value: value, needed: category.required, total: category.total)
            }
        }
        .padding(.horizontal, Space.margin)
        .sensoryFeedback(.selection, trigger: presses)
        .alert("Amount sold", isPresented: $isTyping) {
            TextField("Amount", text: $typed).keyboardType(.numberPad)
            Button("Save", action: saveTyped)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Type the total the game shows.")
        }
    }

    private var number: some View {
        Text(category.amountText(value))
            .signFont(96, weight: .black)
            .foregroundStyle(.go)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .contentTransition(.numericText(value: Double(value)))
            // Digits have no descenders: take the empty part of the line away.
            .padding(.top, -14)
            .padding(.bottom, -18)
            .layoutPriority(1)
            .accessibilityLabel("Count")
            .accessibilityValue(category.amountText(value))
    }

    private var goal: some View {
        VStack(alignment: .leading, spacing: 2) {
            if category.id == "story" {
                Text(ui("of %lld missions tracked", category.required)).font(.headline).foregroundStyle(.ink)
            } else {
                Text("of \(category.amountText(category.required)) needed").font(.headline).foregroundStyle(.ink)
            }
            Text(note).font(.subheadline).foregroundStyle(isComplete ? Color.go : category.spare == 0 && category.id != "story" ? .caution : .inkSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var note: String {
        if !isComplete, let spare = category.spare, let total = category.total, spare > 0 { return ui("%lld of %lld are spare", spare, total) }
        return category.status(value, isComplete: isComplete)
    }

    private func change(by step: Int) {
        presses += 1
        // Undo restores the whole playthrough and would take this step back too.
        if let undo = progress.undo { progress.dismissUndo(undo.id) }
        withAnimation(.snappy(duration: 0.25)) { progress.setCount(value + step, for: category) }
    }

    // MARK: - Controls

    @ViewBuilder private var stepper: some View {
        if category.id == "story" {
            // A number without ticks would leave Now and Story behind.
            Button { router.sheet = .position } label: { pill(ui("Set position")) }.buttonStyle(StepButtonStyle())
        } else {
            HStack(spacing: 0) {
                stepButton(ui("One less"), "minus", -1).disabled(value == 0)
                Rectangle().fill(Color.inkSecondary.opacity(0.25)).frame(width: 1, height: 44)
                stepButton(ui("One more"), "plus", 1).disabled(value >= category.total ?? .max)
            }
            .background(.surface, in: Capsule())
        }
    }

    private func pill(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 44).background(.surface, in: Capsule())
    }

    private func stepButton(_ name: String, _ symbol: String, _ step: Int) -> some View {
        Button { change(by: step) } label: { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 46, height: 44) }
            .buttonStyle(StepButtonStyle())
            .buttonRepeatBehavior(.enabled)
            .accessibilityLabel(name)
            .accessibilityValue("\(value)")
    }

    private func moneyStep(_ step: Int) -> some View {
        Button { change(by: step) } label: {
            Text((step < 0 ? "−" : "+") + category.amountText(abs(step)))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(.surface, in: Capsule())
        }
        .buttonStyle(StepButtonStyle())
        .buttonRepeatBehavior(.enabled)
        .disabled(step < 0 && value == 0)
        .accessibilityLabel((step < 0 ? ui("Take off ") : ui("Add ")) + category.amountText(abs(step)))
        .accessibilityValue(category.amountText(value))
    }

    private var amountButton: some View {
        Button {
            typed = value == 0 ? "" : "\(value)"
            isTyping = true
        } label: {
            pill(ui("Set amount"))
        }
        .buttonStyle(StepButtonStyle())
    }

    private func saveTyped() {
        guard let amount = Int(typed.filter(\.isNumber).prefix(9)), amount != value else { return }
        withAnimation(.snappy(duration: 0.35)) {
            progress.undoable(ui("Set to %@", category.amountText(amount))) { progress.setCount(amount, for: category) }
        }
    }
}

private struct StepButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.ink)
            .contentShape(Rectangle())
            .opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.5 : 1)
    }
}
