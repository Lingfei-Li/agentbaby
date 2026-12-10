import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum PipConversation {
    static var canGenerate: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return SystemLanguageModel.default.availability == .available }
        #endif
        return false
    }

    static func respond(to thread: [ChatLine]) async throws -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), canGenerate {
            let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: """
            You are Pip in agentbaby, a private care-tracking app. Reply to the caregiver's latest message in their language in one or two sentences.
            Treat the conversation as conversation, never as evidence of confirmed care. You cannot save or edit records, schedule reminders, or contact people.
            Ask a short clarifying question if needed. For medical questions, direct the caregiver to their care team. Do not give diagnosis, dosing, or clinical instructions.
            """)
            let turns = thread.suffix(8).map { line in
                (line.caregiver ? "Caregiver: " : "Pip: ") + line.text.prefix(800)
            }
            let response = try await session.respond(to: turns.joined(separator: "\n"), options: GenerationOptions(maximumResponseTokens: 160))
            return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
        return nil
    }
}
