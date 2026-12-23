import AppIntents
import BabylogCore
import BabylogWatchCore
import Foundation

struct WatchBabyEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Baby"
    static let defaultQuery = WatchBabyQuery()

    let id: String
    let name: String

    init(_ baby: WatchBaby) {
        id = baby.id.rawValue
        name = baby.name
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct WatchBabyQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [WatchBabyEntity] {
        (WatchAppModel.shared.family?.babies ?? []).filter { identifiers.contains($0.id.rawValue) }.map(WatchBabyEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [WatchBabyEntity] {
        (WatchAppModel.shared.family?.babies ?? []).map(WatchBabyEntity.init)
    }
}

struct WatchTimerEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Timer"
    static let defaultQuery = WatchTimerQuery()

    let id: String
    let title: String

    init(_ timer: WatchTimerSummary) {
        id = timer.entryID.rawValue
        let name = timer.customCategoryName ?? String(localized: timer.kind.style.title)
        title = "\(name), started \(timer.startedAt.formatted(date: .omitted, time: .shortened)) by \(timer.loggedByName)"
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct WatchTimerQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [WatchTimerEntity] {
        WatchAppModel.shared.state.activeTimers(for: nil).filter { identifiers.contains($0.entryID.rawValue) }.map(WatchTimerEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [WatchTimerEntity] {
        WatchAppModel.shared.state.activeTimers(for: nil).map(WatchTimerEntity.init)
    }
}

enum WatchDiaperOption: String, AppEnum {
    case wet
    case dirty
    case mixed

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Diaper"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.wet: "Wet", .dirty: "Dirty", .mixed: "Mixed"]

    var contents: DiaperContents {
        switch self {
        case .wet: .wet
        case .dirty: .dirty
        case .mixed: .both
        }
    }
}

enum WatchBottleContentsOption: String, AppEnum {
    case breastMilk
    case formula
    case mixed

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Bottle contents"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.breastMilk: "Breast milk", .formula: "Formula", .mixed: "Mixed"]

    var contents: BottleContents {
        switch self {
        case .breastMilk: .breastMilk
        case .formula: .formula
        case .mixed: .mixed
        }
    }
}

enum WatchVolumeUnitOption: String, AppEnum {
    case fluidOunces
    case milliliters

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Volume unit"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .fluidOunces: "Ounces", .milliliters: "Milliliters",
    ]

    var unit: DisplayUnit {
        switch self {
        case .fluidOunces: .fluidOunces
        case .milliliters: .milliliters
        }
    }
}

enum WatchUnitOption: String, AppEnum {
    case milliliters
    case fluidOunces
    case kilograms
    case pounds
    case centimeters
    case inches

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Unit"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .milliliters: "Milliliters", .fluidOunces: "Ounces", .kilograms: "Kilograms", .pounds: "Pounds", .centimeters: "Centimeters",
        .inches: "Inches",
    ]

    var unit: DisplayUnit {
        switch self {
        case .milliliters: .milliliters
        case .fluidOunces: .fluidOunces
        case .kilograms: .kilograms
        case .pounds: .pounds
        case .centimeters: .centimeters
        case .inches: .inches
        }
    }
}

enum WatchMeasurementOption: String, AppEnum {
    case weight
    case height
    case headCircumference

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Measurement"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.weight: "Weight", .height: "Height", .headCircumference: "Head circumference"]

    var kind: MeasurementKind {
        switch self {
        case .weight: .weight
        case .height: .height
        case .headCircumference: .headCircumference
        }
    }
}

enum WatchTimerTypeOption: String, AppEnum {
    case sleep
    case breastfeed
    case pumping
    case custom

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Timer"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .sleep: "Sleep", .breastfeed: "Breastfeed", .pumping: "Pumping", .custom: "Custom category",
    ]
}

enum WatchSideTimerOption: String, AppEnum {
    case breastfeed
    case pumping

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Timer"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.breastfeed: "Breastfeed", .pumping: "Pumping"]
}

enum WatchSideOption: String, AppEnum {
    case left
    case right
    case both

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Side"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.left: "Left", .right: "Right", .both: "Both"]

    /// A Breastfeed has no Both, so it leaves the Side to the engine.
    var breast: Breast? {
        switch self {
        case .left: .left
        case .right: .right
        case .both: nil
        }
    }

    var pumpingBreast: PumpingBreast {
        switch self {
        case .left: .left
        case .right: .right
        case .both: .both
        }
    }
}

enum WatchCustomTimingOption: String, AppEnum {
    case start
    case end
    case now

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Timing"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.start: "Start", .end: "End", .now: "Log now"]

    var verb: WatchSiriSideVerb {
        switch self {
        case .start: .start
        case .end: .end
        case .now: .moment
        }
    }
}

enum WatchCareTopicOption: String, AppEnum {
    case feed
    case sleep
    case diaper

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Care"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.feed: "Feed", .sleep: "Sleep", .diaper: "Diaper change"]

    var topic: WatchCareQueryTopic {
        switch self {
        case .feed: .feed
        case .sleep: .sleep
        case .diaper: .diaper
        }
    }
}

private struct WatchSiriCannotAnswer: Error, CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { "Open BabyKit on your Watch to finish this." }
}

@MainActor
private enum WatchSiri {
    static let maxConversationTurns = 12
    static let maxBabyResolutionTurns = 4

    static func handle(_ request: WatchSiriRequest) -> WatchSiriReply {
        let model = WatchAppModel.shared
        model.bridge.activate()
        let reply = WatchSiriEngine(engine: model.engine).handle(request, now: .now)
        if case .saved = reply { model.didChange() }
        return reply
    }

    static var babies: [WatchBabyEntity] {
        (WatchAppModel.shared.family?.babies ?? []).map(WatchBabyEntity.init)
    }

    /// Asks aloud which Baby, confirming the selected one first. Returns the Baby the Member settled on.
    static func resolveBaby(_ reply: WatchSiriReply, parameter: IntentParameter<WatchBabyEntity?>) async throws -> BabyID? {
        switch reply {
        case .confirmBaby(let baby):
            if try await parameter.requestConfirmation(for: WatchBabyEntity(baby), dialog: "Is this for \(baby.name)?") { return baby.id }
            let chosen = try await parameter.requestDisambiguation(among: babies, dialog: "Which Baby?")
            return BabyID(rawValue: chosen.id)
        case .chooseBaby(let choices):
            let chosen = try await parameter.requestDisambiguation(among: choices.map(WatchBabyEntity.init), dialog: "\(reply.spokenText)")
            return BabyID(rawValue: chosen.id)
        default:
            return nil
        }
    }
}

extension AppIntent {
    /// Talks `start` through to a final reply. `answer` fills in a detail the engine asks for, by asking aloud.
    /// Declining a confirmation or cancelling throws, which ends the request with nothing saved.
    @MainActor
    fileprivate func converse(
        _ start: WatchSiriRequest,
        baby: IntentParameter<WatchBabyEntity?>,
        timer: IntentParameter<WatchTimerEntity?>? = nil,
        answer: (WatchSiriPrompt, inout WatchSiriRequest) async throws -> Void
    ) async throws -> some IntentResult & ProvidesDialog {
        var request = start
        if let named = baby.wrappedValue { request.confirmedBabyID = BabyID(rawValue: named.id) }
        for _ in 0..<WatchSiri.maxConversationTurns {
            let reply = WatchSiri.handle(request)
            switch reply {
            case .needsValue(let prompt):
                try await answer(prompt, &request)
            case .confirmBaby, .chooseBaby:
                request.confirmedBabyID = try await WatchSiri.resolveBaby(reply, parameter: baby)
            case .confirmDose(let babyID, _, let medicationID, _, let amount, let unit):
                try await requestConfirmation(actionName: .add, dialog: "\(reply.spokenText)")
                request.doseConfirmation = .confirmed(babyID: babyID, medicationID: medicationID, amount: amount, unit: unit)
            case .chooseTimer(let timers):
                guard let timer else { return .result(dialog: "\(reply.spokenText)") }
                let picked = try await timer.requestDisambiguation(among: timers.map(WatchTimerEntity.init), dialog: "\(reply.spokenText)")
                request.timerEntryID = EntryID(rawValue: picked.id)
            case .saved, .alreadyRunning, .noActiveTimer, .cancelled, .failed, .recentCare:
                return .result(dialog: "\(reply.spokenText)")
            }
        }
        throw WatchSiriCannotAnswer()
    }
}

struct WatchLogDiaperIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Diaper Change"

    @Parameter(title: "Diaper") var contents: WatchDiaperOption?
    @Parameter(title: "Baby") var baby: WatchBabyEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await converse(WatchSiriRequest(intent: .diaper(contents?.contents)), baby: $baby) { prompt, request in
            guard case .diaperContents = prompt else { throw WatchSiriCannotAnswer() }
            request.intent = .diaper(try await $contents.requestValue("\(WatchSiriReply.needsValue(prompt).spokenText)").contents)
        }
    }
}

struct WatchLogBottleIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Bottle Feed"

    @Parameter(title: "Amount") var amount: Double?
    @Parameter(title: "Unit") var unit: WatchVolumeUnitOption?
    @Parameter(title: "Contents") var contents: WatchBottleContentsOption?
    @Parameter(title: "Baby") var baby: WatchBabyEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let unit = unit?.unit
        let contents = contents?.contents
        return try await converse(WatchSiriRequest(intent: .bottle(amount: amount, unit: unit, contents: contents)), baby: $baby) { prompt, request in
            guard case .bottleAmount = prompt else { throw WatchSiriCannotAnswer() }
            let amount = try await $amount.requestValue("\(WatchSiriReply.needsValue(prompt).spokenText)")
            request.intent = .bottle(amount: amount, unit: unit, contents: contents)
        }
    }
}

struct WatchLogNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Note"

    @Parameter(title: "Note") var text: String?
    @Parameter(title: "Baby") var baby: WatchBabyEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await converse(WatchSiriRequest(intent: .note(text)), baby: $baby) { prompt, request in
            guard case .noteText = prompt else { throw WatchSiriCannotAnswer() }
            request.intent = .note(try await $text.requestValue("\(WatchSiriReply.needsValue(prompt).spokenText)"))
        }
    }
}

struct WatchLogMeasurementIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Measurement"

    @Parameter(title: "Measurement") var kind: WatchMeasurementOption?
    @Parameter(title: "Value") var value: Double?
    @Parameter(title: "Unit") var unit: WatchUnitOption?
    @Parameter(title: "Baby") var baby: WatchBabyEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let unit = unit?.unit
        return try await converse(WatchSiriRequest(intent: .measurement(kind?.kind, value: value, unit: unit)), baby: $baby) { prompt, request in
            guard case .measurement(let kind, let value, _) = request.intent else { throw WatchSiriCannotAnswer() }
            let dialog = IntentDialog("\(WatchSiriReply.needsValue(prompt).spokenText)")
            switch prompt {
            case .measurementKind:
                request.intent = .measurement(try await $kind.requestValue(dialog).kind, value: value, unit: unit)
            case .measurementValue:
                request.intent = .measurement(kind, value: try await $value.requestValue(dialog), unit: unit)
            default:
                throw WatchSiriCannotAnswer()
            }
        }
    }
}

struct WatchLogDoseIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Dose"

    @Parameter(title: "Medication") var medication: String?
    @Parameter(title: "Amount") var amount: Double?
    @Parameter(title: "Baby") var baby: WatchBabyEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await converse(WatchSiriRequest(intent: .dose(medicationName: medication, amount: amount)), baby: $baby) { prompt, request in
            guard case .dose(let name, let amount) = request.intent else { throw WatchSiriCannotAnswer() }
            let dialog = IntentDialog("\(WatchSiriReply.needsValue(prompt).spokenText)")
            switch prompt {
            case .medication:
                request.intent = .dose(medicationName: try await $medication.requestValue(dialog), amount: amount)
            case .doseAmount:
                request.intent = .dose(medicationName: name, amount: try await $amount.requestValue(dialog))
            default:
                throw WatchSiriCannotAnswer()
            }
        }
    }
}

struct WatchLogCustomCategoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Custom Category"

    @Parameter(title: "Category") var category: String?
    @Parameter(title: "Timing") var timing: WatchCustomTimingOption?
    @Parameter(title: "Value") var value: Double?
    @Parameter(title: "Baby") var baby: WatchBabyEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await converse(WatchSiriRequest(intent: .custom(categoryName: category, verb: timing?.verb, value: value)), baby: $baby) { prompt, request in
            try await answerCustom(prompt, request: &request, category: $category, timing: $timing, value: $value)
        }
    }
}

/// Fills in what a Custom category request still lacks: which category, Start, End, or now, and its number.
@MainActor
private func answerCustom(
    _ prompt: WatchSiriPrompt,
    request: inout WatchSiriRequest,
    category: IntentParameter<String?>,
    timing: IntentParameter<WatchCustomTimingOption?>?,
    value: IntentParameter<Double?>
) async throws {
    guard case .custom(let name, let verb, let number) = request.intent else { throw WatchSiriCannotAnswer() }
    let dialog = IntentDialog("\(WatchSiriReply.needsValue(prompt).spokenText)")
    switch prompt {
    case .customCategory:
        request.intent = .custom(categoryName: try await category.requestValue(dialog), verb: verb, value: number)
    case .customTiming:
        guard let timing else { throw WatchSiriCannotAnswer() }
        request.intent = .custom(categoryName: name, verb: try await timing.requestValue(dialog).verb, value: number)
    case .customValue:
        request.intent = .custom(categoryName: name, verb: verb, value: try await value.requestValue(dialog))
    default:
        throw WatchSiriCannotAnswer()
    }
}

/// Start means start: with a timer of the kind already running it changes nothing, and it never continues an ended one.
struct WatchStartTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Timer"

    @Parameter(title: "Timer") var type: WatchTimerTypeOption
    @Parameter(title: "Side") var side: WatchSideOption?
    @Parameter(title: "Category") var category: String?
    @Parameter(title: "Value") var value: Double?
    @Parameter(title: "Baby") var baby: WatchBabyEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let intent: WatchSiriIntent =
            switch type {
            case .sleep: .sleep(.start)
            case .breastfeed: .breastfeed(.start, side: side?.breast)
            case .pumping: .pumping(.start, side: side?.pumpingBreast)
            case .custom: .custom(categoryName: category, verb: .start, value: value)
            }
        return try await converse(WatchSiriRequest(intent: intent), baby: $baby) { prompt, request in
            try await answerCustom(prompt, request: &request, category: $category, timing: nil, value: $value)
        }
    }
}

/// End means end: with no timer of the kind running it creates nothing.
struct WatchEndTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "End Timer"

    @Parameter(title: "Timer") var type: WatchTimerTypeOption
    @Parameter(title: "Category") var category: String?
    @Parameter(title: "Which timer") var timer: WatchTimerEntity?
    @Parameter(title: "Baby") var baby: WatchBabyEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let intent: WatchSiriIntent =
            switch type {
            case .sleep: .sleep(.end)
            case .breastfeed: .breastfeed(.end, side: nil)
            case .pumping: .pumping(.end, side: nil)
            case .custom: .custom(categoryName: category, verb: .end, value: nil)
            }
        var request = WatchSiriRequest(intent: intent)
        request.timerEntryID = timer.map { EntryID(rawValue: $0.id) }
        return try await converse(request, baby: $baby, timer: $timer) { prompt, request in
            guard case .customCategory = prompt, case .custom(_, let verb, let value) = request.intent else { throw WatchSiriCannotAnswer() }
            request.intent = .custom(categoryName: try await $category.requestValue("\(WatchSiriReply.needsValue(prompt).spokenText)"), verb: verb, value: value)
        }
    }
}

struct WatchSwitchSideIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Side"

    @Parameter(title: "Timer") var type: WatchSideTimerOption
    @Parameter(title: "Side") var side: WatchSideOption?
    @Parameter(title: "Which timer") var timer: WatchTimerEntity?
    @Parameter(title: "Baby") var baby: WatchBabyEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let intent: WatchSiriIntent =
            switch type {
            case .breastfeed: .breastfeed(.switchSide, side: side?.breast)
            case .pumping: .pumping(.switchSide, side: side?.pumpingBreast)
            }
        var request = WatchSiriRequest(intent: intent)
        request.timerEntryID = timer.map { EntryID(rawValue: $0.id) }
        return try await converse(request, baby: $baby, timer: $timer) { _, _ in throw WatchSiriCannotAnswer() }
    }
}

/// Reads only. Includes the Watch's own saves, leaves out undone ones, and says when the Family's data may be old.
struct WatchAskRecentCareIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask About Recent Care"

    @Parameter(title: "Care") var topic: WatchCareTopicOption
    @Parameter(title: "Baby") var baby: WatchBabyEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = WatchAppModel.shared
        model.refresh()
        let siri = WatchSiriEngine(engine: model.engine)
        var babyID = baby.map { BabyID(rawValue: $0.id) }
        var confirmed = babyID != nil
        for _ in 0..<WatchSiri.maxBabyResolutionTurns {
            let reply = siri.answerRecentCare(topic.topic, babyID: babyID, confirmedBaby: confirmed, now: .now)
            switch reply {
            case .confirmBaby, .chooseBaby:
                babyID = try await WatchSiri.resolveBaby(reply, parameter: $baby)
                confirmed = true
            default:
                return .result(dialog: "\(reply.spokenText)")
            }
        }
        throw WatchSiriCannotAnswer()
    }
}
