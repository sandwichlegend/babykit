import BabylogCore
import SwiftUI

struct IntelligenceAcknowledgmentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let baby: Baby
    let onConfirmed: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Ask uses Apple Intelligence to answer questions about \(baby.name)'s Entries. It only reads the log and can't change anything. Highlights on Data don't use Apple Intelligence.")
                        .foregroundStyle(.secondary)
                    Point(symbol: "stethoscope", title: "Not medical advice", id: "medical") {
                        Text("Highlights and Ask only describe the Entries you've logged. They aren't medical advice or a diagnosis.")
                    }
                    Point(symbol: "exclamationmark.bubble", title: "AI can make mistakes", id: "mistakes") {
                        Text("Ask's answers can miss context or get details wrong. Always check the logged numbers.")
                    }
                    Point(symbol: "phone", title: "Contact a doctor for medical issues", id: "doctor") {
                        Text("For any health concern, contact \(baby.name)'s pediatrician. In an emergency, call emergency services.")
                    }
                    Point(symbol: "lock", title: "Private processing", id: "privacy") {
                        Text(
                            "Ask runs on this iPhone or on Apple's Private Cloud Compute, which you can turn off anytime with On-Device Only in Settings. Nothing goes to a BabyKit server, and closing Ask forgets the conversation."
                        )
                    }
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    Button {
                        onConfirmed()
                        dismiss()
                    } label: {
                        Text("I Understand & Enable")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("intelligence.ack.confirm")
                    Button("Not Now") { dismiss() }
                        .accessibilityIdentifier("intelligence.ack.cancel")
                }
                .padding()
                .background(.bar)
            }
            .navigationTitle("Apple Intelligence")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct Point<Detail: View>: View {
    let symbol: String
    let title: LocalizedStringResource
    let id: String
    @ViewBuilder let detail: Detail

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .frame(minWidth: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                detail
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("intelligence.ack.\(id)")
    }
}
