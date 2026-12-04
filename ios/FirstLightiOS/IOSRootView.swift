import SwiftUI
import Apple1Core

/// The whole iOS GUI: the Apple-1 screen with the CRT effect, the on-screen
/// keyboard (swipe left for the board page), and a hardware-key capture layer.
///
/// Layout is decided by the window's aspect ratio, not by device: when the
/// window is taller than it is wide the screen takes the top half and the
/// keyboard pager the bottom half (a clamshell); otherwise the screen sits
/// beside the keyboard. Everything lays out inside the safe area.
struct IOSRootView: View {
    let controller: MachineController
    #if DEBUG
    @ViewState private var showKeyboard = !CommandLine.arguments.contains("--no-keyboard")
    @ViewState private var page = CommandLine.arguments.contains("--board-page") ? 1 : 0
    #else
    @ViewState private var showKeyboard = true
    @ViewState private var page = 0   // the keyboard is the default page
    #endif

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            HardwareKeyCapture(controller: controller)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)

            GeometryReader { geo in
                if geo.size.height > geo.size.width {
                    clamshell(geo.size)
                } else {
                    sideBySide(geo.size)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .task {
            #if DEBUG
            for (flag, mask) in [("--landscape", UIInterfaceOrientationMask.landscape),
                                 ("--portrait", UIInterfaceOrientationMask.portrait)]
            where CommandLine.arguments.contains(flag) {
                for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                    scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
                }
            }
            #endif
            controller.connectEverything()
            controller.start()
            #if DEBUG
            if let i = CommandLine.arguments.firstIndex(of: "--type"),
               i + 1 < CommandLine.arguments.count {
                try? await Task.sleep(for: .seconds(2))
                controller.autoType(CommandLine.arguments[i + 1])
            }
            #endif
        }
    }

    /// Taller than wide: screen on top, keyboard docked below. The keyboard
    /// area is capped at half the window and otherwise only as tall as its
    /// keys need; the screen takes whatever is left and sits directly on the keys,
    /// so no dead band opens between them.
    private func clamshell(_ size: CGSize) -> some View {
        VStack(spacing: 8) {
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            if showKeyboard {
                VStack(spacing: 6) {
                    pager(rowCap: 66).frame(height: min(size.height / 2 - 44, 420))
                    controlBar
                }
            } else {
                controlBar
            }
        }
    }

    /// Wider than tall: screen and keyboard side by side.
    private func sideBySide(_ size: CGSize) -> some View {
        HStack(spacing: 10) {
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if showKeyboard {
                VStack(spacing: 6) {
                    controlBar
                    pager()
                }
                .frame(width: min(max(size.width * 0.45, 380), 520))
            } else {
                controlBar.frame(width: 60)
            }
        }
    }

    /// The Apple-1 screen; VoiceOver and UI tests read its text as the value.
    private var screen: some View {
        let _ = controller.displayRevision
        let text = (0..<Terminal.rows).map { controller.machine.terminal.line($0) }
            .joined(separator: "\n")
        return TerminalView(controller: controller)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Apple-1 screen")
            .accessibilityValue(text)
            .accessibilityIdentifier("apple1-screen")
    }

    /// Keyboard (default) and board, flipped with a horizontal swipe.
    private func pager(rowCap: CGFloat = 60) -> some View {
        TabView(selection: $page) {
            TouchKeyboard(controller: controller, rowCap: rowCap)
                .padding(.bottom, 40)
                .tag(0)
            BoardPage()
                .padding(.bottom, 40)
                .tag(1)
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .interactive))
    }

    private var controlBar: some View {
        HStack(spacing: 8) {
            barButton("RESET", tint: .red) { controller.reset() }
            barButton("CLR SCR", tint: .red) { controller.clearScreen() }
            barButton(showKeyboard ? "HIDE KB" : "KEYBOARD", tint: .gray) { showKeyboard.toggle() }
        }
    }

    private func barButton(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .padding(.vertical, 7).padding(.horizontal, 10)
                .foregroundStyle(tint == .red ? Color(red: 1, green: 0.45, blue: 0.4) : .white)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }
}
