import Foundation

@MainActor func testMissionFocus(_ data: GameData, german de: GameData, in root: URL) throws {
    let folder = root.appendingPathComponent("guide-checks", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let store = ProgressStore(fileURL: folder.appendingPathComponent("progress.json"))
    var play: Playthrough { Playthrough(data: data, profile: store.active) }
    var guide: MissionGuide { MissionGuide(play)! }
    func start(_ n: Int) {
        store.reset()
        let mission = data.missions[n - 1]
        store.catchUp(play.path(to: mission), data: data, starting: mission)
    }

    start(18)
    let shades = guide.linked[0], gun = guide.linked[1]
    let hints = guide.checks.map(\.id)
    check(guide.checks.compactMap(\.pin) == [shades.point.id!, gun.point.id!] && guide.focus?.point.id == shades.point.id,
          "the bathroom pickup precedes the car trunk in the guide")
    let otherLanguage = MissionGuide(Playthrough(data: de, profile: store.active))!
    check(otherLanguage.checks.map(\.id) == hints && otherLanguage.checks.map(\.text) != guide.checks.map(\.text),
          "guide actions use the same save keys with German instructions")
    store.toggle(shades.point.id!) // A 2.3 save with only the marker checked.
    store.adoptMarkerTicks(data)
    check(play.isFound(shades.point) && guide.openHints.isEmpty && guide.focus?.point.id == gun.point.id
          && play.nextDestination == .map(.guide([gun.point.id!], selected: gun.point.id)),
          "an older marker tick clears its reminder and sends the map to the next pickup")
    store.undoable("found") { store.toggle(gun.point, layer: gun.layer, data: data) }
    check(guide.focus == nil && guide.pickup == nil && play.activeMission?.number == 18,
          "finding both pickups leaves the active mission open")
    store.undoLast()
    store.setMissed([hints[1]], true)
    check(guide.focus == nil && guide.openLinked.isEmpty && guide.checks.last?.outcome == .missed,
          "a pickup marked missed remains reviewable without being suggested again")

    start(54)
    let pistol = guide.linked[0], key = guide.checks[0].id
    store.toggle(key)
    check(key.contains("1992") && play.isFound(pistol.point), "a pre-correction hint tick finds the pistol on the map")
    store.toggle(pistol.point, layer: pistol.layer, data: data)
    check(guide.checks[0].outcome == .open && guide.openHints.count == 1, "reopening the pin reopens its one-shot reminder")
    start(31)
    check(!guide.linked.isEmpty && guide.openLinked.isEmpty, "follow-up jobs stay off the active route until unlocked")
    start(5)
    let door = guide.focus!
    store.toggle(door.point, layer: door.layer, data: data)
    check(door.point.code == "0420" && guide.focus?.point.code == "7700", "the lockup follows the lab door")
    store.startMission(data.item("optional-get-shirley-s-rum")!, data: data)
    let shop = guide.focus!
    check(data.category(ofItem: data.item(of: shop.point)!.id)?.id == "stickups" && !play.canCheckGuidePin(shop),
          "the liquor store is a destination for Shirley, never a tick for a robbery")
    let id = shop.point.id!
    let focus = MapFocus.guide([id], selected: id)
    store.toggle(shop.point, layer: shop.layer, data: data)
    check(play.outcome(at: shop.point) == .done && guide.focus?.point.id == id && play.nextDestination == .map(focus)
          && play.isGuideLocationOnly(shop.point, focus: focus)
          && !play.isGuideLocationOnly(shop.point, focus: .stops([id], selected: id))
          && !play.isGuideLocationOnly(door.point, focus: .guide([door.point.id!], selected: nil)),
          "a prior stickup leaves Shirley's guide destination visible, with edits only on the free map")
}
