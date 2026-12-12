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
            Section {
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
                            catch { status = AppLocalization.text("Could not prepare the sample.") }
                        }
                        .disabled(sampleIdentity == nil)
                        if let previous, previous.turn.expiresAt > clock.date {
                            Button("Retry same sample") { start(.run(previous)) }
                        }
                    }
                    .buttonStyle(.borderless)
                    .disabled(active != nil || clock.date < retryAt)
                }
            } header: {
                DeveloperCopySectionHeader(title: "Synthetic Pip turn", identifier: "developerCopySyntheticTurn") { sampleText }
            }
            if active != nil {
                Button("Cancel") { active = nil; status = AppLocalization.text("Stopped waiting.") }
            }
            if !status.isEmpty {
                Section {
                    Text(status)
                } header: {
                    DeveloperCopySectionHeader(title: "Result", identifier: "developerCopySyntheticResult") { status }
                }
            }
        }
        .navigationTitle("Dev API").modifier(ThemedPage())
        .developerCopyAll {
            var sections = [DeveloperTextSection(title: AppLocalization.text("Synthetic Pip turn"), text: sampleText)]
            if !status.isEmpty { sections.append(.init(title: AppLocalization.text("Result"), text: status)) }
            return DeveloperTextSection.document(sections)
        }
        .onDisappear { active = nil }
        .task(id: active?.id) {
            guard let request = active else { return }
            await perform(request)
        }
    }

    private var sampleText: String {
        var lines = [SyntheticPipTurn.fixture]
        if !AppleGuestAppAttest.isSupported {
            lines.append(AppLocalization.text("Guest samples require App Attest on an iPhone. Local Pip is available."))
        } else if signedInIdentity != nil {
            lines.append(useGuest ? AppLocalization.text("Run as guest: On") : AppLocalization.text("Run as guest: Off"))
        } else {
            lines.append(AppLocalization.text("This sample runs as a guest."))
        }
        if let turnID = previous?.turn.id { lines.append("turnId: \(turnID)") }
        return lines.joined(separator: "\n")
    }

    private func start(_ action: Action) {
        if case let .run(sample) = action { previous = sample }
        status = AppLocalization.text("Waiting for the dev gateway…")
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
                message = AppLocalization.text("Dev gateway is healthy.")
            case .manifest:
                try await api.verifyManifest()
                message = AppLocalization.text("Verified the US English synthetic content bundle.")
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
                case .pending: message = AppLocalization.text("The sample is still running. Retry the same sample to check.")
                }
            }
        } catch let DevPipError.service(status, code, retryAfter) {
            switch status {
            case 429, 503:
                delay = retryAfter ?? 1
                message = AppLocalization.text("The dev gateway is busy. Try again later. Local Pip is available.")
            case 404:
                message = AppLocalization.text("This dev service is unavailable. Local Pip is available.")
            default:
                if let code {
                    message = AppLocalization.text("Dev gateway returned HTTP \(status) (\(code)).")
                } else {
                    message = AppLocalization.text("Dev gateway returned HTTP \(status).")
                }
            }
        } catch DevPipError.expired {
            message = AppLocalization.text("This sample expired. Start a new sample.")
        } catch {
            message = AppLocalization.text("Could not complete the cloud request. Local Pip is available.")
        }
        guard !Task.isCancelled, active?.id == request.id else { return }
        if let delay, delay.isFinite, delay > 0 { retryAt = Date().addingTimeInterval(delay) }
        status = message
        active = nil
    }
}
#endif
