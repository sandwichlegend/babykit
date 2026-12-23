import SwiftUI

struct OnboardingScreen: View {
    @Environment(AppModel.self) private var model
    @State private var pickingOutfit = false

    var body: some View {
        if model.launchStage == .intro {
            NavigationStack {
                BabyKitTour { pickingOutfit = true }
                    .navigationDestination(isPresented: $pickingOutfit) {
                        OnboardingAppearance()
                    }
            }
        } else {
            TermsReview()
        }
    }
}

struct OnboardingAction: View {
    @Environment(\.isEnabled) private var isEnabled
    let label: LocalizedStringKey
    let perform: () -> Void

    init(_ label: LocalizedStringKey, perform: @escaping () -> Void) {
        self.label = label
        self.perform = perform
    }

    var body: some View {
        Button(action: perform) {
            Text(label)
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
                .foregroundStyle(isEnabled ? Color(.systemBackground) : Color.secondary)
                .padding(.vertical, 14)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .background(isEnabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .capsule)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 500)
        .padding()
        .frame(maxWidth: .infinity)
    }
}

struct ScaledPreview<Content: View>: View {
    let scale: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        PreviewLayout(scale: scale) {
            content().scaleEffect(scale)
        }
    }
}

private struct PreviewLayout: Layout {
    let scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let original = ProposedViewSize(width: proposal.width.map { $0 / scale }, height: nil)
        let size = subviews[0].sizeThatFits(original)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(width: bounds.width / scale, height: nil))
    }
}
