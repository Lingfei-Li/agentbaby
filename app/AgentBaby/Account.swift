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
        _ = try await call("SignUp", ["Username": username, "Password": password,
                                      "UserAttributes": [["Name": "email", "Value": email]]])
    }

    func confirm(username: String, code: String) async throws {
        _ = try await call("ConfirmSignUp", ["Username": username, "ConfirmationCode": code])
    }

    func resend(username: String) async throws {
        _ = try await call("ResendConfirmationCode", ["Username": username])
    }

    func signIn(username: String, password: String) async throws -> String? {
        let attempt = generation
        let reply = try await authenticate("USER_PASSWORD_AUTH", ["USERNAME": username, "PASSWORD": password])
        guard attempt == generation else { throw CancellationError() }
        if reply.ChallengeName == "NEW_PASSWORD_REQUIRED", let challenge = reply.Session {
            return challenge
        }
        try accept(reply.AuthenticationResult)
        return nil
    }

    func changeTemporaryPassword(username: String, password: String, challenge: String) async throws {
        let attempt = generation
        let data = try await call("RespondToAuthChallenge", [
            "ChallengeName": "NEW_PASSWORD_REQUIRED", "Session": challenge,
            "ChallengeResponses": ["USERNAME": username, "NEW_PASSWORD": password]
        ])
        guard attempt == generation else { throw CancellationError() }
        try accept(JSONDecoder().decode(Reply.self, from: data).AuthenticationResult)
    }

    func accessToken() async throws -> String {
        if let current, current.expires.timeIntervalSinceNow > 45 { return current.token }
        guard let refresh = refreshToken() else { throw Failure.signedOut }
        let attempt = generation
        do {
            let reply = try await authenticate("REFRESH_TOKEN_AUTH", ["REFRESH_TOKEN": refresh])
            guard attempt == generation else { throw CancellationError() }
            try accept(reply.AuthenticationResult)
            guard let current else { throw Failure.incomplete }
            return current.token
        } catch Failure.rejected("NotAuthorizedException") {
            if attempt == generation { signOut() }
            throw Failure.signedOut
        }
    }

    func signOut() {
        generation = UUID()
        SecItemDelete(keychain as CFDictionary)
        current = nil
        signedIn = false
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
        #if DEBUG
        let (data, response) = try await DebugActivity.send(request, using: session, accountAction: action)
        #else
        let (data, response) = try await session.data(for: request)
        #endif
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let error = try? JSONDecoder().decode(ErrorReply.self, from: data)
            let type = (error?.__type ?? error?.code)?.split(separator: "#").last.map(String.init) ?? ""
            if action == "SignUp", type == "NotAuthorizedException" { throw Failure.signupUnavailable }
            throw Failure.rejected(type)
        }
        return data
    }

    private func refreshToken() -> String? {
        var query = keychain
        query[kSecReturnData as String] = true
        var output: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &output) == errSecSuccess,
              let data = output as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func accept(_ tokens: Tokens?) throws {
        guard let tokens else { throw Failure.incomplete }
        if let refresh = tokens.RefreshToken {
            let values = [kSecValueData as String: Data(refresh.utf8)]
            let updated = SecItemUpdate(keychain as CFDictionary, values as CFDictionary)
            if updated == errSecItemNotFound {
                var item = keychain.merging(values) { _, new in new }
                item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw Failure.storage }
            } else if updated != errSecSuccess { throw Failure.storage }
        }
        current = (tokens.AccessToken, .now.addingTimeInterval(Double(tokens.ExpiresIn)))
        signedIn = true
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
        }.navigationTitle("Account").modifier(ThemedPage())
    }

    private var placeholderInk: Color { appearance == .dark ? Color(white: 0.72) : Color(white: 0.35) }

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
