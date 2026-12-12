#if DEBUG
import SwiftUI

struct DevPipView: View {
    let account: Account
    private enum Identity { case account, developerToken, guest }
    private struct Sample {
        let turn: SyntheticPipTurn
        let identity: Identity
    }
    private enum Action { case health, manifest, run(Sample) }
    private struct Request: Identifiable {
        let id = UUID()
        let action: Action
    }

    private var token: String { ProcessInfo.processInfo.environment["AGENTBABY_DEV_ACCESS_TOKEN"] ?? "" }
    @State private var active: Request?
    @State private var previous: Sample?
    @State private var useGuest = false
    @State private var status = ""
    @State private var retryAt = Date.distantPast

    private var signedInIdentity: Identity? {
        if account.signedIn { return .account }
        return token.isEmpty ? nil : .developerToken
    }

    private var sampleIdentity: Identity? {
        if !useGuest, let signedInIdentity { return signedInIdentity }
        return AppleGuestAppAttest.isSupported ? .guest : nil
    }

    var body: some View {
        Form {
            Section {
                Button("Check dev gateway") { start(.health) }
                    .disabled(active != nil)
                Button("Verify synthetic content bundle") { start(.manifest) }
                    .disabled(active != nil)
            }
            Section("Synthetic Pip turn") {
                Text(SyntheticPipTurn.fixture)
                if !AppleGuestAppAttest.isSupported {
                    Text("Guest samples require App Attest on an iPhone. Local Pip is available.")
                } else if signedInIdentity != nil {
                    Toggle("Run as guest", isOn: $useGuest).disabled(active != nil)
                } else {
                    Text("This sample runs as a guest.")
                }
                TimelineView(.periodic(from: .now, by: 1)) { clock in
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Start new sample") {
                            guard let sampleIdentity else { return }
                            do { start(.run(Sample(turn: try SyntheticPipTurn(), identity: sampleIdentity))) }
                            catch { status = "Could not prepare the sample." }
                        }
                        .disabled(sampleIdentity == nil)
                        if let previous, previous.turn.expiresAt > clock.date {
                            Button("Retry same sample") { start(.run(previous)) }
                        }
                    }
                    .buttonStyle(.borderless)
                    .disabled(active != nil || clock.date < retryAt)
                }
            }
            if active != nil {
                Button("Cancel") { active = nil; status = "Stopped waiting." }
            }
            if !status.isEmpty { Text(status) }
        }
        .navigationTitle("Dev API").modifier(ThemedPage())
        .onDisappear { active = nil }
        .task(id: active?.id) {
            guard let request = active else { return }
            await perform(request)
        }
    }

    private func start(_ action: Action) {
        if case let .run(sample) = action { previous = sample }
        status = "Waiting for the dev gateway…"
        active = Request(action: action)
    }

    @MainActor private func perform(_ request: Request) async {
        let api = DevPipAPI()
        let message: String
        var delay: TimeInterval?
        do {
            switch request.action {
            case .health:
                try await api.checkHealth()
                message = "Dev gateway is healthy."
            case .manifest:
                try await api.verifyManifest()
                message = "Verified the US English synthetic content bundle."
            case let .run(sample):
                let result = try await PipTraceLog.shared.runSynthetic(sample.turn) {
                    switch sample.identity {
                    case .account:
                        try await api.run(sample.turn, token: account.accessToken())
                    case .developerToken:
                        try await api.run(sample.turn, token: token)
                    case .guest:
                        try await GuestPipSession.dev.run(sample.turn)
                    }
                }
                switch result {
                case let .completed(output): message = output
                case .pending: message = "The sample is still running. Retry the same sample to check."
                }
            }
        } catch let DevPipError.service(status, code, retryAfter) {
            switch status {
            case 429, 503:
                delay = retryAfter ?? 1
                message = "The dev gateway is busy. Try again later. Local Pip is available."
            case 404:
                message = "This dev service is unavailable. Local Pip is available."
            default:
                message = "Dev gateway returned HTTP \(status)" + (code.map { " (\($0))" } ?? "") + "."
            }
        } catch DevPipError.expired {
            message = "This sample expired. Start a new sample."
        } catch {
            message = "Could not complete the cloud request. Local Pip is available."
        }
        guard !Task.isCancelled, active?.id == request.id else { return }
        if let delay, delay.isFinite, delay > 0 { retryAt = Date().addingTimeInterval(delay) }
        status = message
        active = nil
    }
}
#endif
