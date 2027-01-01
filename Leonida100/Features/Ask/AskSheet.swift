import Accessibility
import FoundationModels
import SwiftUI

/// Questions about the player's own state, answered on the iPhone.
struct AskSheet: View {
    let data: GameData
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if #available(iOS 26.0, *) {
                    AskScreen(data: data)
                } else {
                    AskUnavailable(reason: ui("Ask needs iOS 26 and an iPhone with Apple Intelligence."))
                }
            }
            .background(Color.page.ignoresSafeArea())
            .navigationTitle("Ask")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.page)
    }
}

/// What is missing for the assistant, and the way on without it.
private struct AskUnavailable: View {
    let reason: String
    @Environment(Router.self) private var router

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(reason).font(.body).foregroundStyle(.ink)
                Text("Search finds every mission, side quest, trophy and place by name.").font(.body).foregroundStyle(.inkSecondary)
                Button {
                    router.sheet = nil
                    router.paths[.search] = []
                    router.select(.search)
                } label: {
                    Label("Open search", systemImage: "magnifyingglass")
                }
                .buttonStyle(.primary)
            }
            .padding(Space.margin)
        }
    }
}

@available(iOS 26.0, *)
private struct AskScreen: View {
    let data: GameData
    @Environment(ProgressStore.self) private var progress
    @State private var assistant = AskAssistant()
    @State private var draft = ""
    @FocusState private var isTyping: Bool
    private let model = SystemLanguageModel.default

    var body: some View {
        switch model.availability {
        case .available: conversation
        case .unavailable(let reason): AskUnavailable(reason: explain(reason))
        }
    }

    private var conversation: some View {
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
        .task { assistant.prepare() }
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
                AccessibilityNotification.Announcement(([assistant.headline] + assistant.steps).joined(separator: " ")).post()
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
            Text("Apple's model runs on this iPhone and sees only the app's data and your ticks. Your questions stay here.")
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

    private func explain(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .appleIntelligenceNotEnabled: return ui("Ask needs Apple Intelligence. Turn it on in the Settings app under Apple Intelligence & Siri.")
        case .modelNotReady: return ui("Apple Intelligence is still downloading its model. Ask works as soon as that is finished.")
        case .deviceNotEligible: return ui("Ask needs an iPhone with Apple Intelligence, and this one does not have it.")
        @unknown default: return ui("Ask needs Apple Intelligence, and it is not available right now.")
        }
    }
}

/// The answer as it is written, then the entries it is about.
@available(iOS 26.0, *)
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
            if !entries.isEmpty { list }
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
        if hasFailed { return assistant.facts }
        guard assistant.phase == .done, !assistant.foundNothing else { return [] }
        var routes = Set<Route>()
        let linked = assistant.facts.filter { $0.route.map { routes.insert($0).inserted } ?? false }
        let answer = ([assistant.headline] + assistant.steps).joined(separator: " ")
        let named = linked.filter { answer.localizedCaseInsensitiveContains($0.title) }
        return named.isEmpty ? Array(linked.prefix(3)) : named
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(hasFailed ? ui("What the app knows") : ui("Check it here"))
                .font(.headline)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 8)
            ForEach(entries) { fact in
                if let route = fact.route {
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
                Text(hasFailed ? fact.detail : fact.kind).font(.subheadline).foregroundStyle(.inkSecondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if fact.route != nil {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.track).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }
}
