import SwiftUI

struct Panel<Contents: View>: View {
    @Environment(\.relay) private var style
    var padding: CGFloat = 18
    var spacing: CGFloat = 14
    @ViewBuilder var contents: Contents

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { contents }
            .padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay(shape.strokeBorder(style.outline, lineWidth: style.increasedContrast ? 1.5 : 0.7))
            .shadow(color: .black.opacity(0.025), radius: 2, y: 1)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 13, style: .continuous) }
}

struct RelayButtonStyle: ButtonStyle {
    @Environment(\.relay) private var style
    @Environment(\.isEnabled) private var enabled
    var highlight = false

    func makeBody(configuration: Configuration) -> some View {
        Feedback(pressed: configuration.isPressed, enabled: enabled, highlight: highlight,
                 animation: style.feedback, label: configuration.label)
    }

    private struct Feedback: View {
        let pressed, enabled, highlight: Bool
        let animation: Animation?
        let label: ButtonStyleConfiguration.Label
        @State private var hovering = false
        var body: some View {
            label
                .background {
                    if highlight && enabled {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.primary.opacity(pressed ? 0.095 : (hovering ? 0.045 : 0)))
                    }
                }
                .opacity(enabled ? (pressed ? 0.72 : 1) : 0.45)
                .onHover { hovering = $0 }
                .animation(animation, value: hovering)
                .animation(pressed ? nil : animation, value: pressed)
        }
    }
}
