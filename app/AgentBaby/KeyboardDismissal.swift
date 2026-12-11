import SwiftUI
import UIKit

struct KeyboardDismissal: ViewModifier {
    @State private var handler = KeyboardDismissalHandler()

    func body(content: Content) -> some View {
        content
            .background {
                KeyboardDismissalAttachment(handler: handler)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .environment(\.keyboardDismissalHandler, handler)
    }
}

struct KeyboardDismissalExclusion: UIViewRepresentable {
    @Environment(\.keyboardDismissalHandler) private var handler

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        handler?.exclusions.add(view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

private struct KeyboardDismissalKey: EnvironmentKey {
    static let defaultValue: KeyboardDismissalHandler? = nil
}

private extension EnvironmentValues {
    var keyboardDismissalHandler: KeyboardDismissalHandler? {
        get { self[KeyboardDismissalKey.self] }
        set { self[KeyboardDismissalKey.self] = newValue }
    }
}

private struct KeyboardDismissalAttachment: UIViewRepresentable {
    let handler: KeyboardDismissalHandler

    func makeUIView(context: Context) -> AttachmentView {
        let view = AttachmentView()
        view.isUserInteractionEnabled = false
        view.windowChanged = { [weak handler] in handler?.attach(to: $0) }
        return view
    }

    func updateUIView(_ view: AttachmentView, context: Context) {}

    final class AttachmentView: UIView {
        var windowChanged: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            windowChanged?(window)
        }
    }
}

@MainActor
private final class KeyboardDismissalHandler: NSObject, UIGestureRecognizerDelegate {
    let exclusions = NSHashTable<UIView>.weakObjects()
    private weak var window: UIWindow?
    private weak var editingView: UIView?

    private lazy var tap: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(dismiss))
        recognizer.delegate = self
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        return recognizer
    }()

    func attach(to newWindow: UIWindow?) {
        guard window !== newWindow else { return }
        window?.removeGestureRecognizer(tap)
        window = newWindow
        newWindow?.addGestureRecognizer(tap)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let window, let input = activeTextInput(in: window) else { return false }
        for view in sequence(first: touch.view, next: { $0?.superview }).compactMap({ $0 }) {
            if view is UITextInput { return false }
        }
        if input.bounds.contains(touch.location(in: input)) { return false }
        if exclusions.allObjects.contains(where: {
            $0.window === window && $0.bounds.contains(touch.location(in: $0))
        }) { return false }
        editingView = input
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { true }

    @objc private func dismiss() {
        // Let the tapped control act first, then resign only the field that was active at touch-down.
        DispatchQueue.main.async { [weak input = editingView] in
            guard let input, input.isFirstResponder else { return }
            input.resignFirstResponder()
        }
    }

    private func activeTextInput(in view: UIView) -> UIView? {
        if view.isFirstResponder && view is UITextInput { return view }
        for child in view.subviews {
            if let input = activeTextInput(in: child) { return input }
        }
        return nil
    }
}
