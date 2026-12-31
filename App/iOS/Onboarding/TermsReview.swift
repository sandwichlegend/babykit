import SwiftUI

struct TermsReview: View {
    @Environment(AppModel.self) private var model
    @State private var path: [LegalDocument] = []

    var body: some View {
        NavigationStack(path: $path) {
            step(.terms)
                .navigationDestination(for: LegalDocument.self) { document in
                    step(document)
                }
        }
    }

    private func step(_ document: LegalDocument) -> some View {
        ReviewPage(document: document) {
            switch document {
            case .terms: path.append(.privacy)
            case .privacy: path.append(.license)
            case .license: model.agreeToTerms()
            }
        }
    }
}

private struct ReviewPage: View {
    private enum ReadProgress {
        case incomplete, fits, scrolledToEnd
    }

    let document: LegalDocument
    let advance: () -> Void
    @State private var readProgress = ReadProgress.incomplete

    private var action: LocalizedStringKey {
        switch document {
        case .terms: "Continue to Privacy Policy"
        case .privacy: "Continue to MIT License"
        case .license: "I agree"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LegalDocumentText(document: document)
                    if document == .license {
                        Divider()
                        Text("Your agreement").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text("BabyKit is provided “as is” without warranty. It does not provide medical advice, diagnosis, or treatment.")
                        Text("Family sharing uses iCloud. Every Member can read every Entry and Note.")
                        Text("By tapping “I agree” you accept the Terms of Use, including the disclaimer and MIT License.")
                    }
                }
                .padding(20)
            }
            .onScrollGeometryChange(for: ReadProgress.self) { geometry in
                let height = geometry.contentSize.height
                guard height > 0, geometry.containerSize.height > 0 else { return .incomplete }
                if height <= geometry.containerSize.height { return .fits }
                return geometry.visibleRect.maxY >= height - 1 ? .scrolledToEnd : .incomplete
            } action: { _, progress in
                if readProgress != .scrolledToEnd { readProgress = progress }
            }
            .homeCard()
            .frame(maxWidth: 660)
            .padding(.horizontal, 16)
            VStack(spacing: 0) {
                Label("Scroll to the end to continue", systemImage: "arrow.down")
                    .font(.footnote.weight(.medium))
                    .padding(.top, 12)
                    .opacity(readProgress == .incomplete ? 1 : 0)
                    .accessibilityHidden(readProgress != .incomplete)
                OnboardingAction(action, perform: advance)
                    .disabled(readProgress == .incomplete)
            }
        }
        .outfitBackground(.settings)
        .navigationTitle(Text(document.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Text("Step \(document.rawValue + 1) of \(LegalDocument.allCases.count)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            }
        }
    }
}
