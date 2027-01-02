import SwiftUI

/// One checklist entry in a list: tick, name, place. Tapping the text opens it.
struct EntryRow: View {
    let data: GameData
    let item: Item
    /// Second line; nil = the place.
    var detail: String?
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    private var amount: Text? { (item.amount ?? 1) > 1 ? Text("counts \(item.amount ?? 1)").font(.footnote) : nil }

    var body: some View {
        let play = progress.play(data), outcome = play.outcome(item), isDone = outcome == .done, line = detail ?? item.region
        let isFind = data.category(ofItem: item.id)?.isCollected == true
        HStack(spacing: 6) {
            TickButton(isOn: isDone, isMissed: outcome == .missed, label: item.title) { progress.press(item, data: data) }
            Button { router.open(.item(item.id)) } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.body.weight(.semibold)).foregroundStyle(outcome == .open ? .ink : .inkTertiary)
                        if let line, !line.isEmpty {
                            if detail == nil { Text(line).placeFont(.callout).foregroundStyle(.inkSecondary) } else { Text(line).font(.subheadline).foregroundStyle(.inkSecondary) }
                        }
                        if typeSize.isAccessibilitySize { amount.foregroundStyle(.inkTertiary) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if !typeSize.isAccessibilitySize { amount.foregroundStyle(.inkTertiary) }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track)
                }
                .padding(.vertical, 7)
                .frame(minHeight: 60)
            }
            .buttonStyle(.row)
        }
        .padding(.leading, Space.margin - 8)
        .padding(.trailing, Space.margin)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin + 42) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.title, line, (item.amount ?? 1) > 1 ? ui("counts %lld", item.amount ?? 1) : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(outcome == .missed || !isFind ? outcome.spoken : isDone ? ui("Found") : ui("Not found"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.open(.item(item.id)) }
        .accessibilityAction(named: outcome.next(isClosed: play.isClosed(item), word: isFind ? ui("found") : ui("done"))) { progress.press(item, data: data) }
    }
}

/// One checklist category with its counter and bar. Tapping opens it.
struct CategoryRow: View {
    let data: GameData
    let category: ChecklistCategory
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Large text, and dollar amounts sooner, leave no room for the name on the same line.
        let isStacked = typeSize > (category.isMoney ? .large : .xxxLarge)
        let line = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        let play = progress.play(data)
        let value = play.count(category), isDone = play.isComplete(category)
        let status = category.status(value, isComplete: isDone)
        Button { router.open(.category(category.id)) } label: {
            HStack(alignment: .top, spacing: 14) {
                SymbolDisc(category, data: data)
                VStack(alignment: .leading, spacing: 6) {
                    line {
                        Text(category.name).font(.body.weight(.semibold)).foregroundStyle(.ink).multilineTextAlignment(.leading)
                        if !isStacked { Spacer(minLength: 0) }
                        CountLabel(value: category.amountText(value), needed: category.amountText(category.required), isDone: isDone)
                            .minimumScaleFactor(0.7)
                            .layoutPriority(1)
                    }
                    CountBar(value: isDone ? max(value, category.required) : value, needed: category.required, total: category.total)
                    Text(status).font(.subheadline).multilineTextAlignment(.leading).foregroundStyle(isDone ? Color.go : category.spare == 0 && category.id != "story" ? .caution : .inkTertiary)
                }
            }
            .padding(.vertical, 13)
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin + 58) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(category.name)
        .accessibilityValue("\(category.amountText(value)) of \(category.amountText(category.required)), \(status)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.open(.category(category.id)) }
    }
}

extension ChecklistCategory {
    /// What the number means right now.
    func status(_ value: Int, isComplete: Bool) -> String {
        if id == "story" { return isComplete ? ui("Story done") : ui("Finish the story for full credit") }
        if isComplete { return ui("Complete") }
        if let spare, !isMoney { return spare == 0 ? ui("Every one is needed") : ui("%lld spare", spare) }
        return ui("%@ to go", amountText(required - value))
    }
}

/// A deadline as a stop on the road: ticking it drives the light on.
struct DeadlineStop: View {
    let data: GameData
    let deadline: Playthrough.Deadline
    let above: RoadPiece
    let below: RoadPiece
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    private var detail: String? {
        switch deadline {
        case .missable(let m): return m.consequence
        case .quest(let q): return q.timing ?? data.missable(quest: q.id)?.consequence ?? data.mission(q.availableUntil).map { ui("Side quest. Gone once “%@” starts.", $0.name) }
        }
    }

    private var trophy: String? {
        switch deadline {
        case .missable(let m): return m.trophyRisk
        case .quest(let q): return data.missable(quest: q.id)?.trophyRisk
        }
    }

    private func press() { progress.press(deadline, data: data) }
    private func miss() { progress.miss(deadline, data: data) }

    var body: some View {
        let play = progress.play(data), outcome = play.outcome(deadline), isOpen = outcome == .open
        RoadStop(above: above, below: below) {
            OutcomeButton(outcome: outcome, press: press, miss: miss) {
                TickFace(isOn: outcome == .done, isMissed: outcome == .missed, ring: .caution, size: 30, onRoad: true)
            }
        } content: {
            Button { router.open(deadline.route) } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(deadline.title).font(.body.weight(.semibold)).foregroundStyle(isOpen ? .ink : .inkTertiary)
                        if let note = deadline.sourceNote, isOpen {
                            Text(note).font(.subheadline.weight(.semibold)).foregroundStyle(.caution)
                        }
                        if let detail, isOpen { Text(detail).font(.subheadline).foregroundStyle(.inkSecondary) }
                        if outcome == .missed { Text("Missed").font(.subheadline).foregroundStyle(.inkTertiary) }
                        if trophy != nil, isOpen { CautionTag(text: ui("Trophy at risk"), symbol: "trophy.fill").padding(.top, 3) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track)
                }
                .padding(.vertical, 12)
                .frame(minHeight: 60)
            }
            .buttonStyle(.row)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([deadline.title, isOpen ? deadline.sourceNote : nil, isOpen ? detail : nil,
                             trophy != nil && isOpen ? ui("Trophy at risk") : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(outcome.spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.open(deadline.route) }
        .accessibilityActions {
            Button(outcome.next(isClosed: play.isClosed(deadline)), action: press)
            if isOpen { Button("Mark as missed", action: miss) }
        }
    }
}
