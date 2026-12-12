import AVFoundation
import Observation
import Speech
import SwiftUI

@MainActor @Observable
final class SpeechPermissions {
    private enum Access { case undetermined, allowed, denied, restricted }

    private var microphone = Access.undetermined
    private var recognition = Access.undetermined
    private(set) var requesting = false

    var canSpeak: Bool { microphone == .allowed && recognition == .allowed }
    var needsSettings: Bool { microphone == .denied || recognition == .denied }
    var isRestricted: Bool { recognition == .restricted }

    init() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTesting") {
            microphone = arguments.contains("-testMicrophoneDenied") ? .denied : .allowed
            recognition = arguments.contains("-testSpeechDenied") ? .denied : .allowed
            if arguments.contains("-testSpeechWelcome"), canSpeak {
                microphone = .undetermined
                recognition = .undetermined
            }
            return
        }
        #endif
        refresh()
    }

    func refresh() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") { return }
        #endif
        microphone = switch AVAudioApplication.shared.recordPermission {
        case .undetermined: .undetermined
        case .granted: .allowed
        case .denied: .denied
        @unknown default: .denied
        }
        recognition = switch SFSpeechRecognizer.authorizationStatus() {
        case .notDetermined: .undetermined
        case .authorized: .allowed
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .denied
        }
    }

    func request() async {
        guard !requesting else { return }
        requesting = true
        defer { requesting = false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            if microphone == .undetermined { microphone = .allowed }
            if recognition == .undetermined { recognition = .allowed }
            return
        }
        #endif
        refresh()
        if microphone == .undetermined { _ = await AVAudioApplication.requestRecordPermission() }
        if recognition == .undetermined {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                SFSpeechRecognizer.requestAuthorization { _ in continuation.resume() }
            }
        }
        refresh()
    }
}

struct SpeechWelcome: View {
    let permissions: SpeechPermissions
    let forest: Bool
    let continueToChat: (Bool) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Welcome to agentbaby")
                    .font(CareTypography.largeTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("Talk to Pip or type a message to log care.")
                permission("Microphone", detail: "Pip listens while you hold to talk.", icon: "mic")
                permission("Speech Recognition", detail: "Your iPhone turns speech into text on this device.", icon: "waveform")
                Button {
                    Task {
                        await permissions.request()
                        continueToChat(false)
                    }
                } label: {
                    Text("Enable voice input")
                        .foregroundStyle(forest ? CareReviewPalette.ink : Color.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(permissions.requesting)
                Button {
                    continueToChat(true)
                } label: {
                    Text("Continue with typing")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .disabled(permissions.requesting)
            }
            .padding(24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .background { ThemeBackdrop(forest: forest) }
        .preferredColorScheme(forest ? .dark : .light)
    }

    private func permission(
        _ title: LocalizedStringResource,
        detail: LocalizedStringResource,
        icon: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label { Text(title) } icon: { Image(systemName: icon) }
                .font(CareTypography.headline)
            Text(detail)
                .foregroundStyle(forest ? AnyShapeStyle(HierarchicalShapeStyle.secondary)
                                        : AnyShapeStyle(CareReviewPalette.secondary))
        }
    }
}
