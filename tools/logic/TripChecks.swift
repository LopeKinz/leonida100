import Foundation

@MainActor func checkTripDestination(_ data: GameData, _ check: (Bool, String) -> Void) {
    let pins = [CGPoint(x: 2, y: 0), CGPoint(x: -1, y: 0)]
    let end = CGPoint(x: -5, y: 0)
    check(ChapterPlan.visitOrder(from: .zero, points: pins, deadlines: [1, 1], destination: end) == [0, 1]
        && ChapterPlan.visitOrder(from: .zero, points: pins, deadlines: [2, 1], destination: end) == [1, 0],
        "the final mission leg changes the shortest route without overriding earlier deadlines")

    var profile = Profile(name: "Trip")
    profile.currentChapter = 1
    profile.checked = Set(data.missions.prefix(16).map(\.id))
    var play: Playthrough { Playthrough(data: data, profile: profile) }
    let mission = data.missions[16]
    let plan = ChapterPlan(play: play, radius: 750, limit: 3, missionID: mission.id)
    guard let start = plan.start?.point, let finish = plan.destination?.location?.point else {
        check(false, "Swamped is a reachable trip destination"); return
    }
    let route = [start] + plan.stops.map(\.marker.position) + [finish]
    let length = zip(route, route.dropFirst()).reduce(0.0) { $0 + StoryRoute.distance($1.0, $1.1) } * MapDistance.metres
    let extra = length - StoryRoute.distance(start, finish) * MapDistance.metres
    check(plan.stops.count == 3 && plan.stops.first?.item?.id == "optional-ring-the-bell"
        && abs(plan.distance - length) < 0.001 && extra <= 750.001 && abs((plan.detour ?? -1) - extra) < 0.001,
        "the whole three-stop detour fits the budget and Cal's invitation comes before Swamped")
    check(ChapterPlan(play: play, missionID: data.missions[34].id).destination == nil,
          "unreached story missions cannot be selected as destinations")

    // Both safes individually cost under 750 m. Visiting both adds about 946 m.
    profile.savedPlaces = ["map-native_keypad_safes-native_safe_6d32d4eae793e96c",
                           "map-native_keypad_safes-native_safe_8f77cd353b29d11a"]
    let short = ChapterPlan(play: play, focus: .saved, radius: 750, missionID: mission.id)
    let long = ChapterPlan(play: play, focus: .saved, radius: 2_000, missionID: mission.id)
    check(short.stops.count == 1 && long.stops.count == 2 && (long.detour ?? 0) > 750,
          "the detour budget is shared across stops rather than renewed at each safe")

    let venue = data.markers(of: data.items(in: "shooting")[0])[0]
    let id = venue.point.id!
    let album = data.items(in: "cards")[0]
    let card = data.points[album.layers![0]]![0].id!
    profile.savedPlaces = [id, card, data.missable("miss-donnie-revolver")!.missionPickup!]
    let saved = ChapterPlan(play: play, focus: .saved, radius: 40_000, missionID: mission.id)
    guard let target = saved.goals[id] else { check(false, "shared venue has a specific goal"); return }
    check(saved.stops.map(\.id) == [id] && saved.stops.first?.item?.id == target,
          "a saved venue has one planned challenge while locked cards and mission pickups stay off free-roam trips")
    profile.tripIDs = [id]
    profile.tripGoals = saved.goals
    profile.tripMissionID = mission.id
    check(ChapterTrip(play: play).matches([id], missionID: mission.id, goals: saved.goals)
        && !ChapterTrip(play: play).matches([id], missionID: nil, goals: saved.goals),
        "identical stops with a different destination require a separate start")
    profile.checked.insert(target)
    let finished = ChapterTrip(play: play)
    check(finished.remaining.isEmpty && finished.destination?.id == mission.id && !play.isFound(venue.point),
          "checking the planned challenge leads to the mission without ticking the rest of the venue")
    profile.tripGoals = [:]
    check(ChapterTrip(play: play).remaining == [id], "an older venue trip retains its original completion rule")
    profile.currentChapter = 3
    profile.tripIDs = [card]
    check(ChapterTrip(play: play).remaining == [card] && ChapterTrip(play: play).destination == nil,
          "the card is now available and a stale destination is ignored")
    profile.checked.insert(album.id)
    check(ChapterTrip(play: play).remaining.isEmpty, "a completed album removes its outstanding trip stops")

    guard CommandLine.arguments.contains("--all-paths") else { return }
    profile = Profile(name: "Mission destinations")
    var tested = 0
    for m in data.missions {
        profile.currentChapter = m.chapter
        profile.checked.insert(m.id)
        guard play.canRoam else { continue }
        for destination in play.nextMissions where destination.location != nil {
            let plan = ChapterPlan(play: play, radius: 750, limit: 12, missionID: destination.id)
            if play.stage(for: destination.id)?.usesMissionStart == false {
                guard plan.destination == nil && !plan.destinations.contains(where: { $0.id == destination.id }) else {
                    return check(false, "trip points to a later part of mission \(destination.number)")
                }
                continue
            }
            var snapshot = profile
            snapshot.tripIDs = plan.stops.map(\.id)
            snapshot.tripGoals = plan.goals
            snapshot.tripMissionID = destination.id
            let replay = ChapterTrip(play: Playthrough(data: data, profile: snapshot))
            guard plan.start != nil, plan.destination?.id == destination.id,
                  let extra = plan.detour, extra <= 750.0001, replay.remaining == snapshot.tripIDs,
                  Set(snapshot.tripIDs).count == snapshot.tripIDs.count, snapshot.tripIDs.count <= 12,
                  plan.stops.allSatisfy({ data.missionPickup(at: $0.id) == nil && data.hintByPin[$0.id] == nil }) else {
                check(false, "invalid trip from mission \(m.number) to \(destination.number)")
                return
            }
            tested += 1
        }
    }
    check(tested > 0, "\(tested) mission routes keep their detour budget and all selected stops after saving")
}
