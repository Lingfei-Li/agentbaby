import Foundation
import os

/// Local health data. Event fields are fixed or numeric so callers cannot attach content.
enum HealthDiagnostics {
    enum Operation: String, Sendable {
        case app, storageStartup, storageRead, storageWrite, inspector, turn, replay
        case camera, voice, devTurn, devHealth, devManifest, keychain
        case accountSignUp, accountConfirm, accountResend, accountSignIn, accountRefresh, accountChallenge, accountSignOut
    }

    enum Stage: String, Sendable {
        case launch, active, inactive, background, memoryWarning, protectedData, metrics, crashes, hangs
        case directory, open, migration, legacyImport, legacyCleanup, state, chat, offers, editHistory, photo, photoCleanup, samples
        case write, transactionBegin, transaction, rollback, applied, inspectorRead, inspectorFormat
        case submit, feedbackRow, provider, modelLoad, generation, validation, replyRow, finished
        case permission, audioPermission, ready, firstResult, start, stop, interruption, resumed, recognition, connect
        case attempt, retry, response, verify, keychainRead, keychainUpdate, keychainAdd, keychainDelete
    }

    enum Outcome: String, Sendable {
        case started, success, failed, denied, unavailable, cancelled, discarded, committed, empty, pending
    }

    enum ErrorClass: String, Sendable {
        case cancellation, sqlite, file, decode, encode, transport, audio, camera, vision, speech, keychain
        case unavailable, invalidInput, invalidResponse, unsupported, missing, configuration, limit, unknown
        case authentication, rateLimited, conflict, requestTooLarge, mediaType, rejected, provider, timeout, service
        case invalidPassword, exists, unconfirmed, verification, accountUnavailable, delivery

        static func gateway(_ code: String?) -> Self {
            switch code {
            case "invalid_request": .invalidInput
            case "authentication_required": .authentication
            case "rate_limited", "rate_limiter_unavailable": .rateLimited
            case "turn_conflict": .conflict
            case "request_too_large": .requestTooLarge
            case "unsupported_media_type": .mediaType
            case "input_rejected": .rejected
            case "model_unavailable", "invalid_model_response": .provider
            case "turn_unavailable": .unavailable
            case "turn_timeout": .timeout
            default: .service
            }
        }

        static func cognito(_ code: String) -> Self {
            switch code {
            case "NotAuthorizedException", "UserNotFoundException": .authentication
            case "TooManyRequestsException", "LimitExceededException", "TooManyFailedAttemptsException": .rateLimited
            case "InvalidParameterException": .invalidInput
            case "InvalidPasswordException", "PasswordHistoryPolicyViolationException": .invalidPassword
            case "UsernameExistsException", "AliasExistsException": .exists
            case "UserNotConfirmedException": .unconfirmed
            case "CodeMismatchException", "ExpiredCodeException": .verification
            case "ResourceNotFoundException", "InternalErrorException": .accountUnavailable
            case "CodeDeliveryFailureException": .delivery
            default: .service
            }
        }
    }

    struct Failure: Sendable {
        let kind: ErrorClass
        var code: Int? = nil

        static func classify(_ error: Error) -> Self {
            if error is CancellationError { return .init(kind: .cancellation) }
            if error is DecodingError { return .init(kind: .decode) }
            if error is EncodingError { return .init(kind: .encode) }
            let value = error as NSError
            switch value.domain {
            case NSURLErrorDomain:
                return .init(kind: value.code == NSURLErrorCancelled ? .cancellation : .transport, code: value.code)
            case NSCocoaErrorDomain, NSPOSIXErrorDomain:
                return .init(kind: .file, code: value.code)
            default:
                return .init(kind: .unknown)
            }
        }

        var label: String { code.map { "\(kind.rawValue)/\($0)" } ?? kind.rawValue }
    }

    struct Event: Sendable {
        let id: UInt64
        let operation: Operation
        let stage: Stage
        let outcome: Outcome
        let milliseconds: Double
        let failure: Failure?
        let status: Int?
        let attempt: Int?
        let value: Int?
    }

    struct Span: Sendable {
        let id: UInt64
        let operation: Operation
        let start = ContinuousClock.now

        func record(_ stage: Stage, _ outcome: Outcome = .success, since: ContinuousClock.Instant? = nil,
                    failure: Failure? = nil, status: Int? = nil, attempt: Int? = nil, value: Int? = nil) {
            let event = Event(id: id, operation: operation, stage: stage, outcome: outcome,
                              milliseconds: HealthDiagnostics.milliseconds(since ?? start),
                              failure: failure, status: status, attempt: attempt, value: value)
            HealthDiagnostics.write(event)
        }

        func measure<Value>(_ stage: Stage, classify: (Error) -> Failure = Failure.classify,
                            _ work: () throws -> Value) rethrows -> Value {
            record(stage, .started)
            let start = ContinuousClock.now
            do {
                let value = try work()
                record(stage, since: start)
                return value
            } catch {
                let failure = classify(error)
                record(stage, failure.kind == .cancellation ? .cancelled : .failed, since: start, failure: failure)
                throw error
            }
        }
    }

    @TaskLocal static var turn: Span?
    @TaskLocal static var account: Span?
    private static let subsystem = "com.agentbaby.ios.health"
    private static let log = Logger(subsystem: subsystem, category: "event")
    private static let signposter = OSSignposter(subsystem: subsystem, category: "timing")
    private static let capacity = 256

    private final class Buffer: @unchecked Sendable {
        let lock = NSLock()
        var nextID: UInt64 = 0
        var cursor = 0
        var values = [Event?](repeating: nil, count: capacity)
    }
    private static let buffer = Buffer()

    static func begin(_ operation: Operation) -> Span {
        buffer.lock.withLock {
            buffer.nextID &+= 1
            return Span(id: buffer.nextID, operation: operation)
        }
    }

    static func snapshot() -> [Event] {
        buffer.lock.withLock {
            let cursor = buffer.cursor
            return (buffer.values[cursor...] + buffer.values[..<cursor]).compactMap { $0 }
        }
    }

    static func milliseconds(_ start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: .now).components
        return Double(duration.seconds) * 1_000 + Double(duration.attoseconds) / 1e15
    }

    private static func write(_ event: Event) {
        buffer.lock.withLock {
            buffer.values[buffer.cursor] = event
            buffer.cursor = (buffer.cursor + 1) % capacity
        }
        let failure = event.failure?.label ?? "-"
        log.notice("op=\(event.operation.rawValue, privacy: .public) id=\(event.id, privacy: .public) stage=\(event.stage.rawValue, privacy: .public) outcome=\(event.outcome.rawValue, privacy: .public) ms=\(event.milliseconds, format: .fixed(precision: 2), privacy: .public) error=\(failure, privacy: .public) status=\(event.status ?? 0, privacy: .public) attempt=\(event.attempt ?? 0, privacy: .public) value=\(event.value ?? 0, privacy: .public)")
        signposter.emitEvent("Health stage", "\(event.operation.rawValue, privacy: .public) \(event.id, privacy: .public) \(event.stage.rawValue, privacy: .public) \(event.outcome.rawValue, privacy: .public) \(event.milliseconds, format: .fixed(precision: 2), privacy: .public) ms")
    }
}
