import Foundation

func testAskGlitches(_ data: GameData, german de: GameData) {
    let start = Playthrough(data: data, profile: Profile(name: "Ask glitches"))
    let mission = data.mission("m44-boobie-time")!
    let active = start.projectedPosition(data.path(to: mission), starting: mission)
    let german = Playthrough(data: de, profile: active.profile)
    func ask(_ text: String, _ play: Playthrough) -> [AskFact] {
        AskFacts(play: play).facts(topic: nil, question: text)
    }
    let report = data.glitch("glitch-boobie-time-scoop")!
    let covered = ask("Bug Mission 44", start)
    check(covered.count == 1 && covered.first?.route == .glitch(report.id)
          && covered.first?.exactText == true && covered.first?.line.contains("SCOOP") == false,
          "Ask offers a protected link without revealing a future mission report")
    let targeted = ask("Bug Mission 44", german)
    check(targeted.map(\.id) == [report.id]
          && targeted.first?.title == de.glitch(report.id)?.title
          && targeted.first?.detail.contains(report.status.title) == true
          && targeted.first?.detail.contains(report.risk.title) == true
          && ask("Welche Bugs in dieser Mission?", german).map(\.id) == [report.id]
          && ask("Any glitches in this mission?", active).first?.id == report.id,
          "numbered and current mission questions use the same localised report, risk and status")
    check(ask("Any glitches in this mission?", start).first?.tab == .story
          && ask("Bug Mission 1", active).first?.route == .glitches,
          "neither an absent guide nor a mission without reports inherits unrelated bugs")
    check(ask("Helpful glitches for my mission", active).first?.id == report.id
          && ask("Hilfreiche Glitches für meine Mission", german).first?.id == report.id
          && ask("Helpful glitches for my mission", start).first?.tab == .story
          && ask("Hilfreiche Glitches Mission 44", start).first?.id == "glitches-covered",
          "helpful mission questions keep a concrete workaround and do not bypass the save gate")
    let gold = ask("Geld Glitch", german)
    check(gold.contains { $0.id == "glitch-emerald-springs-hot-dogs" }
          && gold.allSatisfy { $0.exactText && data.glitch($0.id)?.isLootTrick == true }
          && ask("money glitch", active).first?.id == gold.first?.id
          && ask("Geldglitches", german).map(\.id) == gold.map(\.id),
          "cash queries return matching tricks without rewriting player reports")
    let later = ask("Glitches in Kapitel 4", german)
    check(later.first?.id == "glitches-covered" && later.count == 1,
          "a chapter number never matches an unrelated reward or reveals a future chapter")
    let fixes = ask("Was wurde gepatcht?", german)
    check(!fixes.isEmpty && fixes.allSatisfy { data.glitch($0.id)?.status == .patched }
          && ask("weather bug", german).first?.id == "glitch-stuck-weather"
          && ask("Wetterbug", active).first?.id == "glitch-stuck-weather",
          "patch and weather questions keep the intended scope across languages")
    let all = ask("Glitches", active)
    check(all.first?.id == report.id && all.map(\.id) == AskFacts(play: active).facts(topic: .glitches, question: "").map(\.id)
          && ask("Tricks", active).allSatisfy { data.glitch($0.id)?.kind == .trick },
          "Ask prioritises the active mission in broad results and separates tricks")
    let guide = AskFacts(play: german).facts(topic: .guide, question: "")
    check(guide.first?.detail.contains(de.glitch(report.id)!.summary) == true && guide.first?.exactText == true,
          "the normal active mission answer includes the SCOOP warning without a separate bug question")
    var tested = active.profile
    let key = "glitch-emerald-springs-hot-dogs"
    tested.glitchMarks[key] = .failed
    let marked = Playthrough(data: data, profile: tested)
    check(!ask("Geld Glitch", marked).contains { $0.id == key }
          && ask("Which tricks did not work for me?", marked).map(\.id) == [key]
          && ask("Welche Glitches haben bei mir nicht funktioniert?", marked).map(\.id) == [key]
          && ask("Meine gemerkten Glitches", marked).map(\.id) == [key],
          "personal results filter general suggestions and remain available on explicit request")

    func suggestions(_ question: String, _ play: Playthrough, dated: Bool = false,
                     matching subject: (GameGlitch) -> Bool = { $0.isActionableTrick }) -> [String] {
        let answers = ask(question, play)
        let notes = answers.compactMap { play.data.glitch($0.id) }
        let usable = notes.allSatisfy { note in
            note.isActionableTrick && subject(note) && !play.covers(note)
                && play.profile.glitchMarks[note.id] != .failed
        }
        check(!notes.isEmpty && notes.count == answers.count && usable,
              "Ask gives visible, usable reports for “\(question)”")
        if dated {
            let days = notes.compactMap(\.reportedOn)
            let labels = zip(answers, notes).allSatisfy { $0.detail.contains($1.datedLabel) }
            check(days.count == notes.count && days == days.sorted(by: >) && labels,
                  "Ask keeps newest first with the date and report status for “\(question)”")
        }
        return notes.map(\.id)
    }
    let recent = suggestions("Aktuelle hilfreiche Glitches?", german, dated: true)
    check(recent.first == suggestions("Latest helpful glithces", active, dated: true).first,
          "a swapped letter and a language switch preserve the newest visible result")
    let newestMoney = suggestions("Was sind die neuesten Geld-Glitches?", german, dated: true) { $0.isLootTrick }
    let moneyEN = suggestions("latest helpful money glitches", active, dated: true) { $0.isLootTrick }
    check(newestMoney.first == moneyEN.first && newestMoney.contains("glitch-bag-porta-potty")
          && !newestMoney.contains("glitch-bag-soda"),
          "current money results include the new shipyard trick and respect the unfinished Yasmani unlock")
    let weapons = suggestions("Aktuelle Waffen Glitches", german, dated: true) { $0.isEquipmentTrick }
    check(weapons.contains("glitch-legendary-customization"),
          "equipment questions include the reported Ammu-Nation trick")
    _ = suggestions("Auto Glitches", german) { $0.isVehicleTrick }
    _ = suggestions("Vehicle glitches", active) { $0.isVehicleTrick }
    _ = suggestions("Nützliche Glitches", german)
    _ = suggestions("Welche Tricks funktionieren noch?", german)
    _ = suggestions("Welche Geldglitches sind noch ungepatcht?", marked) { $0.isLootTrick }
    _ = suggestions("Latest useful money glitches", marked, dated: true) { $0.isLootTrick }
    check(ask("Ist der Hotdog-Glitch gepatcht?", marked).first?.id == key
          && ask("Hotdog Glitch", marked).first?.id == key
          && !ask("Aktuelle hilfreiche Hotdog Glitches", marked).contains { $0.id == key },
          "a failed report remains accessible by name for status checks without being recommended")
}
