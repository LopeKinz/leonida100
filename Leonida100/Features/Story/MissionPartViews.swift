import SwiftUI

/// The active instruction stays visible. Future objectives are kept behind a deliberate selection.
struct MissionPartPanel: View {
    let play: Playthrough
    let stage: MissionStage
    var editing = false
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if stage.hasParts || stage.isWaiting {
                Label(stage.status, systemImage: stage.isWaiting ? "pause.circle.fill" : "flag.fill")
                    .font(.subheadline.weight(.bold)).foregroundStyle(stage.isWaiting ? Color.caution : .go)
                    .accessibilityAddTraits(.isHeader)
                if let total = stage.total {
                    HStack(spacing: 5) {
                        ForEach(1...total, id: \.self) { number in
                            Capsule()
                                .fill(number < stage.number ? Color.go : number == stage.number ? Color.caution : .track)
                                .frame(height: 4)
                        }
                    }
                    .accessibilityHidden(true)
                }
                if let part = stage.part, stage.blockedBy.isEmpty {
                    Text(part.title).font(.headline).foregroundStyle(.ink)
                }
                if stage.isWaiting {
                    if let note = stage.condition { Text(note).font(.callout).foregroundStyle(.ink) }
                    if let job = play.whileWaiting(stage) {
                        Button { router.open(.item(job.id)) } label: {
                            Label(ui("While you wait") + " · " + job.title, systemImage: "arrow.right.circle")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("parts.whileWaiting")
                    }
                    if stage.blockedBy.isEmpty {
                        Text("Resume when the part is playable in GTA VI.").font(.footnote).foregroundStyle(.inkSecondary)
                    }
                } else {
                    Text(stage.instruction).font(.body).foregroundStyle(.ink)
                }
                if stage.optionalCount > 0 {
                    Label("This part counts for the story. The rest is optional.", systemImage: "arrow.triangle.branch")
                        .font(.footnote.weight(.medium)).foregroundStyle(.inkSecondary)
                }
            }
            if let question = stage.part?.question, let paths = stage.part?.paths, play.canResume(stage.id) {
                Menu {
                    Section(question) {
                        ForEach(paths) { path in
                            Button {
                                progress.setPartPath(stage, pathID: path.id, data: play.data)
                                if editing { router.returnAfterPause(stage.id, progress: progress) }
                            } label: {
                                Label(path.title, systemImage: stage.path?.id == path.id ? "checkmark" : "circle")
                            }
                            .disabled(stage.path?.id == path.id)
                        }
                    }
                } label: {
                    Label(stage.path?.title ?? question, systemImage: "arrow.triangle.branch")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.go)
                        .frame(minHeight: 44)
                }
                .accessibilityLabel(question)
                .accessibilityValue(stage.path?.title ?? "")
                .accessibilityIdentifier("parts.path")
            }
            if editing { partControls }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.margin)
        .padding(.top, stage.hasParts || stage.isWaiting ? 16 : 0)
        .accessibilityIdentifier("parts.panel")
    }

    private var partControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { menus.fixedSize(horizontal: true, vertical: false) }
            VStack(alignment: .leading, spacing: 0) { menus }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.go)
        .tint(.go)
    }

    @ViewBuilder private var menus: some View {
        if stage.parts.count > 1 {
            Menu {
                ForEach(stage.parts.indices, id: \.self) { index in
                    let part = stage.parts[index]
                    let unlocked = canChoose(index)
                    let number = ui("Part %lld", stage.offset + index + 1)
                    Button {
                        progress.selectPart(stage, index: index, data: play.data)
                    } label: {
                        Label(unlocked ? number + " · " + part.title : number + " · " + ui("Not open yet"),
                              systemImage: index == stage.index ? "checkmark" : "circle")
                    }
                    .disabled(index == stage.index || !unlocked)
                }
            } label: {
                Label("Change part", systemImage: "list.number").frame(minHeight: 44)
            }
        }
        if stage.parts.isEmpty {
            Menu {
                if stage.index < 98 { reasons(afterPart: true) }
                if stage.index > 0 {
                    if stage.index < 98 { Divider() }
                    Button(ui("Back to part %lld", stage.index), systemImage: "arrow.uturn.backward") {
                        progress.selectPart(stage, index: stage.index - 1, data: play.data)
                    }
                }
            } label: {
                Label(stage.index == 98 ? ui("Change part") : ui("Part %lld done", stage.number), systemImage: "bookmark")
                    .frame(minHeight: 44)
            }
            .accessibilityHint("Saves the next part and keeps the mission open")
            .accessibilityIdentifier("parts.manual")
        }
        Menu {
            reasons(afterPart: false)
        } label: {
            Label("Pause here", systemImage: "pause.circle")
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("parts.pause")
    }

    private func canChoose(_ index: Int) -> Bool {
        var candidate = play.profile
        candidate.resume(stage.id, at: stage.bookmark(at: index, pause: nil))
        return Playthrough(data: play.data, profile: candidate).canResume(stage.id)
    }

    @ViewBuilder private func reasons(afterPart: Bool) -> some View {
        Section(afterPart ? ui("What starts part %lld?", stage.number + 1) : ui("What are you waiting for?")) {
            ForEach(MissionPause.allCases.filter { $0 != .event }, id: \.rawValue) { reason in
                Button(reason.title, systemImage: reason.symbol) {
                    progress.pausePart(stage, afterPart: afterPart, for: reason, data: play.data)
                    router.returnAfterPause(stage.id, progress: progress)
                }
            }
            Button("Later", systemImage: "clock.arrow.circlepath") {
                progress.pausePart(stage, afterPart: afterPart, for: .event, data: play.data)
                router.returnAfterPause(stage.id, progress: progress)
            }
        }
    }
}

struct FinishPartButton: View {
    let stage: MissionStage
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @State private var choosing = false

    private var next: MissionPart? { stage.hasNext ? stage.parts[stage.index + 1] : nil }

    private func advance(pathID: String? = nil) {
        progress.advancePart(stage, data: data, pathID: pathID)
        router.returnAfterPause(stage.id, progress: progress)
    }

    var body: some View {
        Button {
            if next?.paths?.isEmpty == false { choosing = true } else { advance() }
        } label: {
            Label(ui("Part %lld done", stage.number), systemImage: "checkmark")
        }
        .buttonStyle(.primary)
        .accessibilityHint("Saves the next part and keeps the mission open")
        .accessibilityIdentifier("parts.advance")
        .confirmationDialog(next?.question ?? stage.name, isPresented: $choosing, titleVisibility: .visible) {
            ForEach(next?.paths ?? []) { path in
                Button(path.title) { advance(pathID: path.id) }
            }
            Button("Decide later") { advance() }
            Button("Cancel", role: .cancel) {}
        }
    }
}

extension Router {
    func returnAfterPause(_ id: String, progress: ProgressStore) {
        guard progress.active.activeMissionID == nil, progress.active.missionStages[id] != nil else { return }
        if paths[tab]?.last == .missionGuide { paths[tab]?.removeLast() }
        select(.now)
    }
}

/// A story tick and an optional follow-up have distinct IDs and deadlines.
struct MissionContinuation: View {
    let play: Playthrough
    let mission: Mission
    @Environment(Router.self) private var router

    var body: some View {
        if let id = mission.continuation, let job = play.data.item(id), let stage = play.stage(for: id) {
            let outcome = play.outcome(job)
            let label = outcome == .done ? ui("Done") : outcome == .missed ? ui("Missed") : stage.status
            Button { router.open(.item(id)) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.triangle.branch")
                    VStack(alignment: .leading, spacing: 5) {
                        Text(job.title).font(.headline)
                        Text(label).font(.subheadline.weight(.medium)).foregroundStyle(.inkSecondary)
                        if outcome == .open, let condition = stage.condition {
                            Text(condition).font(.callout).foregroundStyle(.ink)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.footnote.bold())
                }
                .foregroundStyle(.go)
                .multilineTextAlignment(.leading)
                .padding(14).background(.well, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.row)
            .padding(.horizontal, Space.margin)
            .padding(.top, 14)
        }
    }
}
