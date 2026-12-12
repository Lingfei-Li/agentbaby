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
                Section {
                    Text(failure).accessibilityIdentifier("apiTestingError")
                } header: {
                    DeveloperCopySectionHeader(title: "Error", identifier: "developerCopyAPIError") { failure }
                }
            }
            if let exchange {
                Section {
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
                        code(response.body.isEmpty ? AppLocalization.text("Empty response body") : response.body)
                            .accessibilityIdentifier("apiTestingResponse")
                        if !response.rawBody.isEmpty {
                            DeveloperCopyButton(title: "Copy response body", identifier: "developerCopyAPIResponseBody") { response.rawBody }
                        }
                        DisclosureGroup("Response headers") {
                            code(response.headers.isEmpty ? AppLocalization.text("No response headers") : response.headers)
                                .accessibilityIdentifier("apiTestingResponseHeaders")
                            if !response.headers.isEmpty {
                                DeveloperCopyButton(title: "Copy response headers", identifier: "developerCopyAPIResponseHeaders") { response.headers }
                            }
                        }
                    }
                } header: {
                    DeveloperCopySectionHeader(title: "Response", identifier: "developerCopyAPIResponse") { exchange.responseText }
                }
                Section {
                    code("\(exchange.request.method) \(exchange.request.url)")
                        .accessibilityIdentifier("apiTestingRequest")
                    code(exchange.request.body ?? AppLocalization.text("No request body"))
                        .accessibilityIdentifier("apiTestingRequestBody")
                    if let body = exchange.request.body {
                        DeveloperCopyButton(title: "Copy request body", identifier: "developerCopyAPIRequestBody") { body }
                    }
                    DisclosureGroup("Request headers") {
                        code(exchange.request.headers.isEmpty ? AppLocalization.text("No app-set request headers") : exchange.request.headers)
                            .accessibilityIdentifier("apiTestingRequestHeaders")
                        if !exchange.request.headers.isEmpty {
                            DeveloperCopyButton(title: "Copy request headers", identifier: "developerCopyAPIRequestHeaders") { exchange.request.headers }
                        }
                    }
                } header: {
                    DeveloperCopySectionHeader(title: "Request", identifier: "developerCopyAPIRequest") { exchange.requestText }
                }
            }
        }
        .navigationTitle("API Testing")
        .developerCopyAll { DeveloperTextSection.document(copySections) }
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
            Section {
                field(.region, text: $region)
                field(.locale, text: $locale)
            } header: {
                DeveloperCopySectionHeader(title: "Required", identifier: "developerCopyAPIRequired") { requiredParameters }
            }
        case .guide:
            Section {
                Picker("topic", selection: $topic) {
                    ForEach(DevAPITestRequest.Topic.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .frame(minHeight: 48)
                LabeledContent("schemaVersion", value: "1")
            } header: {
                DeveloperCopySectionHeader(title: "Required", identifier: "developerCopyAPIRequired") { requiredParameters }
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
                DeveloperCopySectionHeader(title: "Required", identifier: "developerCopyAPIRequired") { requiredParameters }
            } footer: {
                Text("Use synthetic or public input. Generate a new turn ID when changing the prompt or model.")
            }
            Section {
                Picker("model", selection: $model) {
                    Text("Server default").tag(DevAPITestRequest.Model.serverDefault)
                    ForEach([DevAPITestRequest.Model.deepSeek, .kimi], id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .frame(minHeight: 48)
            } header: {
                DeveloperCopySectionHeader(title: "Optional", identifier: "developerCopyAPIOptional") { optionalParameters }
            }
        }
    }

    private var requiredParameters: String {
        switch endpoint {
        case .health, .profile: AppLocalization.text("This endpoint has no request parameters.")
        case .manifest: "region: \(region)\nlocale: \(locale)"
        case .guide: "topic: \(topic.rawValue)\nschemaVersion: 1"
        case .turn: "turnId: \(turnID)\ninput: \(input)"
        }
    }

    private var optionalParameters: String {
        let selection = model == .serverDefault ? AppLocalization.text("Server default") : model.rawValue
        return "model: \(selection)"
    }

    private var copySections: [DeveloperTextSection] {
        var sections = [
            DeveloperTextSection(title: AppLocalization.text("Endpoint"), text: "\(AppLocalization.text(endpoint.label))\n\(endpoint.method) \(endpoint.rawValue)"),
            DeveloperTextSection(title: AppLocalization.text("Parameters"), text: requiredParameters)
        ]
        if endpoint == .turn { sections.append(.init(title: AppLocalization.text("Optional"), text: optionalParameters)) }
        if let failure { sections.append(.init(title: AppLocalization.text("Error"), text: failure)) }
        if let exchange {
            sections.append(.init(title: AppLocalization.text("Response"), text: exchange.responseText))
            sections.append(.init(title: AppLocalization.text("Request"), text: exchange.requestText))
        }
        return sections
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
                failure = AppLocalization.text("Could not complete the request. Check your connection and try again.")
            }
        } catch {
            guard !Task.isCancelled, active?.id == invocation.id else { return }
            switch error {
            case let validation as DevAPITestRequest.Validation:
                failure = validation.localizedDescription
            case DevPipError.missingToken, Account.Failure.signedOut:
                failure = AppLocalization.text("Sign in under Settings → Account and try again.")
            default:
                failure = AppLocalization.text("Could not complete the request. Check your connection and try again.")
            }
        }
        active = nil
    }
}
#endif
