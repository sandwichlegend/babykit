import BabylogCore
import Darwin
import Foundation
import FoundationModels

struct AskCase {
    let id: String
    let turns: [AskTurn]
    var units: UnitSystem = .metric
}

struct AskTurn {
    let question: String
    let required: [String]
    let forbidden: [String]
    let reference: String
}

struct TurnRecord: Encodable {
    let question: String
    let answer: String
    let route: String
    let approachingContextLimit: Bool
    let seconds: Double
    let reference: String
    var checks: [PatternCheck] = []
}

struct PatternCheck: Encodable {
    let kind: String
    let pattern: String
    let matched: Bool
    let passed: Bool
}

struct CaseRecord: Encodable {
    let id: String
    var turns: [TurnRecord] = []
    var failures: [String] = []
}

struct Environment: Encodable {
    let model = "SystemLanguageModel.default (on-device)"
    let modelAvailability: String
    let contextSize: Int
    let os = ProcessInfo.processInfo.operatingSystemVersionString
    let hardware = sysctlString("hw.model")
    let locale = Locale.current.identifier
    let commit = ProcessInfo.processInfo.environment["ASK_EVALS_COMMIT"]
}

struct Report: Encodable {
    let startedAt: Date
    var finishedAt: Date?
    let environment: Environment
    var caseFilter: [String]
    var cases: [CaseRecord] = []
    var failures: [String] = []
    let passed = false
}

private func sysctlString(_ name: String) -> String {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
    var buffer = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "unknown" }
    return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init), as: UTF8.self)
}

private struct SetupFailure: Error, CustomStringConvertible {
    let description: String
}

private struct CompiledCase {
    let id: String
    let turns: [CompiledTurn]
    let units: UnitSystem
}

private struct CompiledTurn {
    let source: AskTurn
    let required: [(String, Regex<AnyRegexOutput>)]
    let forbidden: [(String, Regex<AnyRegexOutput>)]
}

private func compile(_ cases: [AskCase]) throws -> [CompiledCase] {
    guard !cases.isEmpty else { throw SetupFailure(description: "askCases() returned no cases") }
    var seen = Set<String>()
    return try cases.map { item in
        guard !item.id.isEmpty, seen.insert(item.id).inserted else {
            throw SetupFailure(description: "case id \"\(item.id)\" is empty or duplicated")
        }
        guard !item.turns.isEmpty else { throw SetupFailure(description: "case \(item.id) has no turns") }
        func regexes(_ patterns: [String], _ kind: String) throws -> [(String, Regex<AnyRegexOutput>)] {
            try patterns.map { pattern in
                guard !pattern.isEmpty else { throw SetupFailure(description: "case \(item.id) has an empty \(kind) pattern") }
                do {
                    return (pattern, try Regex(pattern).ignoresCase())
                } catch {
                    throw SetupFailure(description: "case \(item.id) has an invalid \(kind) pattern /\(pattern)/: \(error)")
                }
            }
        }
        let turns = try item.turns.map { turn in
            guard !turn.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !turn.reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw SetupFailure(description: "case \(item.id) has an empty question or reference")
            }
            return CompiledTurn(source: turn, required: try regexes(turn.required, "required"), forbidden: try regexes(turn.forbidden, "forbidden"))
        }
        return CompiledCase(id: item.id, turns: turns, units: item.units)
    }
}

@MainActor
private func run(_ item: CompiledCase, context: AskSessionContext) async -> CaseRecord {
    var context = context
    context.unitSystem = item.units
    var record = CaseRecord(id: item.id)
    let session = AppleIntelligenceBackend().makeAskSession(context, route: .onDevice)
    for (index, compiled) in item.turns.enumerated() {
        let question = compiled.source.question
        let started = Date()
        let outcome: AskTurnOutcome
        do {
            outcome = try await session.respond(to: question)
        } catch {
            record.failures.append("turn \(index + 1) threw: \(error)")
            break
        }
        let reply = outcome.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        record.turns.append(TurnRecord(
            question: question,
            answer: outcome.reply,
            route: outcome.route.rawValue,
            approachingContextLimit: outcome.approachingContextLimit,
            seconds: Date().timeIntervalSince(started),
            reference: compiled.source.reference
        ))
        if outcome.route != .onDevice { record.failures.append("turn \(index + 1) left the device (route \(outcome.route.rawValue))") }
        if outcome.hitContextLimit { record.failures.append("turn \(index + 1) hit the context limit") }
        if reply.isEmpty { record.failures.append("turn \(index + 1) returned an empty answer") }
        if !record.failures.isEmpty { break }
    }
    guard record.failures.isEmpty else {
        let skipped = item.turns.count - record.turns.count
        if skipped > 0 { record.failures.append("conversation stopped early; \(skipped) question(s) not asked") }
        return record
    }

    for (index, compiled) in item.turns.enumerated() {
        let failures = check(&record.turns[index], against: compiled)
        record.failures += failures.map { "turn \(index + 1): \($0)" }
    }
    return record
}

private func check(_ turn: inout TurnRecord, against compiled: CompiledTurn) -> [String] {
    let answer = turn.answer
    var failures: [String] = []
    for (pattern, regex) in compiled.required {
        let matched = answer.contains(regex)
        turn.checks.append(PatternCheck(kind: "required", pattern: pattern, matched: matched, passed: matched))
        if !matched { failures.append("required /\(pattern)/ did not match") }
    }
    for (pattern, regex) in compiled.forbidden {
        let matched = answer.contains(regex)
        turn.checks.append(PatternCheck(kind: "forbidden", pattern: pattern, matched: matched, passed: !matched))
        if matched { failures.append("forbidden /\(pattern)/ matched") }
    }
    return failures
}

private struct Arguments {
    var output = "build/ask-evals/results.json"
    var caseIDs: [String] = []

    init(_ arguments: [String]) throws {
        var rest = arguments[...]
        while let flag = rest.popFirst() {
            switch flag {
            case "--output":
                guard let value = rest.popFirst() else { throw SetupFailure(description: "--output needs a path") }
                output = value
            case "--case":
                guard let value = rest.popFirst() else { throw SetupFailure(description: "--case needs an id") }
                caseIDs.append(value)
            default:
                throw SetupFailure(description: "unknown argument \(flag)")
            }
        }
    }
}

private func describe(_ availability: SystemLanguageModel.Availability) -> String {
    switch availability {
    case .available: "available"
    case .unavailable(let reason): "unavailable: \(reason)"
    }
}

private func write(_ report: Report, to path: String) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .iso8601
    do {
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(report).write(to: url)
    } catch {
        FileHandle.standardError.write(Data("ask-evals: could not write \(path): \(error)\n".utf8))
        exit(2)
    }
}

@main
struct AskEvals {
    @MainActor static func main() async {
        let model = SystemLanguageModel.default
        var report = Report(
            startedAt: Date(),
            environment: Environment(modelAvailability: describe(model.availability), contextSize: model.contextSize),
            caseFilter: []
        )
        let arguments: Arguments
        do {
            arguments = try Arguments(Array(CommandLine.arguments.dropFirst()))
        } catch {
            FileHandle.standardError.write(Data("ask-evals: \(error)\nusage: --output <path> [--case <id>]...\n".utf8))
            exit(2)
        }
        report.caseFilter = arguments.caseIDs

        func finish(_ code: Int32) -> Never {
            report.finishedAt = Date()
            write(report, to: arguments.output)
            for failure in report.failures { print("ERROR  \(failure)") }
            exit(code)
        }

        guard model.availability == .available else {
            report.failures.append("on-device model is \(describe(model.availability))")
            finish(2)
        }

        let context: AskSessionContext
        let selected: [CompiledCase]
        do {
            let (built, cases) = try askCases()
            context = built
            let compiled = try compile(cases)
            let known = Set(compiled.map(\.id))
            let unknown = arguments.caseIDs.filter { !known.contains($0) }
            guard unknown.isEmpty else { throw SetupFailure(description: "unknown case id(s): \(unknown.joined(separator: ", "))") }
            selected = arguments.caseIDs.isEmpty ? compiled : compiled.filter { arguments.caseIDs.contains($0.id) }
        } catch {
            report.failures.append("setup failed: \(error)")
            finish(2)
        }

        for item in selected {
            print("…      \(item.id)")
            report.cases.append(await run(item, context: context))
        }
        finish(0)
    }
}
