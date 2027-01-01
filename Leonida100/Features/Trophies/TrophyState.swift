import SwiftUI

/// Everything the trophy screens show about one trophy in the active playthrough.
struct TrophyState: Identifiable {
    enum Risk { case open, passed }

    let trophy: Trophy
    /// Why it is earned without a tick by hand.
    let reason: String?
    let isEarned: Bool
    /// Its name or description would give away a later chapter.
    let isSpoiler: Bool
    let goal: TrophyGoal?
    /// Something it needs can still be lost, or that deadline is already behind the player.
    let risk: Risk?
    /// Chapter from which it can be earned; nil = any time.
    let chapter: Int?

    var id: String { trophy.id }
    var grade: Grade { Grade(trophy.grade) }
    /// Nothing the app can follow leads to it, so the player ticks it.
    var needsTick: Bool { trophy.autoEarn == nil && reason == nil && !isSpoiler }
    var earnedText: String? { isEarned ? reason ?? ui("Marked by you") : nil }
}

/// The number that has to be reached for a trophy.
struct TrophyGoal {
    /// nil = counts across the whole playthrough.
    let category: ChecklistCategory?
    let name: String
    let value: Int
    let target: Int
    /// "8 of 42 gold medals"
    let line: String
    var unit = ""

    func text(_ number: Int) -> String { category?.amountText(number) ?? "\(number)\(unit)" }
    var fraction: Double { Double(value) / Double(max(target, 1)) }
}

extension Playthrough {
    func state(of trophy: Trophy) -> TrophyState {
        let reason = autoReason(trophy), goal = trophyGoal(of: trophy), isEarned = reason != nil || isDone(trophy.id)
        let linked = missables(for: trophy), open = linked.filter { !isDone($0) }
        var risk: TrophyState.Risk?
        if !isEarned {
            if open.contains(where: { isGone($0) }) {
                risk = .passed
            } else if !open.isEmpty || (linked.isEmpty && (trophy.missable == true || trophy.missableReason != nil)) {
                risk = .open
            }
        }
        // What this chapter takes away belongs to this chapter.
        let isDue = risk == .open && open.contains { $0.chapter == chapter }
        return TrophyState(trophy: trophy, reason: reason, isEarned: isEarned,
                           isSpoiler: !isEarned && trophy.hidden && (trophy.chapter ?? 0) > chapter,
                           goal: goal, risk: risk, chapter: isDue ? chapter : trophy.chapter ?? goal?.category?.unlockChapter)
    }

    /// What can be lost and takes this trophy with it.
    func missables(for trophy: Trophy) -> [Missable] { data.missables.filter { $0.trophyRisk == trophy.name } }

    private func trophyGoal(of trophy: Trophy) -> TrophyGoal? {
        if let goal = counterGoal(of: trophy) {
            let value = min(goal.value, goal.target)  // the checklist may need more than the trophy
            return TrophyGoal(category: goal.category, name: goal.category.name, value: value, target: goal.target,
                              line: ui("%@ of %@ %@", goal.category.amountText(value), goal.category.amountText(goal.target), goal.category.countedNoun))
        }
        switch trophy.autoEarn?.rule {
        case "platinum":
            let others = data.trophies.trophies.filter { $0.autoEarn?.rule != "platinum" }, earned = others.filter(isEarned).count
            return TrophyGoal(category: nil, name: ui("Other trophies"), value: earned, target: others.count, line: ui("%lld of %lld other trophies", earned, others.count))
        case "100%":
            let percent = isFinished ? 100 : min(99, Int(overall * 100 + 1e-9))
            return TrophyGoal(category: nil, name: ui("100% completion"), value: percent, target: 100, line: ui("%lld%% of the checklist done", percent), unit: "%")
        default:
            return nil
        }
    }
}

private extension ChecklistCategory {
    var countedNoun: String {
        switch id {
        case "shooting": return ui("gold medals")
        case "waink-loc": return ui("locations scanned")
        case "challenges": return "challenges"
        case "drones": return ui("drone trials")
        case "races": return ui("races won")
        case "meditation": return ui("meditation spots")
        case "cards": return ui("card sets")
        case "vaults": return ui("bank vaults")
        case "gangops": return ui("gang operations")
        case "stunts": return "stunts"
        case "vehicles": return ui("vehicles scanned")
        case "fence-bills": return ui("from marked bills")
        default: return ui("in %@", name)
        }
    }
}

struct TrophyMedal: View {
    let state: TrophyState
    var isConcealed = false
    var size: CGFloat = 44

    var body: some View {
        Medal(grade: state.grade, isEarned: state.isEarned, size: size) {
            Image(systemName: isConcealed ? "questionmark" : "trophy.fill").font(.system(size: size * 0.43, weight: .semibold))
        }
    }
}
