import Foundation

func testProgressGoals(_ data: GameData, german de: GameData) {
    var profile = Profile(name: "Progress")
    func list(_ id: String, in source: GameData = data) -> CategoryLister {
        CategoryLister(play: Playthrough(data: source, profile: profile), category: source.category(id)!)
    }
    func after(_ number: Int) {
        profile.currentChapter = data.missions[number - 1].chapter
        profile.checked = Set(data.missions.prefix(number).map(\.id))
    }

    check(data.checklist.categories.filter { list($0.id).canAdvance }.map(\.id) == ["story"],
          "fastest progress starts with Story in the prologue")
    after(22)
    check(!list("flamingos").canAdvance && list("flamingos").candidates.isEmpty,
          "the forced story sequence does not recommend a detour")
    after(26)
    let shops = list("stickups").fastest(from: nil)
    check(shops.map(\.entries.count) == [33, 17] && shops[1].entries.allSatisfy { data.item($0.id)?.requiresDiscovery == true },
          "the store list separates confirmed places and locations to check")
    profile.counts["stickups"] = 49
    check(list("stickups").fastest(from: nil).flatMap(\.entries).count == 1, "manual totals limit suggestions")
    after(47)
    let unlock = Route.mission(data.missions[47].id)
    let option = Playthrough(data: de, profile: profile).missionOptions.first { $0.mission.number == 48 }
    check(option?.examples.contains(de.category("fence-bills")!.name) == true && (option?.opens ?? 0) > 1,
          "the upcoming unlock preview includes categories that have only a counter")
    check(list("payday").blocker?.route == unlock && list("fence-bills", in: de).blocker?.route == unlock,
          "the linked job and cash counters require Credit Check in Chapter 3")
    after(48)
    check(list("payday", in: de).canAdvance && list("fence-bills").canAdvance, "the story tick unlocks both counters")
    after(82)
    let step = "optional-that-s-where-the-money-is"
    profile.checked.formUnion(data.items(in: "bankjobs").map(\.id))
    profile.counts["bankjobs"] = 14
    check(list("vaults", in: de).blocker?.route == .item(step) && list("bankjobs").blocker?.route == .category("vaults"),
          "the last bank jobs link to the missing prerequisite via the vault list")
    profile.checked.insert(step)
    check(list("vaults").canAdvance && list("bankjobs", in: de).canAdvance, "a side quest makes both lists actionable again")
}
