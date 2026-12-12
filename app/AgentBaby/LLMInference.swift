import Foundation

/// A model adapter must enforce the requested output grammar or throw.
protocol LLMInference: Sendable {
    var prefersSeparateToolArguments: Bool { get }
    func generate(_ request: LLMRequest) async throws -> String
}

extension LLMInference {
    var prefersSeparateToolArguments: Bool { false }
}

struct LLMRequest: Sendable {
    struct Message: Sendable {
        enum Role: Sendable { case user, assistant }

        let role: Role
        let text: String
    }

    let stage: String
    let instructions: String
    let messages: [Message]
    let maxOutputTokens: Int
    let grammar: String
}
