import SwiftUI

/// The whole iOS GUI: the Apple-1 screen at full width with the CRT effect,
/// the on-screen keyboard, and a hardware-key capture layer behind it.
struct IOSRootView: View {
    let controller: MachineController
    #if DEBUG
    @ViewState private var showKeyboard = !CommandLine.arguments.contains("--no-keyboard")
    #else
    @ViewState private var showKeyboard = true
    #endif
    @Environment(\.verticalSizeClass) private var vSize

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            HardwareKeyCapture(controller: controller)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)

            if vSize == .compact {
                // Landscape phone: screen and keyboard side by side.
                HStack(spacing: 10) {
                    TerminalView(controller: controller)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if showKeyboard {
                        VStack(spacing: 6) {
                            controlBar
                            TouchKeyboard(controller: controller)
                        }
                        .frame(width: 400)
                    } else {
                        controlBar.frame(width: 60)
                    }
                }
                .padding(.horizontal, 8)
            } else {
                VStack(spacing: 10) {
                    TerminalView(controller: controller)
                    Spacer(minLength: 0)
                    if showKeyboard { TouchKeyboard(controller: controller) }
                    controlBar
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
        }
        .task {
            #if DEBUG
            if CommandLine.arguments.contains("--landscape") {
                for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                    scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape))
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
