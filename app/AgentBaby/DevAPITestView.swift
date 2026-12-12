#if DEBUG
import SwiftUI

struct DevAPITestView: View {
    let account: Account

    private enum Field: String { case region, locale, turnID = "turnId", input }

    private struct Invocation: Identifiable {
        let id = UUID()
        let request: DevAPITestRequest
    }

    @State private var endpoint = DevAPITestEndpoint.health
    @State private var region = "US"
    @State private var locale = "en-US"
    @State private var topic = DevAPITestRequest.Topic.track
    @State private var turnID = UUID().uuidString.lowercased()
    @State private var input = SyntheticPipTurn.fixture
    @State private var model = DevAPITestRequest.Model.serverDefault
    @State private var active: Invocation?
    @State private var exchange: DevAPITestExchange?
    @State private var failure: String?
    @FocusState private var focusedField: Field?

    private var localToken: String { ProcessInfo.processInfo.environment["AGENTBABY_DEV_ACCESS_TOKEN"] ?? "" }
    private var needsSignIn: Bool { endpoint.requiresSignIn && !account.signedIn && localToken.isEmpty }

    var body: some View {
        Form {
            Section {
                Picker("Endpoint", selection: $endpoint) {
                    ForEach(DevAPITestEndpoint.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityValue(Text(endpoint.label))
                .accessibilityIdentifier("apiTestingEndpoint")
                .frame(minHeight: 48)
                Text("\(endpoint.method) \(endpoint.rawValue)")
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
            }
            .disabled(active != nil)

            parameters.disabled(active != nil)

            Section {
                if active != nil {
                    ProgressView("Sending request…")
                    Button("Cancel") { active = nil }.frame(minHeight: 48)
                } else {
                    Button("Send request") {
                        focusedField = nil
                        exchange = nil
                        failure = nil
                        active = Invocation(request: request)
                    }
                    .disabled(needsSignIn)
                    .frame(minHeight: 48)
                }
                if needsSignIn {
                    Text("Sign in under Settings → Account to send this request.")
                        .foregroundStyle(.secondary)
                }
            }

            if let failure {
                Section { Text(failure).accessibilityIdentifier("apiTestingError") }
            }
            if let exchange {
                Section("Response") {
                    LabeledContent("Total response time") {
                        Text("\(exchange.elapsedMilliseconds) ms")
                            .accessibilityIdentifier("apiTestingDuration")
                    }
                    if let response = exchange.response {
                        Text("HTTP \(response.status)")
                            .font(.headline)
                            .accessibilityIdentifier("apiTestingStatus")
                        if let retryAfter = response.retryAfter {
                            LabeledContent("Retry-After", value: retryAfter)
                        }
                        code(response.body.isEmpty ? String(localized: "Empty response body") : response.body)
                            .accessibilityIdentifier("apiTestingResponse")
                        DisclosureGroup("Response headers") {
                            code(response.headers.isEmpty ? String(localized: "No response headers") : response.headers)
                                .accessibilityIdentifier("apiTestingResponseHeaders")
                        }
                    }
                }
                Section("Request") {
                    code("\(exchange.request.method) \(exchange.request.url)")
                        .accessibilityIdentifier("apiTestingRequest")
                    code(exchange.request.body ?? String(localized: "No request body"))
                        .accessibilityIdentifier("apiTestingRequestBody")
                    DisclosureGroup("Request headers") {
                        code(exchange.request.headers.isEmpty ? String(localized: "No app-set request headers") : exchange.request.headers)
                            .accessibilityIdentifier("apiTestingRequestHeaders")
                    }
                }
            }
        }
        .navigationTitle("API Testing")
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: endpoint) { _, _ in
            exchange = nil
            failure = nil
        }
        .onDisappear { active = nil }
        .task(id: active?.id) {
            guard let invocation = active else { return }
            await send(invocation)
        }
    }

    @ViewBuilder private var parameters: some View {
        switch endpoint {
        case .health, .profile:
            Section("Parameters") {
                Text("This endpoint has no request parameters.").foregroundStyle(.secondary)
            }
        case .manifest:
            Section("Required") {
                field(.region, text: $region)
                field(.locale, text: $locale)
            }
        case .guide:
            Section("Required") {
                Picker("topic", selection: $topic) {
                    ForEach(DevAPITestRequest.Topic.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .frame(minHeight: 48)
                LabeledContent("schemaVersion", value: "1")
            }
        case .turn:
            Section {
                field(.turnID, text: $turnID)
                Button("Generate turn ID") { turnID = UUID().uuidString.lowercased() }
                    .frame(minHeight: 48)
                TextField("Prompt or JSON", text: $input, axis: .vertical)
                    .accessibilityIdentifier("apiTesting-input")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .input)
                    .font(.body.monospaced())
                    .lineLimit(2...6)
                    .frame(minHeight: 48)
            } header: {
                Text("Required")
            } footer: {
                Text("Use synthetic or public input. Generate a new turn ID when changing the prompt or model.")
            }
            Section("Optional") {
                Picker("model", selection: $model) {
                    Text("Server default").tag(DevAPITestRequest.Model.serverDefault)
                    ForEach([DevAPITestRequest.Model.deepSeek, .kimi], id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .frame(minHeight: 48)
            }
        }
    }

    private func code(_ content: String) -> some View {
        Text(verbatim: content)
            .font(.footnote.monospaced())
            .textSelection(.enabled)
    }

    private func field(_ field: Field, text: Binding<String>) -> some View {
        LabeledContent(field.rawValue) {
            TextField(field.rawValue, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: field)
                .submitLabel(.done)
                .onSubmit { focusedField = nil }
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier("apiTesting-\(field.rawValue)")
        }
        .frame(minHeight: 48)
    }

    private var request: DevAPITestRequest {
        switch endpoint {
        case .health: .health
        case .manifest: .manifest(region: region, locale: locale)
        case .profile: .profile
        case .guide: .guide(topic)
        case .turn: .turn(id: turnID, input: input, model: model)
        }
    }

    private func send(_ invocation: Invocation) async {
        let logSession = DebugActivity.shared.session
        do {
            let token = if !invocation.request.endpoint.requiresSignIn { "" }
                else if account.signedIn { try await account.accessToken() }
                else { localToken }
            let result = try await DevPipAPI.tester.invoke(invocation.request, token: token)
            guard !Task.isCancelled, active?.id == invocation.id else { return }
            exchange = result
            DebugActivity.shared.record(result, session: logSession)
            if result.response == nil {
                failure = String(localized: "Could not complete the request. Check your connection and try again.")
            }
        } catch {
            guard !Task.isCancelled, active?.id == invocation.id else { return }
            switch error {
            case let validation as DevAPITestRequest.Validation:
                failure = validation.localizedDescription
            case DevPipError.missingToken, Account.Failure.signedOut:
                failure = String(localized: "Sign in under Settings → Account and try again.")
            default:
                failure = String(localized: "Could not complete the request. Check your connection and try again.")
            }
        }
        active = nil
    }
}
#endif
