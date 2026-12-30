#if canImport(AppKit)
import AppKit
#endif
import Apple1Core

/// What is about to replace memory. A BASIC program the user typed is their
/// document, so each of these asks first when BASIC holds one.
enum DiscardReason: Equatable {
    case tutorial
    case demo(String)
    case restore
    case quit
    case coldStart
    case twoLiner

    var detail: String {
        switch self {
        case .tutorial:
            "Starting a tutorial power-cycles the bench and erases memory, including your BASIC program."
        case .demo(let name):
            "Running \(name) starts BASIC over your program."
        case .restore:
            "Restoring a saved state replaces memory, including your BASIC program."
        case .quit:
            "Quitting discards memory, including your BASIC program."
        case .coldStart:
            "Cold-starting BASIC erases your program."
        case .twoLiner:
            "Typing the two-liner replaces lines 10 and 20 of your program."
        }
    }

    /// The button that goes ahead without saving.
    var proceedTitle: String { self == .quit ? "Quit" : "Replace" }
}

enum DiscardChoice: Equatable {
    case saveFirst
    case replace
    case cancel
}

extension MachineController {
    static let discardTitle = "Discard your BASIC program?"
    static let saveButtonTitle = "Save Machine State…"

    /// True when the bench is powered and BASIC holds a program.
    var holdsLiveProgram: Bool { powered && machine.holdsBASICProgram }

    /// The one gate: true when it is fine to replace memory. With no program
    /// in memory it never asks. Otherwise it asks, and "Save Machine State…"
    /// goes ahead only if the file was actually written.
    func confirmDiscardingLiveProgram(for reason: DiscardReason) -> Bool {
        guard holdsLiveProgram else { return true }
        switch discardPrompt(reason) {
        case .replace: return true
        case .cancel: return false
        case .saveFirst: return stateSaver(self)
        }
    }

    /// Palette "Cold-start BASIC": false means the user cancelled.
    @discardableResult
    func coldStartBASIC() -> Bool {
        guard confirmDiscardingLiveProgram(for: .coldStart) else { return false }
        connectEverything()
        loadBASIC()
        return true
    }

    /// Palette "Type the classic two-liner": false means the user cancelled.
    @discardableResult
    func typeClassicTwoLiner() -> Bool {
        guard confirmDiscardingLiveProgram(for: .twoLiner) else { return false }
        connectEverything()
        autoType("10 PRINT \"HELLO FROM 1976\"\n20 GOTO 10\nRUN\n")
        return true
    }

    /// Closing the last window and Quit both ask this.
    func shouldTerminate() -> Bool {
        confirmDiscardingLiveProgram(for: .quit)
    }

    /// The real prompt: Save Machine State… (default), Replace or Quit, Cancel.
    static func askAboutDiscard(_ reason: DiscardReason) -> DiscardChoice {
        #if canImport(AppKit)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = discardTitle
        alert.informativeText = reason.detail
        alert.addButton(withTitle: saveButtonTitle)
        alert.addButton(withTitle: reason.proceedTitle)
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .saveFirst
        case .alertSecondButtonReturn: return .replace
        default: return .cancel
        }
        #else
        // UIKit has no modal prompt that blocks for an answer. Nothing on iOS
        // reaches a gated call today (its tour does not go through this gate).
        return .cancel
        #endif
    }
}
