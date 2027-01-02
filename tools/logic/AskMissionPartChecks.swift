import Foundation

func testAskMissionParts(_ data: GameData) {
    let start = Playthrough(data: data, profile: Profile(name: "Mission parts"))
    let dunk = data.mission("m29-slam-dunk")!
    let capri = data.mission("m37-dubious-provenance")!
    guard let callback = dunk.parts?.last, let call = callback.wait,
          let questID = capri.continuation, let halifax = data.item(questID),
          let second = halifax.parts?.first, let third = halifax.parts?.last else {
        return check(false, "mission part fixtures are present")
    }

    var profile = start.profile
    var answers: AskFacts { AskFacts(play: Playthrough(data: data, profile: profile)) }
    func ask(_ prompt: String) -> [AskFact] { answers.facts(topic: nil, question: prompt) }

    let future = ask("Teil 2 von #29?")
    check(future.first?.route == .mission(dunk.id)
          && !future.contains { $0.line.contains(callback.title) || $0.line.contains(call) },
          "a part number does not replace the target mission number or reveal its later objective")
    check(ask("Which missions are waiting?").first?.tab == .story
          && !answers.suggestions.contains { $0.topic == .waiting },
          "a new save has no pause suggestions and no unrelated missions")

    profile = start.projectedPosition(data.path(to: dunk), starting: dunk).profile
    let first = answers.play.activeStage!
    check(ask("Teil 2 von \(dunk.name)").first?.detail.contains(first.partLabel) == true
          && ask("Part #2 of mission #29").first?.detail.contains(callback.trigger) == false
          && answers.facts(topic: .guide, question: "").first?.detail.contains(first.instruction) == true,
          "the live guide stays on the saved part when asked about a later one")
    profile.activeMissionID = nil
    profile.missionStages[dunk.id] = MissionStageSave(index: 1, partID: callback.id, wait: .event)
    let paused = answers.play.stage(for: dunk.id)!
    let queries = ["Welche Missionen warten?", "Which missions are paused?", "Wann geht es mit Mission 29 weiter?",
                   "When does \(dunk.name) continue?", "Teil 2 von #29", "#29 part 2", "Mission 29"]
    check(queries.allSatisfy { question in
        let row = ask(question).first
        return row?.route == .mission(dunk.id) && row?.detail.contains(paused.partLabel) == true
            && row?.detail.contains(call) == true && row?.detail.contains(callback.trigger) == false
    }, "bilingual questions show the saved waiting condition without spoiling the next task")
    check(answers.suggestions.contains { $0.topic == .waiting }
          && answers.facts(topic: .waiting, question: "").map(\.id) == [dunk.id],
          "the waiting shortcut lists paused missions in this save")
    let alternative = answers.facts(topic: .next, question: "").first?.id
    check(alternative != nil && alternative != dunk.id
          && ask("Was kann ich tun, während ich warte?").first?.id == alternative
          && ask("What can I do while waiting?").first?.id == alternative,
          "waiting time can be used for the same available next action as Home")
    profile.resume(dunk.id)
    check(ask("Welcher Teil ist gerade aktiv?").first?.route == .missionGuide
          && ask("Which part am I on?").first?.detail.contains(callback.trigger) == true
          && answers.facts(topic: .next, question: "").first?.detail.contains(paused.partLabel) == true
          && !answers.suggestions.contains { $0.topic == .waiting },
          "resuming the guide removes the pause and updates Ask and next step together")

    profile = start.projectedPosition(data.path(to: capri), starting: capri).profile
    check(ask("Teil 2 von #37").first?.detail.contains(second.trigger) == false,
          "Capri's optional follow-up stays covered until the first visit is complete")
    guard let visit = capri.parts?.first, let room = second.trivia?.first, let loot = third.trivia?.first,
          let car = third.guidePoints?.first, let marker = data.marker(car),
          let appraisal = second.paths?.first(where: { $0.id == "first-offer" })?.wait,
          let kept = second.paths?.first(where: { $0.id == "kept" })?.wait,
          let evelyn = third.paths?.first(where: { $0.id == "trusted" })?.wait,
          let chase = third.paths?.first(where: { $0.id == "followed" })?.trigger else {
        return check(false, "Halifax's part-specific clues and choices are present")
    }
    let names = ["Dubiose Herkunft", "Dubious Provenance"]
    let statue = ["Was mache ich mit der Statue?", "Statue behalten", "Should I keep the statue?"]
    let cars = ["Wo finde ich den Hustler von Halifax?", "Where is Halifax’s Hustler?"]
    check((names + statue + cars).allSatisfy {
        let rows = ask($0)
        return rows.first?.detail.contains(visit.trigger) == true && rows.allSatisfy { $0.markerID == nil }
    }, "statue questions in either language stay on the first visit before the handover")
    profile.activeMissionID = nil
    profile.checked.insert(capri.id)
    profile.missionStages[questID] = MissionStageSave(index: 0, partID: second.id, wait: .event)
    let followUp = answers.play.stage(for: questID)!
    check(followUp.number == 2 && followUp.total == 3
          && ["When can I continue #37?", "Teil 2 von \(capri.name)?", "Part 2 of #37", "Fortsetzung Halifax"].allSatisfy {
              let row = ask($0).first
              return row?.route == .item(questID) && row?.detail.contains(followUp.partLabel) == true
                  && row?.detail.contains(third.trigger) == false
          }, "asking about the completed main mission follows its optional second part")
    check(ask("Statue behalten").first?.detail == kept && ask("Statue Appraisal").first?.detail == appraisal
          && profile.missionStages[questID]?.pathID == nil,
          "an older save can ask about either handover without silently choosing one")
    for path in ["first-offer", "later", "kept"] {
        profile.missionStages[questID] = followUp.bookmark(at: 0, pause: .event, pathID: path)
        let condition = path == "kept" ? kept : appraisal
        let calls = ["Statuenschätzung", "Statue Appraisal", "Halifax ruft nicht an", "Halifax isn't calling"]
        check((names + statue + calls + cars).allSatisfy {
            let rows = ask($0)
            return rows.first?.detail.contains(condition) == true && !rows.contains { $0.markerID != nil || $0.line.contains(room) }
        }, "the saved statue choice selects just its own wait and hides both locations (\(path))")
    }
    profile.resume(questID)
    check(ask("Part 3 of #37").first?.detail.contains(second.trigger) == true
          && ask("Part 3 of #37").first?.detail.contains(third.trigger) == false,
          "the requested future part cannot replace the actual guide position")
    check(["Welcher Raum?", "Zimmer", "Which room is Halifax in?", "Zimmer in Dubiose Herkunft"].allSatisfy {
        ask($0).first?.detail == room
    } && cars.allSatisfy { ask($0).allSatisfy { $0.markerID == nil && !$0.line.contains(loot) } },
          "room clues appear in the motel part only and the lockup remains hidden")
    profile.activeMissionID = nil
    profile.missionStages[questID] = followUp.bookmark(at: 1, pause: .event, pathID: "trusted")
    let evelynCalls = ["Wann meldet sich Evelyn?", "When will Evelyn call?"]
    check((cars + evelynCalls).allSatisfy {
        let rows = ask($0)
        return rows.first?.detail.contains(evelyn) == true && !rows.contains { $0.markerID != nil || $0.line.contains(loot) }
    }, "trusting Halifax shows the wait for Evelyn and keeps the final pin covered")
    profile.resume(questID, at: followUp.bookmark(at: 1, pause: nil, pathID: "followed"))
    check(evelynCalls.allSatisfy { ask($0).first?.detail.contains(chase) == true }
          && cars.allSatisfy {
              let rows = ask($0)
              return rows.first?.markerID == car && rows.first?.guided == true && rows.first?.title == marker.point.displayTitle
                  && rows.contains { $0.detail == loot }
          }, "following him directly gives the chase instructions and the linked Hustler without a call")
    profile.missed.insert(questID)
    check(ask("Fortsetzung #37").first?.detail == ui("The chance is gone.")
          && cars.allSatisfy { ask($0).allSatisfy { $0.markerID == nil } },
          "an expired follow-up is never offered as playable")

    let checkout = data.mission("m33-checking-out")!
    profile = start.projectedPosition(start.pathToStart(checkout, partIndex: 0), starting: checkout).profile
    let prep = answers.play.stage(for: checkout.id)!
    check(ask("Mission 33 Teil 1").first?.detail.contains(prep.instruction) == true,
          "earlier preparation is available before the final departure")
    profile.activeMissionID = nil
    profile.missionStages[checkout.id] = prep.bookmark(at: 1, pause: .event)
    let blocked = answers.play.stage(for: checkout.id)!
    let gate = ask("Part 2 of mission 33").first
    check(!blocked.blockedBy.isEmpty && blocked.blockedBy.allSatisfy { gate?.detail.contains($0.name) == true }
          && gate?.detail.contains(blocked.instruction) == false,
          "the blocked departure names missing missions without revealing the final step")

    let mia = data.mission("m38-mami-knows-best")!
    let office = data.mission("m39-south-leonida-real-estate")!
    profile = start.projectedPosition(data.path(to: mia), starting: nil).profile
    profile.checked.remove(mia.id)
    profile.missionStages[mia.id] = MissionStageSave(index: 2, partID: "send-more", wait: .event)
    check(ask("Wann geht es mit Mission 38 weiter?").first?.detail.contains("Tommy") == true
          && ask("When does Mission 39 start?").first?.detail.contains(office.wait ?? "") == true,
          "Mia’s next job can open while the second transfer to Lorena is pending")
    profile.missionStages[office.id] = MissionStageSave(index: 1, wait: .text)
    let waiting = ask("Which missions are waiting?")
    check(Set(waiting.map(\.id)) == [mia.id, office.id]
          && waiting.first(where: { $0.id == office.id })?.detail.contains(MissionPause.text.title) == true,
          "a manual pause remains separate from the documented call or message in another mission")
}
