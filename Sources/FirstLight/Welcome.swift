import SwiftUI

// The welcome card and the guided-tour panel, shared by the Mac bench
// (ContentView) and the iOS shell (IOSRootView). Pure SwiftUI, no AppKit.

/// The app's mark: the Woz Monitor's boot prompt (backslash + the Apple-1's
/// "@" cursor — the 2513 had no inverse video; a block would be the Apple
/// II's cursor) filled with the 1977 six-stripe palette. The glyph is ours —
/// the machine's actual first screen — and the stripes say the era without
/// borrowing anyone's trademark. Matches the app icon (Tools/makeicon.swift).
struct RainbowPrompt: View {
    static let stripes: [Color] = [
        Color(red: 0.38, green: 0.73, blue: 0.27),  // green
        Color(red: 0.99, green: 0.78, blue: 0.05),  // yellow
        Color(red: 0.96, green: 0.51, blue: 0.12),  // orange
        Color(red: 0.89, green: 0.16, blue: 0.12),  // red
        Color(red: 0.58, green: 0.22, blue: 0.56),  // purple
        Color(red: 0.00, green: 0.56, blue: 0.84),  // blue
    ]

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { i in
                    Rectangle().fill(Self.stripes[i])
                }
            }
            .mask(
                Text("\\@")
                    .font(.system(size: geo.size.height * 0.9,
                                  weight: .bold, design: .monospaced))
                    .minimumScaleFactor(0.3)
                    .frame(width: geo.size.width, height: geo.size.height)
            )
            .shadow(color: .white.opacity(0.35), radius: geo.size.height * 0.08)
        }
    }
}

/// First launch: a cold open. Dark bench, one line, and a power switch.
struct WelcomeCard: View {
    let takeTour: () -> Void
    let explore: () -> Void
    var showGallery: () -> Void = {}
    var powerUp: () -> Void = {}

    var body: some View {
        ZStack {
            // a dark room, the bench barely visible beneath
            Color.black.opacity(0.88)
            VStack(spacing: 18) {
                RainbowPrompt()
                    .frame(width: 72, height: 52)
                    .padding(.bottom, 2)
                Text("It's 1976.")
                    .font(.system(size: 40, weight: .bold, design: .serif))
                Text("A computer is something you build.")
                    .font(.system(size: 17, design: .serif))
                    .italic()
                    .foregroundStyle(.white.opacity(0.75))
                Text("On the bench in front of you is an Apple-1 — the "
                     + "circuit board that started Apple, fifty years ago. "
                     + "No case, no keyboard, no screen. Every chip is real, "
                     + "every trace is from the original fabrication files, "
                     + "and it runs the software it ran then.")
                    .font(.system(size: 14))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.top, 6)
                Button(action: powerUp) {
                    HStack(spacing: 8) {
                        Image(systemName: "power")
                        Text("Switch it on")
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 4)
                }
                .keyboardShortcut(.defaultAction)
                .padding(.top, 8)
                HStack(spacing: 16) {
                    Button("Take the tour", action: takeTour)
                    Button("Just explore", action: explore)
                    Button("Real photos", action: showGallery)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
                Text("An unofficial tribute. Not affiliated with Apple Inc.")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.35))
                    .padding(.top, 10)
            }
            .padding(44)
            .foregroundStyle(.white)
        }
    }
}

/// The guided-tour card: replaces the info bar while a tour is running.
struct TutorialPanel: View {
    let controller: MachineController

    var body: some View {
        let _ = controller.pulseFrame
        if let index = controller.tutorialStep {
            let step = controller.tutorialSteps[index]
            let last = index == controller.tutorialSteps.count - 1
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(step.title)
                            .font(.system(size: 14, weight: .bold))
                        if controller.stepComplete && !last {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                    Text(step.body)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                    Text("\(index + 1) of \(controller.tutorialSteps.count)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        if step.action != nil && !controller.stepComplete {
                            Button("Show me") { controller.runStepAction() }
                        }
                        Button(last ? "Done" : "Next") {
                            controller.advanceTutorial()
                        }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!controller.stepComplete)
                    }
                    Button("End tour") { controller.endTutorial() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(red: 0.10, green: 0.16, blue: 0.22)))
            .foregroundStyle(.white)
        }
    }
}
