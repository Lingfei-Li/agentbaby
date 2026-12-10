import Foundation

/// Only conversation data crosses this boundary. The provider cannot mutate care state.
protocol PipReplyProvider: Sendable {
    func reply(to request: PipRequest) async throws -> PipReply
}

struct PipRequest: Sendable {
    struct Turn: Sendable {
        enum Role: Sendable { case caregiver, pip }
        let role: Role
        let text: String
    }
    let conversation: [Turn]
    let availableLookups: [PipLookup]
    let draftSummary: String?
}

enum PipLookup: String, CaseIterable, Sendable {
    case latestFeed, latestBottle, latestNursing, latestDiaper, latestNap, latestEvent
    case upcomingCheckIns, nextStep, babyName, routine, careTeam
}

enum PipReply: Sendable {
    case lookup(PipLookup)
    case message(String)
}

#if DEBUG
struct UnavailablePipModel: PipReplyProvider {
    func reply(to request: PipRequest) async throws -> PipReply {
        throw CocoaError(.featureUnsupported)
    }
}
#endif
