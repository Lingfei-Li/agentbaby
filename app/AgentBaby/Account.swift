import Amplify
import AuthenticationServices
import AWSCognitoAuthPlugin
import AWSPluginsCore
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
    }

    private struct ErrorReply: Decodable {
        let __type: String?
        let code: String?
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
    private enum SessionOwner { case legacy, amplify }

    static let appleSignInEnabled = Bundle.main.object(forInfoDictionaryKey: "AgentBabyAppleSignInEnabled") as? String == "YES"

    static let amplifyConfigured: Bool = {
        Amplify.Logging.logLevel = .none
        do {
            try Amplify.add(plugin: AWSCognitoAuthPlugin())
            try Amplify.configure()
            return true
        } catch {
            return false
        }
    }()

    private var owner: SessionOwner?
    private var current: (token: String, expires: Date)?
    private var generation = UUID()
    private var changingSession = false
    private(set) var restoring = false
    var signedIn: Bool { owner != nil }

    enum HostedProvider {
        case google, apple

        var provider: AuthProvider {
            switch self {
            case .google: .google
            case .apple: .apple
            }
        }

        var name: String {
            switch self {
            case .google: "Google"
            case .apple: "Apple"
            }
        }
    }

    enum Failure: LocalizedError {
        case rejected(String), signupUnavailable, incomplete, storage, signedOut
        case unavailable, hostedSignIn(HostedProvider), presentation(HostedProvider), partialSignOut, signOutFailed
        var errorDescription: String? { AppLocalization.text(description) }

        var description: LocalizedStringResource {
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
            case .unavailable: "Sign-in is unavailable in this build."
            case .hostedSignIn(let provider): "\(provider.name) sign-in couldn’t finish. Try again or sign in with your password."
            case .presentation(let provider): "Open Account again to continue with \(provider.name)."
            case .partialSignOut: "Signed out on this device. Some remote sign-out steps couldn’t finish."
            case .signOutFailed: "Couldn’t sign out. Try again."
            }
        }
    }

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") { return }
        #endif
        owner = refreshToken() == nil ? nil : .legacy
    }

    func restoreSession() async {
        guard Self.amplifyConfigured, owner == nil, !changingSession, !restoring else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") { return }
        #endif
        restoring = true
        defer { restoring = false }
        let span = HealthDiagnostics.begin(.accountRefresh)
        span.record(.start, .started)
        let attempt = generation
        do {
            _ = try await amplifyAccessToken()
            if attempt == generation && !Task.isCancelled {
                owner = .amplify
                span.record(.finished)
            } else {
                span.record(.finished, Task.isCancelled ? .cancelled : .discarded)
            }
        } catch {
            // Account stays usable as a guest while the stored session cannot be restored.
            let failure: HealthDiagnostics.Failure = error is Failure ? .init(kind: .authentication) : .classify(error)
            span.record(.finished, failure.kind == .cancellation ? .cancelled : .failed, failure: failure)
        }
    }

    func signUp(username: String, email: String, password: String) async throws {
        return try await Self.observe(.accountSignUp) {
            guard password.count >= Self.minimumPasswordLength else { throw Failure.rejected("InvalidPasswordException") }
            _ = try await call("SignUp", ["Username": username, "Password": password,
                                          "UserAttributes": [["Name": "email", "Value": email]]])
        }
    }

    func confirm(username: String, code: String) async throws {
        return try await Self.observe(.accountConfirm) {
            _ = try await call("ConfirmSignUp", ["Username": username, "ConfirmationCode": code])
        }
    }

    func resend(username: String) async throws {
        return try await Self.observe(.accountResend) {
            _ = try await call("ResendConfirmationCode", ["Username": username])
        }
    }

    /// Return true when Cognito requires a replacement for a temporary password.
    func signIn(username: String, password: String) async throws -> Bool {
        return try await Self.observe(.accountSignIn) {
            let attempt = try beginSignIn()
            defer { changingSession = false }
            do {
                let result = try await Amplify.Auth.signIn(username: username, password: password)
                if result.isSignedIn {
                    try await finishSignIn(attempt)
                    return false
                }
                switch result.nextStep {
                case .confirmSignInWithNewPassword:
                    return true
                case .confirmSignUp:
                    throw Failure.rejected("UserNotConfirmedException")
                default:
                    throw Failure.incomplete
                }
            } catch let error as AuthError {
                throw passwordFailure(error)
            }
        }
    }

    func changeTemporaryPassword(_ password: String) async throws {
        return try await Self.observe(.accountChallenge) {
            let attempt = try beginSignIn()
            defer { changingSession = false }
            do {
                let result = try await Amplify.Auth.confirmSignIn(challengeResponse: password)
                guard result.isSignedIn else { throw Failure.incomplete }
                try await finishSignIn(attempt)
            } catch let error as AuthError {
                throw passwordFailure(error)
            }
        }
    }

    func signInWithHostedProvider(_ provider: HostedProvider, from window: UIWindow) async throws {
        var completion = HealthDiagnostics.Outcome.success
        return try await Self.observe(.accountSignIn, outcome: { completion }) {
            if provider == .apple && !Self.appleSignInEnabled { throw Failure.unavailable }
            let attempt = try beginSignIn()
            defer { changingSession = false }
            do {
                let result = try await Amplify.Auth.signInWithWebUI(
                    for: provider.provider, presentationAnchor: window, options: .preferPrivateSession()
                )
                guard result.isSignedIn else { throw Failure.hostedSignIn(provider) }
                try await finishSignIn(attempt)
            } catch let error as AuthError {
                if let code = error.underlyingError as? AWSCognitoAuthError, case .userCancelled = code { completion = .cancelled; return }
                if (error.underlyingError as? ASWebAuthenticationSessionError)?.code == .canceledLogin { completion = .cancelled; return }
                throw Failure.hostedSignIn(provider)
            }
        }
    }

    func accessToken() async throws -> String {
        return try await Self.observe(.accountRefresh) {
            guard !changingSession, let owner else { throw Failure.signedOut }
            let attempt = generation
            switch owner {
            case .amplify:
                do {
                    let token = try await amplifyAccessToken()
                    guard attempt == generation else { throw CancellationError() }
                    return token
                } catch Failure.signedOut {
                    if attempt == generation { self.owner = nil }
                    throw Failure.signedOut
                }
            case .legacy:
                if let current, current.expires.timeIntervalSinceNow > 45 { return current.token }
                guard let refresh = refreshToken() else { throw Failure.signedOut }
                do {
                    let reply = try await authenticate("REFRESH_TOKEN_AUTH", ["REFRESH_TOKEN": refresh])
                    guard attempt == generation else { throw CancellationError() }
                    try acceptLegacyRefresh(reply.AuthenticationResult)
                    guard let current else { throw Failure.incomplete }
                    return current.token
                } catch Failure.rejected("NotAuthorizedException") {
                    if attempt == generation {
                        try deleteLegacyRefreshToken()
                        current = nil
                        self.owner = nil
                    }
                    throw Failure.signedOut
                }
            }
        }
    }

    func signOut(from window: UIWindow?) async throws {
        return try await Self.observe(.accountSignOut) {
            guard !changingSession, let owner else { return }
            generation = UUID()
            changingSession = true
            defer { changingSession = false }
            current = nil
            switch owner {
            case .legacy:
                try deleteLegacyRefreshToken()
                self.owner = nil
            case .amplify:
                let result = await Amplify.Auth.signOut(options: .init(presentationAnchor: window))
                guard let result = result as? AWSCognitoSignOutResult else { throw Failure.signOutFailed }
                switch result {
                case .complete:
                    self.owner = nil
                case .partial:
                    self.owner = nil
                    throw Failure.partialSignOut
                case .failed:
                    throw Failure.signOutFailed
                }
            }
        }
    }

    private func beginSignIn() throws -> UUID {
        guard Self.amplifyConfigured else { throw Failure.unavailable }
        guard !changingSession, !restoring, owner == nil else { throw Failure.incomplete }
        changingSession = true
        generation = UUID()
        return generation
    }

    private func finishSignIn(_ attempt: UUID) async throws {
        do {
            _ = try await amplifyAccessToken()
            guard attempt == generation else { throw CancellationError() }
            try deleteLegacyRefreshToken()
            current = nil
            owner = .amplify
        } catch {
            // Clear any partial SDK session before allowing another sign-in attempt.
            _ = await Amplify.Auth.signOut()
            throw error
        }
    }

    private func amplifyAccessToken() async throws -> String {
        do {
            let session = try await Amplify.Auth.fetchAuthSession()
            guard session.isSignedIn else { throw Failure.signedOut }
            guard let provider = session as? AuthCognitoTokensProvider else { throw Failure.incomplete }
            let token = try provider.getCognitoTokens().get().accessToken
            guard !token.isEmpty else { throw Failure.incomplete }
            return token
        } catch AuthError.sessionExpired {
            throw Failure.signedOut
        } catch AuthError.signedOut {
            throw Failure.signedOut
        }
    }

    private func passwordFailure(_ error: AuthError) -> Failure {
        if case .notAuthorized = error { return .rejected("NotAuthorizedException") }
        guard let code = error.underlyingError as? AWSCognitoAuthError else { return .rejected("") }
        switch code {
        case .userNotConfirmed: return .rejected("UserNotConfirmedException")
        case .userNotFound: return .rejected("NotAuthorizedException")
        case .invalidPassword: return .rejected("InvalidPasswordException")
        case .limitExceeded, .limitExceededException, .requestLimitExceeded:
            return .rejected("LimitExceededException")
        default: return .rejected("")
        }
    }

    private static func observe<Value>(_ operation: HealthDiagnostics.Operation,
                                       outcome: () -> HealthDiagnostics.Outcome = { .success },
                                       _ work: () async throws -> Value) async rethrows -> Value {
        let span = HealthDiagnostics.begin(operation)
        span.record(.start, .started)
        do {
            let result = try await HealthDiagnostics.$account.withValue(span, operation: work)
            span.record(.finished, Task.isCancelled ? .cancelled : outcome())
            return result
        } catch {
            let failure: HealthDiagnostics.Failure
            switch error as? Failure {
            case .rejected(let code): failure = .init(kind: .cognito(code))
            case .storage: failure = .init(kind: .keychain)
            case .signedOut, .hostedSignIn: failure = .init(kind: .authentication)
            case .unavailable: failure = .init(kind: .unavailable)
            default: failure = .classify(error)
            }
            span.record(.finished, failure.kind == .cancellation ? .cancelled : .failed, failure: failure)
            throw error
        }
    }

    private static func recordKeychain(_ status: OSStatus, stage: HealthDiagnostics.Stage, started: ContinuousClock.Instant) {
        let outcome: HealthDiagnostics.Outcome = status == errSecSuccess ? .success : (status == errSecItemNotFound ? .empty : .failed)
        HealthDiagnostics.begin(.keychain).record(stage, outcome, since: started,
            failure: status == errSecSuccess ? nil : .init(kind: .keychain, code: Int(status)))
    }

    private func deleteLegacyRefreshToken() throws {
        // UI tests use the same installed app. Keep their account flows away from its legacy key.
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") { return }
        #endif
        let started = ContinuousClock.now
        let status = SecItemDelete(keychain as CFDictionary)
        Self.recordKeychain(status, stage: .keychainDelete, started: started)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.storage }
    }

    private func authenticate(_ flow: String, _ parameters: [String: String]) async throws -> Reply {
        let data = try await call("InitiateAuth", ["AuthFlow": flow, "AuthParameters": parameters])
        return try JSONDecoder().decode(Reply.self, from: data)
    }

    private func call(_ action: String, _ parameters: [String: Any]) async throws -> Data {
        var body = parameters
        body["ClientId"] = Self.clientID
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-amz-json-1.1", forHTTPHeaderField: "Content-Type")
        request.setValue("AWSCognitoIdentityProviderService." + action, forHTTPHeaderField: "X-Amz-Target")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let operation: HealthDiagnostics.Operation
        switch action {
        case "SignUp": operation = .accountSignUp
        case "ConfirmSignUp": operation = .accountConfirm
        case "ResendConfirmationCode": operation = .accountResend
        default: operation = .accountRefresh
        }
        let span = HealthDiagnostics.account ?? HealthDiagnostics.begin(operation)
        let started = ContinuousClock.now
        span.record(.attempt, .started, attempt: 1)
        do {
            #if DEBUG
            let (data, response) = try await DebugActivity.send(request, using: session, accountAction: action)
            #else
            let (data, response) = try await session.data(for: request)
            #endif
            try Task.checkCancellation()
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                let error = try? JSONDecoder().decode(ErrorReply.self, from: data)
                let type = (error?.__type ?? error?.code)?.split(separator: "#").last.map(String.init) ?? ""
                span.record(.response, .failed, since: started, failure: .init(kind: .cognito(type)), status: status, attempt: 1)
                if action == "SignUp", type == "NotAuthorizedException" { throw Failure.signupUnavailable }
                throw Failure.rejected(type)
            }
            span.record(.response, since: started, status: status, attempt: 1)
            return data
        } catch {
            let failure = HealthDiagnostics.Failure.classify(error)
            // Service rejection was recorded with its HTTP status above.
            if !(error is Failure) {
                span.record(.attempt, failure.kind == .cancellation ? .cancelled : .failed,
                            since: started, failure: failure, attempt: 1)
            }
            throw error
        }
    }

    private func refreshToken() -> String? {
        var query = keychain
        query[kSecReturnData as String] = true
        var output: CFTypeRef?
        let started = ContinuousClock.now
        let status = SecItemCopyMatching(query as CFDictionary, &output)
        Self.recordKeychain(status, stage: .keychainRead, started: started)
        guard status == errSecSuccess, let data = output as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func acceptLegacyRefresh(_ tokens: Tokens?) throws {
        guard let tokens else { throw Failure.incomplete }
        if let refresh = tokens.RefreshToken {
            let values = [kSecValueData as String: Data(refresh.utf8)]
            let started = ContinuousClock.now
            let updated = SecItemUpdate(keychain as CFDictionary, values as CFDictionary)
            Self.recordKeychain(updated, stage: .keychainUpdate, started: started)
            if updated == errSecItemNotFound {
                var item = keychain.merging(values) { _, new in new }
                item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                let added = SecItemAdd(item as CFDictionary, nil)
                Self.recordKeychain(added, stage: .keychainAdd, started: started)
                guard added == errSecSuccess else { throw Failure.storage }
            } else if updated != errSecSuccess { throw Failure.storage }
        }
        current = (tokens.AccessToken, .now.addingTimeInterval(Double(tokens.ExpiresIn)))
    }
}

struct AccountView: View {
    private enum Step { case signIn, signUp, verify, replacePassword }
    @Environment(\.colorScheme) private var appearance
    let account: Account
    @State private var step = Step.signIn
    @State private var username = ""
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var message: LocalizedStringResource?
    @State private var busy = false

    var body: some View {
        Form {
            if account.signedIn {
                Text("Signed in")
                Button("Sign out") { run { try await account.signOut(from: presentationWindow) } }
                    .disabled(busy)
            } else {
                Section {
                    TextField("Username", text: $username, prompt: Text("Username").foregroundStyle(placeholderInk)).textContentType(.username)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .disabled(step == .verify || step == .replacePassword)
                    if step == .signUp {
                        TextField("Email", text: $email, prompt: Text("Email").foregroundStyle(placeholderInk)).keyboardType(.emailAddress)
                            .textContentType(.emailAddress).textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    if step == .verify {
                        TextField("Verification code", text: $code, prompt: Text("Verification code").foregroundStyle(placeholderInk)).textContentType(.oneTimeCode).keyboardType(.numberPad)
                    } else {
                        SecureField(step == .replacePassword ? "New password" : "Password", text: $password,
                                    prompt: Text(step == .replacePassword ? "New password" : "Password").foregroundStyle(placeholderInk))
                            .textContentType(step == .signIn ? .password : .newPassword)
                    }
                    if step == .signUp || step == .replacePassword {
                        Text("Use 8 or more characters with upper- and lowercase letters, a number, and a symbol.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button { run(submit) } label: { Text(title) }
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
                        message = nil
                    }
                }.disabled(busy || account.restoring)
                if step == .signIn {
                    Section {
                        Button("Continue with Google") { startHostedSignIn(.google) }
                        if Account.appleSignInEnabled {
                            HostedAppleSignInButton(appearance: appearance) { startHostedSignIn(.apple) }
                                .id(appearance)
                                .frame(height: 48)
                        }
                    }
                    .disabled(busy || account.restoring || !Account.amplifyConfigured)
                }
                if busy || account.restoring { ProgressView() }
            }
            if let message { Text(message) }
        }.navigationTitle("Account").modifier(ThemedPage())
            .task { await account.restoreSession() }
    }

    private func startHostedSignIn(_ provider: Account.HostedProvider) {
        run {
            guard let presentationWindow else { throw Account.Failure.presentation(provider) }
            try await account.signInWithHostedProvider(provider, from: presentationWindow)
        }
    }

    private var presentationWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
    }

    private var placeholderInk: Color { appearance == .dark ? Color(white: 0.72) : Color(white: 0.35) }

    private var trimmedUsername: String { username.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var title: LocalizedStringResource {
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
                if try await account.signIn(username: trimmedUsername, password: password) {
                    step = .replacePassword
                }
                password = ""
            } catch Account.Failure.rejected("UserNotConfirmedException") {
                password = ""
                step = .verify
                message = "Enter the verification code sent to your email."
            }
        case .replacePassword:
            try await account.changeTemporaryPassword(password)
            password = ""
            step = .signIn
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        busy = true
        message = nil
        Task { @MainActor in
            defer { busy = false }
            do { try await work() }
            catch is CancellationError {}
            catch let error as Account.Failure { message = error.description }
            catch { message = "Could not reach the account service. Try again." }
        }
    }
}

private struct HostedAppleSignInButton: UIViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    let appearance: ColorScheme
    let action: () -> Void

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        ASAuthorizationAppleIDButton(type: .signIn, style: appearance == .dark ? .white : .black)
    }

    func updateUIView(_ button: ASAuthorizationAppleIDButton, context: Context) {
        let identifier = UIAction.Identifier("agentbaby.appleSignIn")
        button.addAction(UIAction(identifier: identifier) { _ in action() }, for: .touchUpInside)
        button.isEnabled = isEnabled
    }
}
