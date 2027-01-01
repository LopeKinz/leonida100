import SwiftUI

/// "Where are you in the story?": pick the last finished mission, everything before it is ticked.
struct StartPositionSheet: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dismiss) private var dismiss
    @State private var chapter = 0
    @State private var last: Mission?
    /// What the skipped part of the story has closed: asked once the position is set.
    @State private var leftBehind: [Playthrough.Deadline] = []

    var body: some View {
        let play = progress.play(data)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if leftBehind.isEmpty { picker(play) } else { LeftBehindSection(data: data, deadlines: leftBehind) }
                }
                .padding(.bottom, 24)
            }
            .id(leftBehind.isEmpty)  // the second page starts at its top
            .pageBackground()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ActionBar {
                    if leftBehind.isEmpty { confirm(play) } else { Button("Continue") { dismiss() }.buttonStyle(.primary) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { if leftBehind.isEmpty { Button("Cancel") { dismiss() } } }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationBackground(.page)
        .sensoryFeedback(.selection, trigger: last?.id)
        .onAppear { chapter = progress.currentChapter }
        .onChange(of: chapter) { last = nil }
    }

    @ViewBuilder private func picker(_ play: Playthrough) -> some View {
        intro
        if play.storyDone == 0 {
            Button("I am at the very beginning") { dismiss() }
                .buttonStyle(SecondaryButtonStyle(fill: .surface))
                .padding(.horizontal, Space.margin)
                .padding(.top, 20)
        }
        FilterBar(options: data.chapters.map { (value: $0.number, name: $0.shortLabel, count: nil) }, selection: $chapter)
            .padding(.top, 20)
        if chapter > 0, let name = data.chapter(chapter)?.name {
            Text(name)
                .headingFont(22)
                .foregroundStyle(.ink)
                .padding(.horizontal, Space.margin)
                .padding(.top, 16)
                .accessibilityAddTraits(.isHeader)
        }
        ForEach(data.missions(in: chapter)) { mission in
            PositionRow(mission: mission, isSelected: mission.id == last?.id, isDone: play.isDone(mission.id)) { last = mission }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Where are you in the story?").headingFont(32).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            Text("Pick the last mission you finished. Every mission before it gets ticked too.").foregroundStyle(.inkSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Space.margin)
    }

    private func confirm(_ play: Playthrough) -> some View {
        let path = last.map { play.path(to: $0) } ?? [], count = path.filter { !play.isDone($0.id) }.count
        let missions = count == 1 ? ui("1 mission") : ui("%lld missions", count)
        return Button(last == nil ? ui("Pick a mission") : count == 0 ? ui("Already ticked") : ui("Tick %@", missions)) {
            let known = Set(play.leftBehind(in: 0...play.chapter).map(\.id))
            progress.undoable(ui("%@ done", missions)) {
                progress.catchUp(path, data: data)
            }
            leftBehind = progress.play(data).leftBehind(in: 0...progress.currentChapter).filter { !known.contains($0.id) }
            if leftBehind.isEmpty { dismiss() }
        }
        .buttonStyle(.primary)
        .disabled(count == 0)
    }
}

private struct PositionRow: View {
    let mission: Mission
    let isSelected: Bool
    let isDone: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                Text("\(mission.number)").signFont(24).foregroundStyle(.inkSecondary).frame(minWidth: 32, alignment: .leading)
                Text(mission.name).font(.body.weight(.semibold)).foregroundStyle(.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isDone, !isSelected { Text("Done").font(.subheadline).foregroundStyle(.go) }
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.go : .road)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 54)
        }
        .buttonStyle(.row)
        .padding(.horizontal, Space.margin)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, Space.margin + 44) }
        .accessibilityLabel("Mission \(mission.number), \(mission.name)")
        .accessibilityValue(isDone ? ui("Done") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
