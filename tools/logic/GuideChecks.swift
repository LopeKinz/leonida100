import Foundation

/// Explore each set of completed missions once, even when many orders lead to the same save.
/// A choice in chapter 3 can affect later chapters, so carry both endings forward.
func testGuidePaths(_ en: GameData, german de: GameData) {
    func validGuide(_ profile: Profile, id: String) -> Bool {
        var active = profile
        active.activeMissionID = id
        let a = Playthrough(data: en, profile: active), b = Playthrough(data: de, profile: active)
        guard case .guide = a.nextStep, case .guide = b.nextStep,
              let first = MissionGuide(a), let second = MissionGuide(b),
              !first.facts.isEmpty, first.facts.count == second.facts.count,
              first.linked.compactMap(\.point.id) == second.linked.compactMap(\.point.id),
              a.nextDestination == b.nextDestination else { return false }
        let linked = Set(first.linked.compactMap(\.point.id))
        if let mission = a.activeMission {
            let parent = a.activeStage?.usesMissionStart == false ? [] : mission.guidePoints ?? []
            if linked != Set(parent + (a.activeStage?.part?.guidePoints ?? [])) { return false }
        }
        return [first, second].allSatisfy { guide in
            guide.nearby.flatMap(\.markers).allSatisfy { !linked.contains($0.point.id ?? "") }
        }
    }

    var jobs = Set<String>(), player = Profile(name: "Side quests")
    let optional = en.items(in: "optional")
    for index in 0...en.missions.count {
        if index > 0 { player.checked.insert(en.missions[index - 1].id) }
        player.currentChapter = en.missions[min(en.missions.count - 1, index)].chapter
        // Take the balcony invitation while it is open. The skipped branches are tested separately.
        if index == 61 { player.checked.insert("miss-pool-day") }
        // A completed side job may immediately unlock another job without advancing the story.
        while true {
            let a = Playthrough(data: en, profile: player), b = Playthrough(data: de, profile: player)
            let ready = optional.filter(a.isAvailable)
            guard ready.map(\.id) == de.items(in: "optional").filter(b.isAvailable).map(\.id) else {
                return check(false, "language changed the open side quests after mission \(index)")
            }
            if ready.isEmpty { break }
            for item in ready {
                guard jobs.insert(item.id).inserted, validGuide(player, id: item.id) else {
                    return check(false, "side quest guide \(item.id) after mission \(index)")
                }
                player.checked.insert(item.id)
            }
        }
    }
    check(jobs == Set(optional.map(\.id)), "all \(jobs.count) side quest guides have matching pins and destinations in DE and EN")

    guard CommandLine.arguments.contains("--all-paths") else { return }
    var completed: Set<Set<String>> = [[]], tested = Set<String>(), states = 0, edges = 0
    for chapter in Set(en.missions.map(\.chapter)).sorted() {
        var visited = completed, pending = Array(completed)
        completed = []
        while let done = pending.popLast() {
            states += 1
            var profile = Profile(name: "Branch")
            profile.currentChapter = chapter
            profile.checked = done
            profile.counts["story"] = done.count
            let a = Playthrough(data: en, profile: profile), b = Playthrough(data: de, profile: profile)
            guard a.overall == b.overall, a.canRoam == b.canRoam, a.isChapterDone(chapter) == b.isChapterDone(chapter) else {
                return check(false, "inconsistent chapter \(chapter) for \(done.sorted())")
            }
            if a.isChapterDone(chapter) {
                completed.insert(done)
                continue
            }
            let options = a.nextMissions
            guard !options.isEmpty, options.map(\.id) == b.nextMissions.map(\.id),
                  a.deadlines.map(\.id) == b.deadlines.map(\.id),
                  let id = safeAction(a), id == safeAction(b), a.nextDestination == b.nextDestination else {
                return check(false, "inconsistent or missing recommendation in chapter \(chapter) for \(done.sorted())")
            }
            for mission in options {
                if tested.insert(mission.id).inserted && !validGuide(profile, id: mission.id) {
                    return check(false, "story guide \(mission.id)")
                }
                edges += 1
                let next = done.union([mission.id])
                if visited.insert(next).inserted { pending.append(next) }
            }
        }
    }
    check(tested == Set(en.missions.map(\.id)), "all \(tested.count) story guides open in both languages")
    check(completed.map(\.count).sorted() == [90, 91], "both paths to the finale work in DE and EN across \(states) states and \(edges) transitions")
}

/// A playable task that expires on mission start comes first. Pickups inside a mission do not.
private func safeAction(_ play: Playthrough) -> String? {
    switch play.nextStep {
    case .story(let option):
        guard play.nextMissions.contains(where: { $0.id == option.id }) else { return nil }
        let open = Set(play.deadlines.map(\.id))
        if play.canRoam && play.lost(byStarting: option.mission).contains(where: { !$0.isDuringMission && open.contains($0.id) }) { return nil }
        return option.id
    case .before(let warning, let gate):
        guard play.canRoam, !warning.isDuringMission, play.outcome(warning) == .open,
              play.nextMissions.contains(where: { $0.id == gate.id }),
              play.lost(byStarting: gate).contains(where: { $0.id == warning.id }) else { return nil }
        if case .quest(let job) = warning, !play.isAvailable(job) { return nil }
        return warning.id
    default: return nil
    }
}
