import SwiftUI
import UIKit

struct HoldToTalkGesture: UIViewRepresentable {
    let isHolding: Bool
    let begin: () -> Void
    let release: () -> Void
    let cancel: () -> Void

    func makeUIView(context: Context) -> Target {
        let view = Target()
        view.isAccessibilityElement = true
        view.accessibilityTraits = .button
        view.accessibilityIdentifier = "holdToTalk"
        view.accessibilityLabel = String(localized: "Hold to talk")
        view.accessibilityHint = String(localized: "Double-tap to start listening. Double-tap again to send.")
        let gesture = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handle(_:)))
        gesture.minimumPressDuration = 0.16
        gesture.allowableMovement = 14
        view.addGestureRecognizer(gesture)
        return view
    }

    func updateUIView(_ view: Target, context: Context) {
        context.coordinator.actions = self
        view.activate = isHolding ? release : begin
        view.cancel = cancel
        if isHolding, !view.isFirstResponder { view.becomeFirstResponder() }
        if !isHolding, view.isFirstResponder { view.resignFirstResponder() }
        view.accessibilityValue = isHolding ? String(localized: "Listening") : nil
        view.accessibilityCustomActions = isHolding ? [
            UIAccessibilityCustomAction(name: String(localized: "Cancel recording")) { _ in
                cancel()
                return true
            }
        ] : nil
    }

    func makeCoordinator() -> Coordinator { Coordinator(actions: self) }

    final class Target: UIView {
        var activate: (() -> Void)?
        var cancel: (() -> Void)?

        override var canBecomeFirstResponder: Bool { true }

        override var keyCommands: [UIKeyCommand]? {
            [UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(cancelHold))]
        }

        @objc private func cancelHold() { cancel?() }

        override func accessibilityActivate() -> Bool {
            guard let activate else { return false }
            activate()
            return true
        }
    }

    final class Coordinator: NSObject {
        var actions: HoldToTalkGesture
        private var holding = false

        init(actions: HoldToTalkGesture) { self.actions = actions }

        @objc func handle(_ gesture: UILongPressGestureRecognizer) {
            guard let view = gesture.view else { return }
            let inside = view.bounds.contains(gesture.location(in: view))
            switch gesture.state {
            case .began:
                holding = inside
                if holding { actions.begin() }
            case .changed where holding && !inside:
                holding = false
                actions.cancel()
            case .ended, .cancelled, .failed:
                guard holding else { return }
                holding = false
                if gesture.state == .ended && inside { actions.release() }
                else { actions.cancel() }
            default:
                break
            }
        }
    }
}
