#if DEBUG
import SwiftUI

struct DevPipView: View {
    let account: Account
    private enum Action { case health, manifest, run(SyntheticPipTurn) }
    private struct Request: Identifiable {
        let id = UUID()
        let action: Action
    }

    private var token: String { ProcessInfo.processInfo.environment["AGENTBABY_DEV_ACCESS_TOKEN"] ?? "" }
    @State private var active: Request?
    @State private var previous: SyntheticPipTurn?
    @State private var status = ""
    @State private var retryAt = Date.distantPast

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
                if token.isEmpty && !account.signedIn {
                    Text("Sign in under Settings → Account to run this sample.")
                }
                TimelineView(.periodic(from: .now, by: 1)) { clock in
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Start new sample") {
                            do { start(.run(try SyntheticPipTurn())) }
                            catch { status = "Could not prepare the sample." }
                        }
                        if let previous, previous.expiresAt > clock.date {
                            Button("Retry same sample") { start(.run(previous)) }
                        }
                    }
                    .buttonStyle(.borderless)
                    .disabled((token.isEmpty && !account.signedIn) || active != nil || clock.date < retryAt)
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
        if case let .run(turn) = action { previous = turn }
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
            case let .run(turn):
                let accessToken = account.signedIn ? try await account.accessToken() : token
                switch try await PipTraceLog.shared.runSynthetic(turn, using: api, token: accessToken) {
                case let .completed(output): message = output
                case .pending: message = "The sample is still running. Retry the same sample to check."
                }
            }
        } catch let DevPipError.service(status, code, retryAfter) {
            if status == 429 { delay = retryAfter }
            message = "Dev gateway returned HTTP \(status)" + (code.map { " (\($0))" } ?? "") + "."
        } catch DevPipError.expired {
            message = "This sample expired. Start a new sample."
        } catch {
            message = "Could not complete the request. Check your connection and try again."
        }
        guard !Task.isCancelled, active?.id == request.id else { return }
        if let delay, delay.isFinite, delay > 0 { retryAt = Date().addingTimeInterval(delay) }
        status = message
        active = nil
    }
}
#endif
