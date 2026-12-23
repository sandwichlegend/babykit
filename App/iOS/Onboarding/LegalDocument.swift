import SwiftUI

enum LegalDocument: Int, CaseIterable {
    case terms, privacy, license

    static let termsVersion = "1"

    var title: LocalizedStringResource {
        switch self {
        case .terms: "Terms of Use"
        case .privacy: "Privacy Policy"
        case .license: "MIT License"
        }
    }

    private var files: [String] {
        switch self {
        case .terms: ["terms-of-use.md"]
        case .privacy: ["privacy-policy.md"]
        case .license: ["LICENSE", "NOTICE"]
        }
    }

    var paragraphs: [String] {
        files.flatMap { file -> [String] in
            guard let url = Bundle.main.url(forResource: file, withExtension: nil),
                  let text = try? String(contentsOf: url, encoding: .utf8)
            else { preconditionFailure("Missing bundled document: \(file)") }
            return text.components(separatedBy: "\n\n").map {
                $0.split(separator: "\n").joined(separator: " ")
            }.filter { !$0.isEmpty }
        }
    }
}

struct LegalDocumentLinks: View {
    var body: some View {
        ForEach(LegalDocument.allCases, id: \.self) { document in
            NavigationLink {
                LegalDocumentScreen(document: document)
            } label: {
                Text(document.title)
            }
        }
    }
}

private struct LegalDocumentScreen: View {
    let document: LegalDocument

    var body: some View {
        ScrollView {
            LegalDocumentText(document: document)
                .padding()
        }
        .navigationTitle(Text(document.title))
    }
}

struct LegalDocumentText: View {
    let document: LegalDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(document.paragraphs.dropFirst().enumerated()), id: \.offset) { _, paragraph in
                if paragraph.hasPrefix("#") {
                    Text(verbatim: String(paragraph.drop(while: { $0 == "#" || $0 == " " })))
                        .font(.title3.bold())
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    Text((try? AttributedString(markdown: paragraph)) ?? AttributedString(paragraph))
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: 640, alignment: .leading)
    }
}
