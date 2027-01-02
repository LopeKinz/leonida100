import Foundation

func testCodeContext(_ data: GameData, german de: GameData) {
    let clues = ["map-ogm-waink-curiosity-059": ["85584013", "8554013"], "map-ogm-comics-002": ["2341", "1243", "4312"],
                 "map-ogm-random-event-846": ["6943"], "map-native_keypad_safes-native_safe_788faf5042bac3bc": ["6961"],
                 "map-ogm-clothing-pickups-073": ["0521"], "map-ogm-hidden-package-502": ["8651"],
                 "map-ogm-hidden-package-331": ["0212"], "map-ogm-standout-vehicle-006": ["6156"]]
    for language in [data, de] {
        let p = Playthrough(data: language, profile: Profile(name: "Search"))
        let codes = CodeBook(data: language), index = SearchIndex(data: language)
        func search(_ key: String) -> [String] {
            codes.results(scope: .all, query: key, play: p, hideFound: false).map(\.id)
        }
        check(clues.allSatisfy { id, numbers in
            numbers.allSatisfy { key in
                search(key).contains(id) && index.search(key).flatMap(\.hits).contains { $0.markerID == id }
                && AskFacts(play: p).facts(topic: nil, question: key).contains { $0.markerID == id && $0.detail.contains(key) }
            }
        }, "each verified map clue is searchable with all its original digits in Ask, Search and Codes")
        check(!Profile.validCode("85584013") && search("8558401").isEmpty
              && index.search("85584014").isEmpty && AskFacts(play: p).facts(topic: nil, question: "85584014").isEmpty,
              "puzzle answers use exact matching without changing the personal safe format")
    }
    let lab = data.missions[4], doors = lab.guidePoints!
    var player = Playthrough(data: data, profile: Profile(name: "Codes"))
        .projectedPosition(data.path(to: lab), starting: lab).profile
    let book = CodeBook(data: de)
    func rows(_ query: String = "") -> [CodeBook.Row] {
        book.results(scope: .current, query: query, play: Playthrough(data: de, profile: player), hideFound: false)
    }
    let safe = data.points[MapLayerInfo.safes]!.first { $0.codeStatus == "dynamic" && $0.hintCodes == nil }!.id!
    player.tripIDs = [safe, doors[0]]
    player.tripMissionID = lab.id
    player.safeCodes[safe] = "000039"
    check(rows().map(\.id) == doors && rows("Mission 05").map(\.id) == [lab.id] && rows("#5").first?.codes.count == 2,
          "current locks follow the active guide and exact numbered lookups keep the full archive")
    player.checked.insert(doors[0])
    check(rows().map(\.id) == [doors[1]] && rows().first.flatMap { de.marker($0.id)?.point.code } == "7700",
          "checking the first door leaves only the open lock in the code shortcut")
    player.activeMissionID = nil
    player.checked.remove(doors[0])
    check(rows().map(\.id) == [safe] + doors && !rows().contains { $0.searchable.contains("000039") },
          "trip codes include a personal safe and the destination, without duplicate pins or indexing personal digits")
    player.safeCodes = [:]
    check(rows().map(\.id) == doors, "removing the personal code immediately removes an otherwise unknown trip combination")

    let bayside = de.missions[33]
    player = Playthrough(data: de, profile: player).projectedPosition(de.path(to: bayside), starting: bayside).profile
    check(rows().first?.route == .missionGuide && rows().first?.codes.first?.contains("Königin") == true
          && rows("Queen").contains { $0.id == bayside.id } && rows("3101").first?.report != nil,
          "localized device clues open the guide, accept English terms and keep unlocated reports off the map")
    let mall = de.item("optional-mall-rats")!
    player.checked.formUnion(mall.prerequisites)
    player.activeMissionID = mall.id
    check(rows().count == 1 && rows().first.flatMap { de.marker($0.id)?.point.hintCodes } == ["4207"],
          "a mission-specific safe hint is shown once and stays separate from a free-roam code")
}
