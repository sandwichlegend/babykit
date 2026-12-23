import SwiftUI

/// A section's title on the page canvas, with a trailing note or control in the secondary style.
struct DesignSectionHeader<Trailing: View>: View {
    let title: Text
    let trailing: Trailing

    init(_ title: LocalizedStringResource, @ViewBuilder trailing: () -> Trailing) {
        self.title = Text(title)
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            title
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .coversPrint()
            Spacer(minLength: 8)
            trailing
                .font(.subheadline)
                .coversPrint()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 3)
        .padding(.top, 8)
        .padding(.bottom, 13)
    }
}

extension DesignSectionHeader where Trailing == EmptyView {
    init(_ title: LocalizedStringResource) {
        self.init(title) { EmptyView() }
    }
}

/// One full-width row of a designed layout, drawing its own card (or none, on the page's wash) instead of the
/// List's row background.
struct DesignListRow<Content: View>: View {
    var containsCard = true
    @ViewBuilder let content: Content

    var body: some View {
        Section {
            content
                .padding(.horizontal, 8)
                .padding(.bottom, containsCard ? 10 : 0)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listSectionMargins(.horizontal, 8)
        .listSectionSpacing(containsCard ? .custom(10) : .compact)
    }
}

struct CardSection<Content: View, Header: View, Footer: View>: View {
    private let content: Content
    private let header: Header
    private let footer: Footer

    init(
        @ViewBuilder content: () -> Content,
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder footer: () -> Footer = { EmptyView() }
    ) {
        self.content = content()
        self.header = header()
        self.footer = footer()
    }

    var body: some View {
        let diameter = 2 * HomeCardModifier.radius
        Section {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    let first = row.id == rows.first?.id
                    let last = row.id == rows.last?.id
                    let insets = EdgeInsets(top: first ? 6 : 0, leading: 8, bottom: last ? 10 : 0, trailing: 8)
                    row
                        .padding(insets)
                        .listRowBackground(
                            Color.clear.homeCard()
                                .padding(.top, first ? 0 : -diameter)
                                .padding(.bottom, last ? 0 : -diameter)
                                .padding(insets)
                                .clipped()
                        )
                }
            }
        } header: {
            header.padding(.horizontal, 8)
        } footer: {
            footer.padding(.horizontal, 8)
        }
        .listSectionMargins(.horizontal, 8)
        .listSectionSpacing(16)
    }
}
