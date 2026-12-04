import SwiftUI
import UIKit

/// Hardware keyboard input. An invisible first-responder view receives
/// `pressesBegan` and feeds the same `MachineController.handle` path the
/// Mac app's key monitor uses (Delete becomes the Apple-1 `_` rubout there).
struct HardwareKeyCapture: UIViewRepresentable {
    let controller: MachineController

    func makeUIView(context: Context) -> KeyView {
        let v = KeyView()
        v.controller = controller
        return v
    }
    func updateUIView(_ uiView: KeyView, context: Context) {
        uiView.controller = controller
        uiView.reclaimFocus()
    }

    /// Conforms to `UIKeyInput` so the system treats it as a keyboard target
    /// (XCUITest `typeText` needs an element that reports keyboard focus; a
    /// bare first-responder view does not). It never shows a software keyboard
    /// (empty `inputView`). Keys `pressesBegan` consumes never reach
    /// `insertText`; text that arrives there instead (synthesized key events,
    /// input methods) goes down the same controller path.
    final class KeyView: UIView, UIKeyInput {
        var hasText: Bool { false }
        func insertText(_ text: String) {
            for ch in text {
                _ = controller?.handle(keyCode: 0, characters: ch == "\n" ? "\r" : String(ch), command: false)
            }
        }
        func deleteBackward() { _ = controller?.handle(keyCode: 0, characters: "\u{7F}", command: false) }
        private let noSoftKeyboard = UIView(frame: .zero)
        override var inputView: UIView? { noSoftKeyboard }
        override var inputAccessoryView: UIView? { nil }

        var controller: MachineController?
        override var canBecomeFirstResponder: Bool { true }
        // Exposed to accessibility so the system (and XCUITest) can see which
        // element holds keyboard focus; without it typeText has no target.
        override init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true
            accessibilityIdentifier = "hardware-keyboard"
            accessibilityLabel = "Hardware keyboard input"
            inputAssistantItem.leadingBarButtonGroups = []
            inputAssistantItem.trailingBarButtonGroups = []
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
        override func didMoveToWindow() { super.didMoveToWindow(); reclaimFocus() }
        func reclaimFocus() { DispatchQueue.main.async { [weak self] in _ = self?.becomeFirstResponder() } }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            var passOn = Set<UIPress>()
            for press in presses {
                guard let key = press.key, !handle(key) else { continue }
                passOn.insert(press)
            }
            if !passOn.isEmpty { super.pressesBegan(passOn, with: event) }
        }

        @MainActor private func handle(_ key: UIKey) -> Bool {
            guard let controller else { return false }
            let command = key.modifierFlags.contains(.command)
            var keyCode: UInt16 = 0
            var chars: String? = key.characters
            switch key.keyCode {
            case .keyboardEscape: keyCode = 53
            case .keyboardDeleteOrBackspace: chars = "\u{7F}"   // → "_" rubout
            case .keyboardReturnOrEnter, .keypadEnter: chars = "\r"
            default: break
            }
            // Control-C is the Apple-1's line cancel too, as on the Mac.
            return controller.handle(keyCode: keyCode, characters: chars, command: command)
        }
    }
}
