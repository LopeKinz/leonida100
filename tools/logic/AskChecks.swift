import Foundation

func testAsk(_ data: GameData, german de: GameData) {
    print("questions about this playthrough")
    let lab = data.missions[4]
    var player = Playthrough(data: data, profile: Profile(name: "Ask"))
        .projectedPosition(data.path(to: lab), starting: lab).profile
    func ask(_ text: String, in source: GameData = de) -> [AskFact] {
        AskFacts(play: Playthrough(data: source, profile: player)).facts(topic: nil, question: text)
    }

    var parallel = Profile(name: "Compare")
    parallel.currentChapter = 1
    parallel.checked = Set(data.missions.prefix(2).map(\.id))
    for (language, prompt) in [(data, "Which mission unlocks the most?"), (de, "Welche Mission schaltet am meisten frei?")] {
        let p = Playthrough(data: language, profile: parallel)
        let facts = AskFacts(play: p), options = p.missionOptions
        let rows = facts.facts(topic: nil, question: prompt)
        check(options.count == 4 && rows.map(\.id) == options.map(\.id)
              && zip(rows, options).allSatisfy { row, option in
                  row.title == option.mission.name && row.route == .mission(option.id)
                      && row.detail.contains(ui("Closes %lld · Opens %lld", option.lost, option.opens))
                      && option.examples.allSatisfy { row.detail.contains($0) }
              }, "compare available missions by open deadlines, then by actual unlocks")
        check(facts.suggestions.contains { $0.topic == .compareMissions }
              && facts.facts(topic: .compareMissions, question: "").map(\.id) == rows.map(\.id)
              && facts.facts(topic: nil, question: "Which mission should I do first?").map(\.id) == rows.map(\.id)
              && facts.facts(topic: nil, question: "Welche Mission zuerst?").map(\.id) == rows.map(\.id),
              "both languages and the comparison shortcut use the same order")
    }
    check(!AskFacts(play: Playthrough(data: de, profile: player)).suggestions.contains { $0.topic == .compareMissions }
          && !AskFacts(play: Playthrough(data: data, profile: Profile(name: "Start"))).suggestions.contains { $0.topic == .compareMissions },
          "the comparison shortcut stays out of an active guide and the prologue")

    player.counts["flamingos"] = 86
    let count = ask("Wie viele Flamingos fehlen mir für 100 %?").first
    check(count?.route == .category("flamingos") && count?.detail.contains(ui("%@ to go", 14)) == true &&
          count?.detail.contains(ui("You can still skip up to %lld for 100%%.", 25)) == true,
          "the category answer uses the player's counter and the actual spare allowance")
    player.counts["stunts"] = 240
    let stunts = ask("How many stunts do I need for 100%?", in: data)
    let medal = ask("Wie viele Stunts fehlen mir für die Trophäe?")
    check(stunts.map(\.id) == ["stunts", "t-cunning-stunts"] && medal.map(\.id) == stunts.reversed().map(\.id)
          && stunts.first?.detail.contains(ui("%@ to go", 60)) == true && medal.first?.detail.contains(ui("%@ to go", 10)) == true,
          "one save has different remaining targets for the trophy and the checklist")
    player.checked.insert("t-cunning-stunts")
    check(ask("Cunning Stunts").first?.detail.hasPrefix(ui("Earned.")) == true,
          "a manually earned trophy never claims that more work is needed")
    let races = data.items(in: "drones")
    let wins = races.filter { $0.group == races.first?.group }.prefix(2)
    player.checked.formUnion(wins.map(\.id))
    player.counts["drones"] = wins.count
    check(ask("How many drone races left for Top Fun?", in: data).first?.detail.contains(ui("%@ to go", 13)) == true,
          "two drone wins at one venue leave thirteen other venues")

    let later = data.missions[53]
    let required = data.path(to: later).filter { $0.id != later.id && !player.checked.contains($0.id) }
    let answer = ask("What do I need to unlock Mission 54?", in: data)
    check(answer.first?.route == .mission(later.id) && answer.count > 1 && answer.dropFirst().allSatisfy { fact in
        required.contains { $0.id == fact.id && Playthrough(data: data, profile: player).isReady($0) }
    }, "a locked mission links only to prerequisites that can be started now")
    check(ask("Steal Vehicles for Moses").first?.route == .item("optional-steal-vehicles-for-moses") &&
          ask("Spin on This trophy").first?.title == ui("Hidden trophy"),
          "specific job names and trophy requests resolve title overlaps without exposing a hidden trophy")

    let guide = MissionGuide(Playthrough(data: data, profile: player))!
    let doors = guide.linked.compactMap(\.point.id)
    player.checked.insert(doors[0])
    let next = ask("What should I do next?", in: data).first
    check(next?.detail.contains("7700") == true && next?.detail.contains("0420") == false &&
          ask("Welchen Code brauche ich jetzt?").first?.markerID == doors[1], "the guide advances to the second lab door")
    let nearby = ask("Was ist in der Nähe meiner aktuellen Mission?")
    let pins = nearby.compactMap(\.markerID)
    let around = Set(guide.nearby.flatMap(\.markers).compactMap(\.point.id))
    check(nearby.first?.route == .missionGuide && !pins.isEmpty && Set(pins).isSubset(of: around)
          && Set(pins).isDisjoint(with: doors), "optional nearby places stay separate from the mission pins")
    let first = pins.first!
    let shop = data.item("optional-get-shirley-s-rum")!.guidePoints!.first!
    let shirley = ask("Get Shirley's Rum trivia", in: data).first { $0.markerID == shop }
    check(shirley?.mapFocus == .guide([shop], selected: shop)
          && ask("Welchen Code brauche ich jetzt?").first?.mapFocus == .guide([doors[1]], selected: doors[1])
          && nearby.first(where: { $0.markerID == first })?.mapFocus == .stops([first], selected: first),
          "Ask keeps Shirley's shop and mission codes in the guide, leaving nearby discoveries in free roam")
    player.checked.insert(data.entry(ofMarker: first)?.id ?? first)
    check(!ask("What is still open near my mission start?", in: data).contains { $0.markerID == first },
          "the list around the current start drops a find as soon as it is checked")
}
