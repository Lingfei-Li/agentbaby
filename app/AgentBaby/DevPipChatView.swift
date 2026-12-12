#if DEBUG
import SwiftUI

struct DevPipChatView: View {
    let account: Account
    let model: DevAPITestRequest.Model
    let modelLabel: LocalizedStringResource

    private struct Request: Identifiable {
        let id = UUID()
        let turn: SyntheticPipTurn
    }

    @State private var prompt = ""
    @State private var active: Request?
    @State private var previous: SyntheticPipTurn?
    @State private var response = ""
    @State private var retryAt = Date.distantPast
    @FocusState private var editing: Bool

    private var submitted: String { prompt.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                TextField("Synthetic prompt", text: $prompt, axis: .vertical)
                    .lineLimit(2...5).focused($editing)
                    .accessibilityIdentifier("apiTestPrompt")
                    .disabled(!account.signedIn || active != nil)
                TimelineView(.periodic(from: .now, by: 1)) { clock in
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Send test prompt", action: send)
                            .disabled(submitted.isEmpty)
                            .background { KeyboardDismissalExclusion() }
                        if let previous, previous.expiresAt > clock.date {
                            Button("Retry same prompt") { start(previous) }
                        }
                    }
                    .buttonStyle(.borderless)
                    .disabled(!account.signedIn || active != nil || clock.date < retryAt)
                }
            } header: {
                Text(modelLabel)
            } footer: {
                Text("Send synthetic prompts to the dev API. Use SmolLM2 for private care chat.")
            }
            if !account.signedIn {
                Text("Sign in under Settings → Account to send a test prompt.")
            }
            if active != nil {
                Button("Cancel", action: cancel)
            }
            if !response.isEmpty {
                Section {
                    if let previous { Text(verbatim: previous.input) }
                    Text(verbatim: response).accessibilityIdentifier("apiTestReply")
                }
            }
        }
        .navigationTitle("API test chat")
        .modifier(ThemedPage())
        .onDisappear(perform: cancel)
        .task(id: active?.id) {
            if let active { await run(active) }
        }
    }

    private func send() {
        guard canStart, !submitted.isEmpty else { return }
        do {
            let turn = try SyntheticPipTurn(input: submitted, model: model)
            start(turn)
            prompt = ""
        } catch {
            response = "Could not prepare the test prompt. Try a shorter prompt."
        }
    }

    private var canStart: Bool { account.signedIn && active == nil && Date.now >= retryAt }

    private func start(_ turn: SyntheticPipTurn) {
        guard canStart else { return }
        editing = false
        previous = turn
        response = "Waiting for the dev gateway…"
        active = Request(turn: turn)
    }

    private func cancel() {
        guard active != nil else { return }
        active = nil
        response = "Stopped waiting."
    }

    @MainActor private func run(_ request: Request) async {
        let message: String
        var delay: TimeInterval?
        do {
            let token = try await account.accessToken()
            let result = try await PipTraceLog.shared.runSynthetic(request.turn, source: "API test chat") {
                try await DevPipAPI().run(request.turn, token: token)
            }
            switch result {
            case .completed(let output): message = output
            case .pending: message = "The turn is still running. Retry the same prompt to check."
            }
        } catch let DevPipError.service(status, code, retryAfter) {
            if status == 429 { delay = retryAfter ?? 1 }
            message = "Dev gateway returned HTTP \(status)" + (code.map { " (\($0))" } ?? "") + "."
        } catch DevPipError.expired {
            message = "The turn expired. Send a new prompt."
        } catch {
            message = account.signedIn ? "Could not complete the API request." : "Sign in under Settings → Account and try again."
        }
        guard !Task.isCancelled, active?.id == request.id else { return }
        if let delay, delay.isFinite, delay > 0 { retryAt = Date().addingTimeInterval(delay) }
        response = message
        active = nil
    }
}
#endif
