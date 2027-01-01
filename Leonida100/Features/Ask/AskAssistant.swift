import FoundationModels
import Observation

@available(iOS 26.0, *)
@Generable(description: "A short answer for a player who glances at the phone")
struct AskAnswer {
    @Guide(description: "The answer in one sentence of at most 18 words")
    var headline: String
    @Guide(description: "Concrete steps taken from FACTS, at most 16 words each. Empty if none are needed.", .maximumCount(4))
    var steps: [String]
}

/// Words the app's facts with Apple's on-device model. Every question gets a fresh session:
/// ticks change the facts, and the model remembers only about 4,000 tokens.
@available(iOS 26.0, *)
@MainActor @Observable
final class AskAssistant {
    enum Phase: Equatable { case idle, thinking, answering, done, failed(String) }

    private(set) var phase = Phase.idle
    private(set) var question = ""
    private(set) var headline = ""
    private(set) var steps: [String] = []
    private(set) var facts: [AskFact] = []

    var isBusy: Bool { phase == .thinking || phase == .answering }

    @ObservationIgnored private var warm: LanguageModelSession?
    @ObservationIgnored private var work: Task<Void, Never>?

    private static var noData: String { ui("The app has no data on that.") }
    /// The model found nothing in the facts, so none of them belongs next to its answer.
    var foundNothing: Bool { headline.hasPrefix(Self.noData.dropLast()) }

    // Fixed text only: instructions outrank the prompt, so neither downloaded data nor the question belongs here.
    private static var instructions: String {
        """
        You are the assistant inside a companion app for the video game GTA 6. You help one player with their own playthrough. \
        Use ONLY the text under FACTS in the message. It is the app's data about this player right now. \
        If FACTS do not contain the answer, set the headline to "\(noData)" and leave steps empty. \
        NEVER invent missions, places, rewards or numbers. NEVER use other knowledge about the game. \
        Write the names of missions, entries and places exactly as in FACTS. \
        No Markdown. Reply in \(AppLanguage.current == .de ? "German, using informal du" : "English"). \
        If the question is not about the playthrough, say that you can only help with the playthrough.
        """
    }

    /// Loads the model while the player is still choosing a question.
    func prepare() {
        guard warm == nil, SystemLanguageModel.default.isAvailable else { return }
        let session = LanguageModelSession(instructions: Self.instructions)
        session.prewarm()
        warm = session
    }

    func ask(_ text: String, topic: AskTopic?, play: Playthrough) {
        let text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !text.isEmpty, !isBusy else { return }
        question = text
        phase = .thinking
        work = Task {
            await answer(AskFacts(play: play), topic: topic)
            if !Task.isCancelled { prepare() }
        }
    }

    func cancel() {
        work?.cancel()
        if isBusy { phase = .idle }
    }

    private func answer(_ source: AskFacts, topic: AskTopic?) async {
        headline = ""
        steps = []
        facts = []
        let question = question
        let (state, found) = await Task.detached(priority: .userInitiated) { (source.state, source.facts(topic: topic, question: question)) }.value
        guard !Task.isCancelled else { return }
        facts = found
        let session = warm ?? LanguageModelSession(instructions: Self.instructions)
        warm = nil
        do {
            let stream = session.streamResponse(to: AskFacts.prompt(state: state, facts: found, question: question), generating: AskAnswer.self,
                                                options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 300))
            for try await snapshot in stream {
                guard !Task.isCancelled else { return }
                if let text = snapshot.content.headline { headline = text }
                if let list = snapshot.content.steps { steps = list }
                if phase != .answering, !headline.isEmpty { phase = .answering }
            }
            guard !Task.isCancelled else { return }
            phase = headline.isEmpty ? .failed(ui("No answer came back.")) : .done
        } catch {
            guard !Task.isCancelled else { return }
            if case .exceededContextWindowSize? = error as? LanguageModelSession.GenerationError, !source.isCompact {
                phase = .thinking
                return await answer(AskFacts(play: source.play, isCompact: true), topic: topic)
            }
            headline = ""
            steps = []
            phase = .failed(Self.message(error))
        }
    }

    private static func message(_ error: Error) -> String {
        switch error as? LanguageModelSession.GenerationError {
        case .guardrailViolation?, .refusal?: return ui("The model on this iPhone will not answer that.")
        case .assetsUnavailable?: return ui("Apple Intelligence is still getting ready. Try again in a few minutes.")
        case .unsupportedLanguageOrLocale?: return ui("The model on this iPhone does not know that language. Ask in English.")
        case .exceededContextWindowSize?: return ui("That was too much for the model on this iPhone. Ask something shorter.")
        case .rateLimited?, .concurrentRequests?: return ui("The model on this iPhone is busy. Try again in a minute.")
        default: return ui("The model on this iPhone could not answer that.")
        }
    }
}
