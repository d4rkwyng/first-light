import SwiftUI

/// Transient load indicator for when the deck isn't on screen (e.g. the
/// monitor is detached): appears during a load, then vanishes.
struct TapeLoadingToast: View {
    let controller: MachineController

    var body: some View {
        if let name = controller.nowLoading {
            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.35, green: 0.23, blue: 0.12))
                        .frame(width: 16, height: 16)
                    ForEach(0..<3, id: \.self) { i in
                        Rectangle()
                            .fill(Color(white: 0.8))
                            .frame(width: 1.4, height: 5)
                            .offset(y: -3)
                            .rotationEffect(.degrees(Double(i) * 120
                                + Double(controller.pulseFrame) * 6))
                    }
                }
                Text("LOADING \(name.uppercased())  \(Int(controller.loadProgress * 100))%")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.black.opacity(0.75)))
            .overlay(Capsule().strokeBorder(Color(white: 0.35), lineWidth: 1))
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .animation(.spring(response: 0.35, dampingFraction: 0.8),
                       value: controller.nowLoading != nil)
        }
    }
}
