import Accessibility
import SwiftUI

/// Questions about the player's own state, answered on the iPhone.
struct AskSheet: View {
    let data: GameData
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AskScreen(data: data)
                .background(Color.page.ignoresSafeArea())
                .navigationTitle("Ask")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.page)
    }
}

private struct AskScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @State private var assistant = AskAssistant()
    @State private var draft = ""
    @FocusState private var isTyping: Bool
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if assistant.phase != .idle { AnswerView(assistant: assistant).id("answer") }
                    if !assistant.isBusy { suggestions }
                }
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: assistant.phase == .thinking) { _, isNew in if isNew { proxy.scrollTo("answer", anchor: .top) } }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .onDisappear { assistant.cancel() }
        .sensoryFeedback(trigger: assistant.phase) { _, phase in
            switch phase {
            case .thinking: return .impact(weight: .light)
            case .done: return .success
            default: return nil
            }
        }
        .onChange(of: assistant.phase) { _, phase in
            switch phase {
            case .done:
                // Kept until now, so a question that failed or was stopped need not be typed again.
                if draft.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(assistant.question) { draft = "" }
                let spoken = assistant.isSummary ? assistant.steps : Array(assistant.facts.prefix(1).map(\.line))
                AccessibilityNotification.Announcement(([assistant.headline] + spoken).joined(separator: " ")).post()
            case .failed(let message): AccessibilityNotification.Announcement(message).post()
            default: break
            }
        }
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(assistant.phase == .idle ? ui("Ask about your playthrough") : ui("Ask something else"))
                .headingFont(24)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 6)
            ForEach(AskFacts(play: progress.play(data)).suggestions) { suggestion in
                Button { send(suggestion.text, topic: suggestion.topic) } label: {
                    FactRow(symbol: suggestion.symbol) {
                        Text(suggestion.text).font(.body.weight(.medium)).foregroundStyle(.ink).multilineTextAlignment(.leading)
                    }
                    .frame(minHeight: 52)
                }
                .buttonStyle(.row)
                Hairline()
            }
            Text("Answers come from your playthrough and the offline guide. Your questions stay on this iPhone.")
                .font(.footnote)
                .foregroundStyle(.inkTertiary)
                .padding(.top, 16)
        }
        .padding(.horizontal, Space.margin)
    }

    private var composer: some View {
        HStack(spacing: 10) {
            TextField("Your question", text: $draft, prompt: Text("Mission, place or trophy").foregroundStyle(.inkTertiary))
                .focused($isTyping)
                .submitLabel(.send)
                .onSubmit { send(draft, topic: nil) }
                .foregroundStyle(.ink)
                .padding(.horizontal, 18)
                .frame(minHeight: 48)
                .background(.well, in: Capsule())
            Button { if assistant.isBusy { assistant.cancel() } else { send(draft, topic: nil) } } label: {
                Image(systemName: assistant.isBusy ? "stop.fill" : "arrow.up")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(canSend ? Color.inkOnColor : .inkTertiary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 48, height: 48)
                    .background(canSend ? Color.go : .surface, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel(assistant.isBusy ? ui("Stop") : ui("Send"))
        }
        .padding(.horizontal, Space.margin)
        .padding(.vertical, 10)
        .background(Color.page.ignoresSafeArea())
    }

    private var canSend: Bool { assistant.isBusy || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send(_ text: String, topic: AskTopic?) {
        guard !assistant.isBusy else { return }
        isTyping = false
        assistant.ask(text, topic: topic, play: progress.play(data))
    }

}

private struct AnswerView: View {
    let assistant: AskAssistant
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(assistant.question).font(.subheadline).foregroundStyle(.inkSecondary)
            switch assistant.phase {
            case .thinking:
                HStack(spacing: 10) {
                    ProgressView().tint(.inkSecondary)
                    Text("Looking at your progress").font(.body).foregroundStyle(.inkSecondary)
                }
                .accessibilityElement(children: .combine)
            case .failed(let message):
                Text(message).font(.body).foregroundStyle(.ink)
            default:
                text.accessibilityHidden(assistant.phase == .answering)
            }
            if assistant.foundNothing && assistant.phase == .done {
                Text("Try a mission number, safe name or place. You can also use its English name.")
                    .foregroundStyle(.inkSecondary)
            }
            if !entries.isEmpty { list }
            if assistant.canSummarize {
                Button { assistant.summarize() } label: { Label("Summarize on this iPhone", systemImage: "sparkles") }
                    .buttonStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.margin)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(assistant.headline).headingFont(26).foregroundStyle(.ink)
            ForEach(Array(assistant.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1)").signFont(22).foregroundStyle(.inkSecondary).frame(minWidth: 18)
                    Text(step).font(.body).foregroundStyle(.ink)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }

    private var hasFailed: Bool { if case .failed = assistant.phase { return true } else { return false } }

    /// The entries the answer names, else the first ones it was made from. Without an answer: everything found.
    private var entries: [AskFact] {
        if hasFailed || !assistant.isSummary || assistant.phase == .answering { return assistant.facts }
        guard assistant.phase == .done, !assistant.foundNothing else { return [] }
        var routes = Set<Route>()
        let linked = assistant.facts.filter { $0.tab != nil || $0.markerID != nil || ($0.route.map { routes.insert($0).inserted } ?? false) }
        let answer = ([assistant.headline] + assistant.steps).joined(separator: " ")
        let named = linked.filter { answer.localizedCaseInsensitiveContains($0.title) }
        return named.isEmpty ? Array(linked.prefix(3)) : named
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasFailed || assistant.isSummary {
                Text(hasFailed ? ui("What the app knows") : ui("Check it here"))
                    .font(.headline).foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 8)
            }
            ForEach(entries) { fact in
                if let id = fact.markerID {
                    Button { router.showOnMap(.stops([id], selected: id)) } label: { row(fact) }
                        .buttonStyle(.row)
                } else if let tab = fact.tab {
                    Button {
                        router.sheet = nil
                        router.paths[tab] = []
                        router.select(tab)
                    } label: { row(fact) }
                    .buttonStyle(.row)
                } else if let route = fact.route {
                    Button {
                        router.sheet = nil
                        router.open(route)
                    } label: { row(fact) }
                    .buttonStyle(.row)
                } else {
                    row(fact)
                }
                Hairline()
            }
        }
    }

    private func row(_ fact: AskFact) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(fact.title).font(.body.weight(.semibold)).foregroundStyle(.ink)
                Text(assistant.isSummary && !hasFailed ? fact.kind : fact.detail).font(.subheadline).foregroundStyle(.inkSecondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if fact.route != nil || fact.markerID != nil || fact.tab != nil {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }
}
