import Foundation
import SwiftParser
import SwiftSyntax

// Restrict mixed files to the declarations used on the Lock Screen. Home Screen
// captions and chart ticks also use fixedSize, but their text is static.
let targets: [String: Set<String>] = [
    "GlanceWidget.swift": [],
    "TimerLiveActivity.swift": [],
    "ActivityWidget.swift": ["CircularActivity", "RectangularActivity"],
    "WidgetParts.swift": ["TickingText", "compactElapsed"],
]

final class LockScreenLayout: SyntaxVisitor {
    var violations: [AbsolutePosition] = []

    override func visit(_ call: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        guard let member = call.calledExpression.as(MemberAccessExprSyntax.self),
              member.declName.baseName.text == "fixedSize" else { return .visitChildren }
        let horizontal = call.arguments.first { $0.label?.text == "horizontal" }
        if horizontal?.expression.trimmedDescription != "false" {
            violations.append(member.period.positionAfterSkippingLeadingTrivia)
        }
        return .visitChildren
    }
}

func violations(in source: String, file: String, scopes: Set<String>) -> [Int] {
    let tree = Parser.parse(source: source)
    let locations = SourceLocationConverter(fileName: file, tree: tree)
    let visitor = LockScreenLayout(viewMode: .sourceAccurate)
    if scopes.isEmpty {
        visitor.walk(tree)
    } else {
        var missing = scopes
        for item in tree.statements {
            let name = item.item.as(StructDeclSyntax.self)?.name.text
                ?? item.item.as(FunctionDeclSyntax.self)?.name.text
                ?? item.item.as(ExtensionDeclSyntax.self)?.extendedType.trimmedDescription
            if let name, scopes.contains(name) {
                visitor.walk(item)
                missing.remove(name)
            }
        }
        if !missing.isEmpty {
            print("\(file): update the Lock Screen lint targets for \(missing.sorted())")
            exit(1)
        }
    }
    return visitor.violations.map { locations.location(for: $0).line }
}

let example = """
struct Lock {
    var body: some View {
        // Avoid .fixedSize()
        Text(".fixedSize()")
        value.text.fixedSize(horizontal: false, vertical: true)
        value.text.fixedSize()
        value.text
            .fixedSize(
                horizontal: value.contents != nil,
                vertical: false
            )
    }
}
struct Home { var body: some View { value.text.fixedSize() } }
"""
guard violations(in: example, file: "example", scopes: ["Lock"]) == [6, 8] else {
    print("Lock Screen lint self-test failed: expected only bare and conditional horizontal fixedSize calls.")
    exit(1)
}

var failed = false
for (name, scopes) in targets.sorted(by: { $0.key < $1.key }) {
    let path = "App/Widgets/" + name
    let source = try String(contentsOfFile: path, encoding: .utf8)
    for line in violations(in: source, file: path, scopes: scopes) {
        print("\(path):\(line): error: Horizontal fixedSize can blank a ticking Lock Screen widget. Let WidgetKit constrain the width.")
        failed = true
    }
}
if failed { exit(1) }
