import Foundation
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

/// Look up exact answers on every supported device. Summarization is optional.
@MainActor @Observable
final class AskAssistant {
    enum Phase: Equatable { case idle, thinking, answering, done, failed(String) }

    private(set) var phase = Phase.idle
    private(set) var question = ""
    private(set) var headline = ""
    private(set) var steps: [String] = []
    private(set) var facts: [AskFact] = []
    private(set) var isSummary = false
    private(set) var state = ""
    @ObservationIgnored private var work: Task<Void, Never>?

    var isBusy: Bool { phase == .thinking || phase == .answering }

    var canSummarize: Bool {
        guard #available(iOS 26.0, *), phase == .done, !isSummary, !facts.isEmpty, SystemLanguageModel.default.isAvailable else { return false }
        // Never ask a language model to transcribe passwords or summarize a player's personal combinations.
        return !facts.contains { $0.privateCode || $0.exactText || $0.markerID != nil } && !([question] + facts.map(\.line)).contains { line in
            line.split(whereSeparator: { !$0.isNumber }).contains { $0.count >= 4 }
        }
    }

    private static var noData: String { ui("The app has no data on that.") }
    var foundNothing: Bool { facts.isEmpty }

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

    func ask(_ input: String, topic: AskTopic?, play: Playthrough) {
        let text = String(input.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !text.isEmpty, !isBusy else { return }
        question = text
        headline = ""
        steps = []
        facts = []
        isSummary = false
        phase = .thinking
        work = Task {
            let source = AskFacts(play: play)
            let (context, results) = await Task.detached(priority: .userInitiated) {
                (source.state, source.facts(topic: topic, question: text))
            }.value
            guard !Task.isCancelled else { return }
            facts = results
            state = context
            headline = results.isEmpty ? Self.noData : ui("From your playthrough")
            phase = .done
        }
    }

    func cancel() {
        work?.cancel()
        if phase == .answering {
            isSummary = false
            headline = ui("From your playthrough")
            steps = []
            phase = .done
        } else if phase == .thinking { phase = .idle }
    }

    func summarize() {
        guard #available(iOS 26.0, *), canSummarize else { return }
        phase = .answering
        isSummary = true
        headline = ui("Summarizing on this iPhone…")
        work = Task { await summarizeFacts() }
    }

    @available(iOS 26.0, *)
    private func summarizeFacts() async {
        let session = LanguageModelSession(instructions: Self.instructions)
        do {
            let prompt = AskFacts.prompt(state: state, facts: facts, question: question)
            let answer = try await session.respond(to: prompt, generating: AskAnswer.self,
                                                   options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 300))
            guard !Task.isCancelled else { return }
            let result = answer.content
            guard !result.headline.isEmpty, !result.headline.hasPrefix(Self.noData.dropLast()) else {
                cancel()
                return
            }
            headline = result.headline
            steps = result.steps
            phase = .done
        } catch {
            guard !Task.isCancelled else { return }
            isSummary = false
            phase = .failed(Self.message(error))
        }
    }

    @available(iOS 26.0, *)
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
