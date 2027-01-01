import SwiftUI

/// Tip and warning in the open, the rest of the guide folded away until it is wanted.
struct CategoryGuide: View {
    let data: GameData
    let category: ChecklistCategory
    @Environment(ProgressStore.self) private var progress

    private var isLocked: Bool { (category.unlockChapter ?? 0) > progress.currentChapter }

    private var facts: [(title: String, text: String)] {
        let all: [(String, String?)] = [(ui("Start"), category.trigger), (ui("Unlock"), isLocked ? nil : category.unlockNote), (ui("Bring"), category.tools),
                                        (ui("Where the game counts it"), category.tracking), (ui("Good to know"), category.notes)]
        return all.compactMap { title, text in text.flatMap { $0.isEmpty ? nil : (title, $0) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isLocked { line(category.unlockNote, symbol: "lock.fill", meaning: ui("Not open yet")) }
            if !category.tip.isEmpty { TipLine(text: category.tip) }
            if let warning = category.beforeContinuing { line(warning, symbol: "exclamationmark.triangle.fill", meaning: ui("Before you continue the story")) }
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, 24)
        if category.howItWorks != nil || !facts.isEmpty {
            PageSection(ui("How it works")) {
                VStack(alignment: .leading, spacing: 8) {
                    if let text = category.howItWorks { Text(text).foregroundStyle(.ink) }
                    if !facts.isEmpty { details }
                }
                .font(.callout)
                .padding(.horizontal, Space.margin)
            }
        }
    }

    /// Built like a TipLine.
    private func line(_ text: String, symbol: String, meaning: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.caution).accessibilityLabel(meaning)
            Text(text).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private var details: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(facts, id: \.title) { fact in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fact.title).font(.subheadline).foregroundStyle(.inkTertiary)
                        Text(fact.text).foregroundStyle(.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
        } label: {
            Text("Start, unlock and tools").font(.callout.weight(.semibold)).foregroundStyle(.ink).frame(minHeight: 44)
        }
        .tint(.inkSecondary)
    }
}

/// Who buys what this category counts, and where it comes from.
struct CategoryFences: View {
    let data: GameData
    let category: ChecklistCategory

    private var fences: [Fence] {
        let goods = ["fence-narc": "narcotics", "fence-jewel": "jewelry", "fence-bills": "marked bills", "fence-veh": "vehicle"]
        guard let word = goods[category.id] else { return data.checklist.fences }
        return data.checklist.fences.filter { "\($0.title) \($0.tip)".localizedCaseInsensitiveContains(word) }
    }

    var body: some View {
        PageSection(ui("Buyers and sources")) {
            VStack(alignment: .leading, spacing: 0) {
                Text(data.checklist.fencingHowItWorks).font(.callout).foregroundStyle(.ink).padding(.bottom, 6)
                ForEach(fences) { row($0) }
            }
            .padding(.horizontal, Space.margin)
        }
    }

    private func row(_ fence: Fence) -> some View {
        let place = [fence.location.map { data.text($0) }, fence.region].compactMap { $0 }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 3) {
            Text(data.text(fence.title)).font(.body.weight(.semibold)).foregroundStyle(.ink)
            if !place.isEmpty { Text(place).placeFont().foregroundStyle(.inkSecondary) }
            Text(data.text(fence.tip)).font(.subheadline).foregroundStyle(.inkSecondary)
            if let chapter = data.chapter(fence.chapter) { Text("From \(chapter.shortLabel)").font(.subheadline).foregroundStyle(.inkTertiary) }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityElement(children: .combine)
    }
}
