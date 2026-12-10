#if os(macOS) || (DEBUG && targetEnvironment(simulator))
import Foundation

struct SimulatorVoiceUpdate: Codable {
    let recording: Bool
    let transcript: String
    let level: Double
    let final: Bool
    let failed: Bool
}
#endif
