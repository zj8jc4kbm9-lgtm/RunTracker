import SwiftUI

struct StartDial: View {
    let number: Int
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var arc: CGFloat = 0

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.11), lineWidth: 5)
            Circle().trim(from: 0, to: reduced ? 1 : arc)
                .stroke(Color.runAccent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: Color.runAccent.opacity(0.28), radius: 8)
            Text("\(number)")
                .font(.system(size: 144, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.runAccent)
                .minimumScaleFactor(0.35).lineLimit(1)
                .scaleEffect(reduced ? 1 : 0.88 + 0.12 * arc)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 234, maxHeight: 234)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(number)"))
        .onAppear {
            guard !reduced else { return }
            withAnimation(.linear(duration: 1)) { arc = 1 }
        }
    }
}

struct RunPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reduced ? 0.965 : 1)
            .animation(reduced ? nil : .spring(response: 0.27, dampingFraction: 0.77), value: configuration.isPressed)
    }
}

extension View {
    @ViewBuilder func routeZoom(id: UUID, namespace: Namespace.ID, source: Bool, reduced: Bool) -> some View {
        if #available(iOS 18.0, *), !reduced {
            if source {
                self.matchedTransitionSource(id: id, in: namespace)
            } else {
                self.navigationTransition(.zoom(sourceID: id, in: namespace))
            }
        } else {
            self
        }
    }
}
