import Foundation

/// The app-help library contains product instructions. Clinical content has a separate release gate.
enum PipAppHelp {
    enum Topic: String, Codable, CaseIterable, Sendable {
        case track = "track_overview"
        case draft = "draft_confirmation"
    }

    struct Document: Sendable {
        let title: String
        let text: String
        let source: String

        var observation: String { "\(title)\n\(text)\nSource: \(source)" }
    }

    static func local(_ topic: Topic) -> Document {
        switch topic {
        case .track:
            Document(
                title: String(localized: "Recording care in Chat"),
                text: String(localized: "In Chat, type what happened or use capture to show or tell me. Timeline shows the care entries you save."),
                source: String(localized: "AgentBaby app help")
            )
        case .draft:
            Document(
                title: String(localized: "Reviewing and confirming a draft"),
                text: String(localized: "Tap Review draft in Chat. Check or edit the details, then tap Confirm entry or Confirm all entries to save."),
                source: String(localized: "AgentBaby app help")
            )
        }
    }

    /// A caller supplies a dev access token only after the user has enabled online app help.
    /// The network path receives a fixed topic. It accepts only reply IDs for that topic.
    static func resolve(_ topic: Topic, accessToken: String? = nil) async throws -> Document {
        try Task.checkCancellation()
        #if DEBUG
        if let accessToken, !accessToken.isEmpty {
            return try await developerHelp(topic, accessToken: accessToken)
        }
        #endif
        return local(topic)
    }

    #if DEBUG
    static func developerHelp(_ topic: Topic, accessToken: String, api: DevPipAPI = .tester) async throws -> Document {
        let testTopic: DevAPITestRequest.Topic = topic == .track ? .track : .draft
        let result = try? await api.invoke(.guide(testTopic), token: accessToken)
        try Task.checkCancellation()
        if let response = result?.response, response.status == 200,
           let document = developerDocument(topic, data: Data(response.rawBody.utf8)) {
            return document
        }
        return local(topic)
    }

    private static func developerDocument(_ topic: Topic, data: Data) -> Document? {
        struct Selection: Decodable {
            let schemaVersion: Int
            let replyId: String
        }
        guard data.count <= 2_048, let selection = try? JSONDecoder().decode(Selection.self, from: data),
              selection.schemaVersion == 1 else { return nil }

        let text: String
        switch (topic, selection.replyId) {
        case (.track, "track_capture"):
            text = String(localized: "In Chat, use the camera, voice, or text to show or tell me what happened.")
        case (.track, "track_review"):
            text = String(localized: "Open Chat to show or tell me what happened. If I offer a draft, review its details before confirming.")
        case (.draft, "draft_review"):
            text = String(localized: "Tap Review draft in Chat. Check the details, then tap Confirm entry or Confirm all entries to save.")
        case (.draft, "draft_edit"):
            text = String(localized: "Tap Review draft in Chat to edit the details before confirming the entry.")
        default:
            return nil
        }
        return Document(title: local(topic).title, text: text, source: String(localized: "AgentBaby app help API"))
    }
    #endif
}
