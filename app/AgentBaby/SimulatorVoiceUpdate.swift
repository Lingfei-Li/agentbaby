#if os(macOS) || (DEBUG && targetEnvironment(simulator))
import Foundation

struct SimulatorVoiceUpdate: Codable {
    let recording: Bool
    let transcript: String
    let level: Double
    let final: Bool
    enum Failure: String, Codable { case permission, language, input, transcription }
    let failed: Bool
    var failure: Failure? = nil
}
#endif
