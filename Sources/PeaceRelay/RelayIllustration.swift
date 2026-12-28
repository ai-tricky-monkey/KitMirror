import SwiftUI

/// Two displays sharing a continuous landscape. This is decorative and never
/// acts as a signal that a repository is connected or a transfer succeeded.
struct RelayIllustration: View {
    @Environment(\.relay) private var style
    @Environment(\.colorScheme) private var scheme
    private var metal: Color { Color(white: scheme == .dark ? 0.49 : 0.82) }

    var body: some View {
        ZStack {
            Ellipse().fill(.black.opacity(0.12)).frame(width: 170, height: 6)
                .blur(radius: 5).offset(y: 46)
            VStack(spacing: 0) {
                monitor(width: 120, height: 77)
                Rectangle().fill(LinearGradient(colors: [metal, metal.opacity(0.6)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 21, height: 17)
                Capsule().fill(metal).frame(width: 43, height: 3)
            }.offset(x: 25, y: -3)
            VStack(spacing: 0) {
                monitor(width: 87, height: 55)
                Capsule().fill(LinearGradient(colors: [metal, .white, metal], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 100, height: 4)
                    .overlay(alignment: .top) { Capsule().fill(.black.opacity(0.25)).frame(width: 14, height: 1.7) }
            }.offset(x: -50, y: 21)
            Image(systemName: "icloud.fill")
                .font(.system(size: 38)).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
                .overlay {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(style.accent).offset(y: 3)
                }
                .offset(x: -45, y: -33)
        }
        .frame(width: 206, height: 119).accessibilityHidden(true).allowsHitTesting(false)
    }

    private func monitor(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.45, green: 0.87, blue: 0.99), style.accent, .indigo],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Ellipse().fill(LinearGradient(colors: [.white.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
                .frame(width: width * 1.5, height: height * 1.4)
                .rotationEffect(.degrees(-25)).offset(x: width * 0.2, y: height * 0.6)
            Ellipse().fill(LinearGradient(colors: [style.accent, .indigo.opacity(0.75)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: width * 1.4, height: height * 0.9)
                .rotationEffect(.degrees(-28)).offset(x: width * 0.24, y: height * 0.43)
            Ellipse().fill(Color.cyan.opacity(0.45))
                .frame(width: width * 1.2, height: height * 0.65)
                .rotationEffect(.degrees(25)).offset(x: -width * 0.20, y: height * 0.51)
        }.frame(width: width - 6, height: height - 6)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .padding(3).background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(metal, lineWidth: 0.75))
            .shadow(color: .black.opacity(0.16), radius: 5, y: 3)
    }
}
