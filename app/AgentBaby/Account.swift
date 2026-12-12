import Security
import SwiftUI

@MainActor @Observable
final class Account {
    private struct Tokens: Decodable {
        let AccessToken: String
        let RefreshToken: String?
        let ExpiresIn: Int
    }

    private struct Reply: Decodable {
        let AuthenticationResult: Tokens?
        let ChallengeName: String?
        let Session: String?
        let ChallengeParameters: [String: String]?
    }

    private struct ErrorReply: Decodable {
        let __type: String?
        let code: String?
    }

    private enum Action: String {
        case signUp = "SignUp"
        case confirm = "ConfirmSignUp"
        case resend = "ResendConfirmationCode"
        case authenticate = "InitiateAuth"
        case challenge = "RespondToAuthChallenge"
    }

    private static let clientID = "7d6l5rgl73l1ifgec9iog4ksd"
    static let minimumPasswordLength = 8
    private static let endpoint = URL(string: "https://cognito-idp.us-west-2.amazonaws.com/")!
    private let session = URLSession(configuration: .ephemeral)
    private let keychain: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.agentbaby.account",
        kSecAttrAccount as String: "dev-refresh-\(Account.clientID)"
    ]
    private var current: (token: String, expires: Date)?
    private var generation = UUID()
    private(set) var signedIn = false

    enum Failure: LocalizedError {
        case rejected(String), signupUnavailable, incomplete, storage, signedOut
        var errorDescription: String? {
            switch self {
            case .rejected("NotAuthorizedException"): "Check your username and password, or sign in again."
            case .rejected("CodeMismatchException"), .rejected("ExpiredCodeException"): "The verification code is incorrect or expired."
            case .rejected("InvalidPasswordException"): "Use at least 8 characters, including an uppercase letter, a lowercase letter, a number, and a symbol."
            case .rejected("UsernameExistsException"): "That username is already in use."
            case .rejected("UserNotConfirmedException"): "Verify your email to finish creating your account."
            case .rejected("ResourceNotFoundException"): "This build’s account service is unavailable. Update AgentBaby and try again."
            case .rejected("LimitExceededException"), .rejected("TooManyRequestsException"):
                "The account service is busy. Wait a few minutes before trying again."
            case .signupUnavailable: "Sign-up is unavailable right now. You can still sign in to an existing account."
            case .rejected: "Cognito could not complete the request. Try again."
            case .incomplete: "This account requires an authentication step the app cannot complete."
            case .storage: "The device could not save your session securely."
            case .signedOut: "Sign in to continue."
            }
        }
    }

    init() { signedIn = refreshToken() != nil }

    func signUp(username: String, email: String, password: String) async throws {
        guard password.count >= Self.minimumPasswordLength else { throw Failure.rejected("InvalidPasswordException") }
        _ = try await call(.signUp, operation: .accountSignUp, ["Username": username, "Password": password,
                                      "UserAttributes": [["Name": "email", "Value": email]]])
    }

    func confirm(username: String, code: String) async throws {
        _ = try await call(.confirm, operation: .accountConfirm, ["Username": username, "ConfirmationCode": code])
    }

    func resend(username: String) async throws {
        _ = try await call(.resend, operation: .accountResend, ["Username": username])
    }

    func signIn(username: String, password: String) async throws -> String? {
        let attempt = generation
        let span = HealthDiagnostics.begin(.accountSignIn)
        let reply = try await authenticate("USER_PASSWORD_AUTH", ["USERNAME": username, "PASSWORD": password], observing: span)
        try verifyGeneration(attempt, observing: span)
        if reply.ChallengeName == "NEW_PASSWORD_REQUIRED", let challenge = reply.Session {
            return challenge
        }
        try accept(reply.AuthenticationResult, observing: span)
        return nil
    }

    func changeTemporaryPassword(username: String, password: String, challenge: String) async throws {
        let attempt = generation
        let span = HealthDiagnostics.begin(.accountChallenge)
        let data = try await call(.challenge, observing: span, [
            "ChallengeName": "NEW_PASSWORD_REQUIRED", "Session": challenge,
            "ChallengeResponses": ["USERNAME": username, "NEW_PASSWORD": password]
        ])
        try verifyGeneration(attempt, observing: span)
        let reply = try span.measure(.verify) { try JSONDecoder().decode(Reply.self, from: data) }
        try accept(reply.AuthenticationResult, observing: span)
    }

    func accessToken() async throws -> String {
        if let current, current.expires.timeIntervalSinceNow > 45 { return current.token }
        let span = HealthDiagnostics.begin(.accountRefresh)
        guard let refresh = refreshToken(observing: span) else { throw Failure.signedOut }
        let attempt = generation
        do {
            let reply = try await authenticate("REFRESH_TOKEN_AUTH", ["REFRESH_TOKEN": refresh], observing: span)
            try verifyGeneration(attempt, observing: span)
            try accept(reply.AuthenticationResult, observing: span)
            guard let current else { throw Failure.incomplete }
            return current.token
        } catch Failure.rejected("NotAuthorizedException") {
            if attempt == generation { signOut() }
            throw Failure.signedOut
        }
    }

    func signOut() {
        generation = UUID()
        let span = HealthDiagnostics.begin(.keychain)
        let started = ContinuousClock.now
        let status = SecItemDelete(keychain as CFDictionary)
        Self.recordKeychain(status, stage: .keychainDelete, started: started, observing: span)
        current = nil
        signedIn = false
    }

    private func verifyGeneration(_ attempt: UUID, observing span: HealthDiagnostics.Span) throws {
        guard attempt == generation else {
            span.record(.finished, .discarded)
            throw CancellationError()
        }
    }

    private func authenticate(_ flow: String, _ parameters: [String: String], observing span: HealthDiagnostics.Span) async throws -> Reply {
        let data = try await call(.authenticate, observing: span, ["AuthFlow": flow, "AuthParameters": parameters])
        return try span.measure(.verify) { try JSONDecoder().decode(Reply.self, from: data) }
    }

    private func call(_ action: Action, operation: HealthDiagnostics.Operation, _ parameters: [String: Any]) async throws -> Data {
        try await call(action, observing: HealthDiagnostics.begin(operation), parameters)
    }

    private func call(_ action: Action, observing span: HealthDiagnostics.Span, _ parameters: [String: Any]) async throws -> Data {
        var body = parameters
        body["ClientId"] = Self.clientID
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-amz-json-1.1", forHTTPHeaderField: "Content-Type")
        request.setValue("AWSCognitoIdentityProviderService." + action.rawValue, forHTTPHeaderField: "X-Amz-Target")
        request.httpBody = try span.measure(.verify) { try JSONSerialization.data(withJSONObject: body) }
        let start = ContinuousClock.now
        span.record(.attempt, .started, attempt: 1)
        let (data, response): (Data, URLResponse)
        do {
            try Task.checkCancellation()
            #if DEBUG
            (data, response) = try await DebugActivity.send(request, using: session, accountAction: action.rawValue)
            #else
            (data, response) = try await session.data(for: request)
            #endif
            try Task.checkCancellation()
        } catch {
            let failure = HealthDiagnostics.Failure.classify(error)
            span.record(.attempt, failure.kind == .cancellation ? .cancelled : .failed, since: start, failure: failure, attempt: 1)
            throw error
        }
        let status = (response as? HTTPURLResponse)?.statusCode
        guard status == 200 else {
            let error = try? JSONDecoder().decode(ErrorReply.self, from: data)
            let type = (error?.__type ?? error?.code)?.split(separator: "#").last.map(String.init) ?? ""
            let failure = HealthDiagnostics.Failure(kind: status == nil ? .invalidResponse : .cognito(type))
            span.record(.response, .failed, since: start, failure: failure, status: status, attempt: 1)
            if action == .signUp, type == "NotAuthorizedException" { throw Failure.signupUnavailable }
            throw Failure.rejected(type)
        }
        span.record(.response, since: start, status: status, attempt: 1)
        return data
    }

    private func refreshToken(observing span: HealthDiagnostics.Span = HealthDiagnostics.begin(.keychain)) -> String? {
        var query = keychain
        query[kSecReturnData as String] = true
        var output: CFTypeRef?
        let started = ContinuousClock.now
        let status = SecItemCopyMatching(query as CFDictionary, &output)
        Self.recordKeychain(status, stage: .keychainRead, started: started, observing: span)
        guard status == errSecSuccess, let data = output as? Data,
              let value = String(data: data, encoding: .utf8) else {
            if status == errSecSuccess { span.record(.verify, .failed, failure: .init(kind: .decode)) }
            return nil
        }
        return value
    }

    private static func recordKeychain(_ status: OSStatus, stage: HealthDiagnostics.Stage, started: ContinuousClock.Instant,
                                       observing span: HealthDiagnostics.Span) {
        let outcome: HealthDiagnostics.Outcome = status == errSecSuccess ? .success : (status == errSecItemNotFound ? .empty : .failed)
        span.record(stage, outcome, since: started, failure: status == errSecSuccess ? nil : .init(kind: .keychain, code: Int(status)))
    }

    private func accept(_ tokens: Tokens?, observing span: HealthDiagnostics.Span) throws {
        guard let tokens else {
            span.record(.verify, .failed, failure: .init(kind: .invalidResponse))
            throw Failure.incomplete
        }
        if let refresh = tokens.RefreshToken {
            let values = [kSecValueData as String: Data(refresh.utf8)]
            let started = ContinuousClock.now
            let updated = SecItemUpdate(keychain as CFDictionary, values as CFDictionary)
            Self.recordKeychain(updated, stage: .keychainUpdate, started: started, observing: span)
            if updated == errSecItemNotFound {
                var item = keychain.merging(values) { _, new in new }
                item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                let started = ContinuousClock.now
                let added = SecItemAdd(item as CFDictionary, nil)
                Self.recordKeychain(added, stage: .keychainAdd, started: started, observing: span)
                guard added == errSecSuccess else { throw Failure.storage }
            } else if updated != errSecSuccess { throw Failure.storage }
        }
        current = (tokens.AccessToken, .now.addingTimeInterval(Double(tokens.ExpiresIn)))
        signedIn = true
        span.record(.finished)
    }
}

struct AccountView: View {
    private enum Step { case signIn, signUp, verify, replacePassword }
    let account: Account
    @State private var step = Step.signIn
    @State private var username = ""
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var challenge = ""
    @State private var message = ""
    @State private var busy = false

    var body: some View {
        Form {
            if account.signedIn {
                Text("Signed in")
                Button("Sign out") { account.signOut(); message = "" }
            } else {
                Section {
                    TextField("Username", text: $username).textContentType(.username)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .disabled(step == .verify || step == .replacePassword)
                    if step == .signUp {
                        TextField("Email", text: $email).keyboardType(.emailAddress)
                            .textContentType(.emailAddress).textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    if step == .verify {
                        TextField("Verification code", text: $code).textContentType(.oneTimeCode).keyboardType(.numberPad)
                    } else {
                        SecureField(step == .replacePassword ? "New password" : "Password", text: $password)
                            .textContentType(step == .signIn ? .password : .newPassword)
                    }
                    if step == .signUp || step == .replacePassword {
                        Text("Use 8 or more characters with upper- and lowercase letters, a number, and a symbol.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button(title) { run(submit) }
                        .disabled(username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  || (step == .verify ? code.isEmpty : password.isEmpty)
                                  || (step == .signUp && trimmedEmail.isEmpty)
                                  || ((step == .signUp || step == .replacePassword) && password.count < Account.minimumPasswordLength))
                    if step == .verify {
                        Button("Resend code") { run { try await account.resend(username: trimmedUsername); message = "Verification code sent." } }
                    }
                    Button(step == .signIn ? "Create an account" : "Back to sign in") {
                        step = step == .signIn ? .signUp : .signIn
                        password = ""
                        message = ""
                    }
                }.disabled(busy)
                if busy { ProgressView() }
            }
            if !message.isEmpty { Text(message) }
        }.navigationTitle("Account")
    }

    private var trimmedUsername: String { username.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var title: String {
        switch step {
        case .signIn: "Sign in"
        case .signUp: "Sign up"
        case .verify: "Verify email"
        case .replacePassword: "Set new password"
        }
    }

    @MainActor private func submit() async throws {
        switch step {
        case .signUp:
            try await account.signUp(username: trimmedUsername, email: trimmedEmail, password: password)
            password = ""
            step = .verify
            message = "Check your email for a verification code."
        case .verify:
            try await account.confirm(username: trimmedUsername, code: code.trimmingCharacters(in: .whitespacesAndNewlines))
            code = ""
            step = .signIn
            message = "Email verified. Sign in to continue."
        case .signIn:
            do {
                if let value = try await account.signIn(username: trimmedUsername, password: password) {
                    challenge = value
                    step = .replacePassword
                }
                password = ""
            } catch Account.Failure.rejected("UserNotConfirmedException") {
                password = ""
                step = .verify
                message = "Enter the verification code sent to your email."
            }
        case .replacePassword:
            try await account.changeTemporaryPassword(username: trimmedUsername, password: password, challenge: challenge)
            password = ""
            challenge = ""
            step = .signIn
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        busy = true
        message = ""
        Task { @MainActor in
            defer { busy = false }
            do { try await work() }
            catch let error as Account.Failure { message = error.localizedDescription }
            catch { message = "Could not reach the account service. Try again." }
        }
    }
}
