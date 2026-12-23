import BabylogCore
import SwiftUI
import UIKit

struct AskSheet: View {
    @Environment(\.outfitLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    let baby: Baby
    let controller: AskSessionController
    @State private var question = ""
    @FocusState private var isTyping: Bool
    @State private var isKeyboardShown = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if let seed = controller.seedHighlight {
                            seedCard(seed, compact: !controller.messages.isEmpty)
                        }
                        if controller.messages.isEmpty {
                            starters
                        }
                        ForEach(controller.messages) { message in
                            MessageRow(message: message)
                                .id(message.id)
                        }
                        if controller.isResponding {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Checking \(controller.babyName)'s log…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 4)
                            .accessibilityIdentifier("ask.responding")
                        }
                        if let error = controller.errorMessage {
                            Text(error)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("ask.error")
                        }
                        if let notice = controller.quotaNotice {
                            quotaBanner(notice)
                        }
                        if controller.approachingContextLimit || controller.needsResetForContextLimit {
                            contextLimitBanner
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, controller.messages.isEmpty ? 20 : 12)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: controller.messages.last?.id) {
                    guard let question = controller.messages.last(where: { $0.role == .member }) else { return }
                    withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(question.id, anchor: .top) }
                }
            }
            .outfitGround(.data)
            .safeAreaInset(edge: .bottom, spacing: 0) { composerFooter }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                isKeyboardShown = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
                isKeyboardShown = false
            }
            .navigationTitle("Ask about \(controller.babyName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("ask.done")
                }
                if !controller.messages.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            controller.resetConversation()
                        } label: {
                            Image(systemName: "square.and.pencil")
                        }
                        .accessibilityLabel("New question")
                        .accessibilityIdentifier("ask.reset")
                    }
                }
            }
        }
        .onDisappear { controller.close() }
    }

    private func seedCard(_ seed: Highlight, compact: Bool) -> some View {
        let style = seed.routine.style
        return HStack(alignment: .top, spacing: 12) {
            KindIcon(asset: style.asset, symbol: style.symbol, tint: style.tint, size: 32, badge: true)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                if !compact {
                    Text("Highlight")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text(compact ? "About “\(seed.headline)”" : seed.headline)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                if !compact {
                    Text(seed.windowLabel)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .homeCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ask.seed")
    }

    private var starters: some View {
        let suggestions = controller.starterQuestions
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                if controller.seedHighlight == nil {
                    BabyAvatarView(baby: baby, size: 48)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(suggestions.isEmpty ? "What would you like to know?" : "Suggested questions")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(suggestions.isEmpty ? "Ask about feeds, sleep, diapers, growth, or notes." : "Tap to ask. Touch and hold to edit.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 4)

            ForEach(suggestions.enumerated(), id: \.offset) { index, starter in
                Button {
                    send(starter)
                } label: {
                    HStack(spacing: 12) {
                        Text(starter)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.tint)
                            .frame(width: 30, height: 30)
                            .background(.tint.opacity(0.12), in: .circle)
                            .accessibilityHidden(true)
                    }
                    .padding(14)
                    .homeCard()
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Edit question", systemImage: "pencil") {
                        question = starter
                        isTyping = true
                    }
                }
                .disabled(controller.isResponding)
                .accessibilityHint("Sends this question")
                .accessibilityIdentifier("ask.starter.\(index)")
            }
        }
    }

    private func quotaBanner(_ notice: QuotaNotice) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Switched to on-device processing", systemImage: "iphone")
                .font(.subheadline.weight(.semibold))
            Text("Private Cloud Compute reached today's iCloud limit, so Ask switched to processing on this iPhone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let reset = notice.resetDate {
                Text("The limit resets \(reset.formatted(date: .abbreviated, time: .shortened)).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if notice.requestMore != nil {
                Button("View Quota Options") { controller.requestMoreQuota() }
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("ask.quotaSuggestion")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .homeCard()
        .accessibilityIdentifier("ask.quotaNotice")
    }

    private var contextLimitBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(
                controller.needsResetForContextLimit
                    ? "This conversation reached the on-device length limit. Start a new question to keep asking."
                    : "This conversation is nearing the on-device length limit. Start a new question soon."
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
            Button("New question") { controller.resetConversation() }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .accessibilityIdentifier("ask.newQuestion")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .homeCard()
        .accessibilityIdentifier("ask.contextLimit")
    }

    private var composerFooter: some View {
        let blocked = controller.isResponding || controller.needsResetForContextLimit
        let canSend = !blocked && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let prompt: LocalizedStringKey = controller.messages.isEmpty ? "Ask about \(controller.babyName)'s log" : "Ask a follow-up"
        return VStack(spacing: 10) {
            HStack(spacing: 8) {
                TextField(prompt, text: $question)
                    .textFieldStyle(.plain)
                    .focused($isTyping)
                    .submitLabel(.send)
                    .onSubmit { send(question) }
                    .padding(.leading, 16)
                    .padding(.vertical, 10)
                    .accessibilityIdentifier("ask.input")

                Button {
                    send(question)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(canSend ? Color.white : Color.secondary)
                        .frame(width: 32, height: 32)
                        .background(canSend ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary), in: .circle)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .disabled(!canSend)
                .accessibilityLabel("Send")
                .accessibilityIdentifier("ask.send")
            }
            .disabled(blocked)
            .glassEffect(.regular.interactive(), in: .capsule)

            if !isKeyboardShown {
                VStack(alignment: .leading, spacing: 4) {
                    NoticeLine(symbol: "lock", text: "Private and temporary. Clears when closed.")
                        .accessibilityIdentifier("ask.privacyNotice")
                    NoticeLine(symbol: "stethoscope", text: "Not medical advice. Contact \(controller.babyName)'s pediatrician or emergency services.")
                        .accessibilityIdentifier("ask.medicalWarning")
                }
                .padding(.horizontal, 8)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(look.groundFill)
    }

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        question = ""
        isTyping = false
        Task { await controller.send(trimmed) }
    }
}

private struct NoticeLine: View {
    let symbol: String
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol)
                .frame(width: 16)
        }
        .font(.caption)
        .foregroundStyle(.primary.opacity(0.65))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isStaticText)
    }
}

private struct MessageRow: View {
    @Environment(\.outfitLook) private var look
    let message: AskMessage

    var body: some View {
        switch message.role {
        case .member:
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 10)
                    .background(look.brand.opacity(0.15), in: .rect(cornerRadius: 20))
                    .accessibilityIdentifier("ask.question")
            }
        case .answer:
            VStack(alignment: .leading, spacing: 10) {
                ForEach(message.text.split(whereSeparator: \.isNewline).enumerated(), id: \.offset) { _, paragraph in
                    Text(verbatim: String(paragraph))
                }
            }
            .font(.body)
            .lineSpacing(3)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(message.text)
            .accessibilityIdentifier("ask.answer")
        }
    }
}
