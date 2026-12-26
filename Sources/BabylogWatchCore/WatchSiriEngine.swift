import BabylogCore
import Foundation

public enum WatchSiriTimerVerb: String, Codable, Hashable, Sendable {
    case start
    case end
}

public enum WatchSiriSideVerb: String, Codable, Hashable, Sendable {
    case start
    case switchSide
    case end
    case moment
}

/// What the Member asked Siri to log, with whatever details they have said so far.
public enum WatchSiriIntent: Equatable, Sendable {
    case diaper(DiaperContents?)
    /// `unit` defaults to the Member's volume unit.
    case bottle(amount: Double?, unit: DisplayUnit?, contents: BottleContents?)
    case note(String?)
    /// `unit` defaults to the Member's unit for the kind.
    case measurement(MeasurementKind?, value: Double?, unit: DisplayUnit?)
    /// `amount` defaults to the Baby's Default dose, which Siri reads back before saving.
    case dose(medicationName: String?, amount: Double?)
    case sleep(WatchSiriTimerVerb)
    case breastfeed(WatchSiriSideVerb, side: Breast?)
    case pumping(WatchSiriSideVerb, side: PumpingBreast?)
    /// `verb` is ignored for a Moment category. `.switchSide` doesn't apply.
    case custom(categoryName: String?, verb: WatchSiriSideVerb?, value: Double?)
}

/// The exact Dose details Siri read back and the Member accepted or declined.
public enum WatchDoseConfirmation: Equatable, Sendable {
    case declined
    case confirmed(babyID: BabyID, medicationID: MedicationID, amount: Double, unit: MedicationUnit)
}

/// One turn of a Siri conversation. The App Intent asks again with more filled in until a reply is final.
public struct WatchSiriRequest: Equatable, Sendable {
    /// The same for every turn and retry of one request, so it saves at most once.
    public var requestID: UUID
    public var intent: WatchSiriIntent
    /// The Baby the Member named, if they did.
    public var babyName: String?
    /// The Baby the Member confirmed or chose aloud.
    public var confirmedBabyID: BabyID?
    /// For a Dose: `nil` until asked, then the exact read-back the Member accepted or declined.
    public var doseConfirmation: WatchDoseConfirmation?
    /// The Member chose not to give an optional number.
    public var skipsValue: Bool
    /// Picks one timer when several of the kind run.
    public var timerEntryID: EntryID?
    public var isCancelled: Bool

    public init(
        requestID: UUID = UUID(),
        intent: WatchSiriIntent,
        babyName: String? = nil,
        confirmedBabyID: BabyID? = nil,
        doseConfirmation: WatchDoseConfirmation? = nil,
        skipsValue: Bool = false,
        timerEntryID: EntryID? = nil,
        isCancelled: Bool = false
    ) {
        self.requestID = requestID
        self.intent = intent
        self.babyName = babyName
        self.confirmedBabyID = confirmedBabyID
        self.doseConfirmation = doseConfirmation
        self.skipsValue = skipsValue
        self.timerEntryID = timerEntryID
        self.isCancelled = isCancelled
    }
}

/// A detail Siri asks for. It never fills one in itself.
public enum WatchSiriPrompt: Equatable, Sendable {
    case diaperContents
    case bottleAmount
    case noteText
    case measurementKind
    case measurementValue(MeasurementKind)
    /// The Medications to pick from: all of them, or the ones the name matched.
    case medication([String])
    case doseAmount(medication: String)
    /// The Custom categories to pick from: all of them, or the ones the name matched.
    case customCategory([String])
    case customTiming(category: String)
    case customValue(category: String, unit: String?)
}

public struct WatchSiriSaved: Equatable, Sendable {
    public var action: WatchPendingAction
    public var babyName: String
    /// Whether the iPhone has confirmed it. Until then it is saved on the Watch only.
    public var isConfirmedByPhone: Bool
}

public struct WatchRecentCareAnswer: Equatable, Sendable {
    public enum Finding: Equatable, Sendable {
        case running(WatchRecentEntry)
        case latest(WatchRecentEntry)
        /// The Watch knows of none. Only a fresh snapshot makes that mean none was logged.
        case noneKnown
        /// The Watch has no Family data from the iPhone yet.
        case unavailable
    }

    public var topic: WatchCareQueryTopic
    public var babyName: String?
    public var finding: Finding
    public var isStale: Bool
    public var lastUpdated: Date?
    public var spokenText: String
}

public enum WatchSiriReply: Equatable, Sendable {
    case needsValue(WatchSiriPrompt)
    case confirmBaby(WatchBaby)
    case chooseBaby([WatchBaby])
    /// Read back before any Dose is saved, every time.
    case confirmDose(babyID: BabyID, babyName: String, medicationID: MedicationID, medication: String, amount: Double, unit: MedicationUnit)
    case chooseTimer([WatchTimerSummary])
    case saved(WatchSiriSaved)
    /// A timer of this kind already runs, so Start changed nothing.
    case alreadyRunning(WatchTimerSummary)
    /// No timer of this kind runs, so End or Switch Side changed nothing.
    case noActiveTimer
    case cancelled
    case failed(String)
    case recentCare(WatchRecentCareAnswer)

    /// What Siri says.
    public var spokenText: String {
        switch self {
        case .needsValue(let prompt): prompt.question
        case .confirmBaby(let baby): "Is this for \(baby.name)?"
        case .chooseBaby(let babies): "Which Baby: \(babies.map(\.name).formatted(.list(type: .or)))?"
        case .confirmDose(_, let babyName, _, let medication, let amount, let unit):
            "Log \(WatchText.dose(amount, unit)) of \(medication) for \(babyName)?"
        case .chooseTimer(let timers): "Which one? \(timers.count) are running."
        case .saved(let saved):
            saved.isConfirmedByPhone
                ? "Saved \(saved.action.displayTitle) for \(saved.babyName). Your iPhone has it."
                : "Saved \(saved.action.displayTitle) for \(saved.babyName) on your Watch. It goes to your iPhone when it's in reach."
        case .alreadyRunning(let timer): "\(timer.customCategoryName ?? WatchSiriEngine.name(of: timer.kind)) is already running."
        case .noActiveTimer: "Nothing like that is running, so nothing changed."
        case .cancelled: "OK, nothing was saved."
        case .failed(let reason): reason
        case .recentCare(let answer): answer.spokenText
        }
    }
}

extension WatchSiriPrompt {
    var question: String {
        switch self {
        case .diaperContents: "Wet, dirty, or mixed?"
        case .bottleAmount: "How much was in the bottle?"
        case .noteText: "What should the Note say?"
        case .measurementKind: "Weight, height, or head circumference?"
        case .measurementValue(let kind): "What's the \(WatchSiriEngine.name(of: kind))?"
        case .medication(let names): names.isEmpty ? "Which Medication?" : "Which Medication: \(names.formatted(.list(type: .or)))?"
        case .doseAmount(let medication): "How much \(medication)?"
        case .customCategory(let names): names.isEmpty ? "Which category?" : "Which one: \(names.formatted(.list(type: .or)))?"
        case .customTiming(let category): "Start \(category), end it, or log it now?"
        case .customValue(let category, let unit): "What's the \(category) value\(unit.map { " in \($0)" } ?? "")?"
        }
    }
}

/// Siri on the Watch. Saves through the same ``WatchLocalEngine`` as a tap, so they queue and deliver alike.
/// Nothing is saved until the request has every detail and every confirmation it needs.
public struct WatchSiriEngine {
    public let engine: WatchLocalEngine

    public init(engine: WatchLocalEngine) {
        self.engine = engine
    }

    public func handle(_ request: WatchSiriRequest, now: Date) -> WatchSiriReply {
        if request.isCancelled { return .cancelled }
        if let earlier = engine.action(forRequest: request.requestID) { return saved(earlier) }
        let resolved = engine.resolvedState(now: now)
        guard let family = resolved.family else { return .failed("Set up BabyKit on your iPhone first, then try again.") }
        let baby: WatchBaby
        switch resolveBaby(request.babyName, confirmed: request.confirmedBabyID, family: family, selected: resolved.selectedBaby) {
        case .success(let found): baby = found
        case .failure(let ask): return ask.reply
        }
        do {
            return try handle(request, baby: baby, family: family, resolved: resolved, now: now)
        } catch let error as WatchEngineError {
            return .failed(Self.explanation(of: error))
        } catch {
            return .failed("That couldn't be saved on your Watch.")
        }
    }

    private struct Ask: Error {
        var reply: WatchSiriReply
    }

    /// The Baby named, the one confirmed, or the only one. With several and none named, the Member confirms first.
    private func resolveBaby(_ name: String?, confirmed: BabyID?, family: WatchFamilyState, selected: WatchBaby?) -> Result<WatchBaby, Ask> {
        if let confirmed, let baby = family.baby(confirmed) { return .success(baby) }
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            let matches = family.babies.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            if matches.count == 1 { return .success(matches[0]) }
            return .failure(Ask(reply: .chooseBaby(matches.isEmpty ? family.babies : matches)))
        }
        if family.babies.count == 1 { return .success(family.babies[0]) }
        if let selected { return .failure(Ask(reply: .confirmBaby(selected))) }
        return .failure(Ask(reply: .chooseBaby(family.babies)))
    }

    private func handle(_ request: WatchSiriRequest, baby: WatchBaby, family: WatchFamilyState, resolved: WatchResolvedState, now: Date) throws
        -> WatchSiriReply
    {
        let id = request.requestID
        switch request.intent {
        case .diaper(let contents):
            guard let contents else { return .needsValue(.diaperContents) }
            return saved(try engine.log(.diaper(DiaperChange(at: now, contents: contents)), for: baby.id, requestID: id, now: now))

        case .bottle(let amount, let unit, let contents):
            guard let amount else { return .needsValue(.bottleAmount) }
            let resolvedUnit = unit ?? family.unitSystem.volume
            guard resolvedUnit == .milliliters || resolvedUnit == .fluidOunces else {
                return .failed("Use fl oz or mL for a Bottle feed.")
            }
            let volume = Volume(amount, resolvedUnit)
            let bottle = BottleFeed(at: now, amount: volume, contents: contents ?? baby.latestBottleContents)
            return saved(try engine.log(.bottle(bottle), for: baby.id, requestID: id, now: now))

        case .note(let text):
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .needsValue(.noteText) }
            return saved(try engine.log(.note(Note(at: now)), notes: text, for: baby.id, requestID: id, now: now))

        case .measurement(let kind, let value, let unit):
            guard let kind else { return .needsValue(.measurementKind) }
            guard let value else { return .needsValue(.measurementValue(kind)) }
            let unit = unit ?? family.unitSystem.chartUnit(for: kind)
            let metric = unit.metric(from: value)
            let fits =
                switch kind {
                case .weight: unit == .kilograms || unit == .pounds
                case .height, .headCircumference: unit == .centimeters || unit == .inches
                }
            guard fits else { return .failed("That unit doesn't measure \(Self.name(of: kind)).") }
            return saved(try engine.log(.measurement(BabyMeasurement(at: now, kind: kind, value: metric)), for: baby.id, requestID: id, now: now))

        case .dose(let name, let amount):
            let medication: WatchMedication
            switch pick(name, from: family.medications, named: \.name) {
            case .success(let found): medication = found
            case .failure(let names):
                if let name, family.archivedMedications.contains(where: { $0.name.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame }) {
                    return .failed("\(name) is Archived, so the Dose wasn't saved.")
                }
                if family.medications.isEmpty {
                    return .failed("Add a Medication in BabyKit on your iPhone first.")
                }
                return .needsValue(.medication(names.names))
            }
            switch request.doseConfirmation {
            case .declined?:
                return .cancelled
            case .confirmed(let confirmedBabyID, let confirmedMedicationID, let confirmedAmount, let confirmedUnit)?:
                guard confirmedAmount.isFinite, confirmedAmount > 0 else {
                    return .failed("The amount must be more than zero.")
                }
                let matchesExplicit = amount == nil || amount == confirmedAmount
                if confirmedBabyID == baby.id, confirmedMedicationID == medication.id, confirmedUnit == medication.unit, matchesExplicit {
                    return saved(try engine.log(.dose(Dose(medicationID: medication.id, at: now, amount: confirmedAmount)), for: baby.id, requestID: id, now: now))
                }
                let freshAmount = amount ?? baby.defaultDoses[medication.id]
                guard let freshAmount else { return .needsValue(.doseAmount(medication: medication.name)) }
                guard freshAmount.isFinite, freshAmount > 0 else { return .failed("The amount must be more than zero.") }
                return .confirmDose(
                    babyID: baby.id,
                    babyName: baby.name,
                    medicationID: medication.id,
                    medication: medication.name,
                    amount: freshAmount,
                    unit: medication.unit
                )
            case nil:
                guard let resolvedAmount = amount ?? baby.defaultDoses[medication.id] else {
                    return .needsValue(.doseAmount(medication: medication.name))
                }
                guard resolvedAmount.isFinite, resolvedAmount > 0 else {
                    return .failed("The amount must be more than zero.")
                }
                return .confirmDose(
                    babyID: baby.id,
                    babyName: baby.name,
                    medicationID: medication.id,
                    medication: medication.name,
                    amount: resolvedAmount,
                    unit: medication.unit
                )
            }

        case .sleep(.start):
            return started(try engine.start(.sleep(Sleep(start: now)), for: baby.id, requestID: id, now: now))
        case .sleep(.end):
            return try end(.sleep, request: request, baby: baby, resolved: resolved, now: now)

        case .breastfeed(let verb, let side):
            switch verb {
            case .start:
                let payload = EntryPayload.breastfeed(Breastfeed(sides: [Side(breast: side ?? baby.suggestedBreastSide, start: now)]))
                return started(try engine.start(payload, for: baby.id, requestID: id, now: now))
            case .moment:
                let payload = EntryPayload.breastfeed(Breastfeed(.moment(at: now, sides: [side ?? baby.suggestedBreastSide])))
                return saved(try engine.log(payload, for: baby.id, requestID: id, now: now))
            case .end:
                return try end(.side, request: request, baby: baby, resolved: resolved, now: now)
            case .switchSide:
                switch singleActiveTimer(.side, request: request, baby: baby, resolved: resolved) {
                case .success(let timer):
                    return saved(try engine.switchBreastfeedSide(timer.entryID, to: side, requestID: id, now: now))
                case .failure(let ask):
                    return ask.reply
                }
            }

        case .pumping(let verb, let side):
            switch verb {
            case .start:
                let payload = EntryPayload.pumping(PumpingSession(sides: [Side(breast: side ?? .start, start: now)]))
                return started(try engine.start(payload, for: baby.id, requestID: id, now: now))
            case .moment:
                let payload = EntryPayload.pumping(PumpingSession(.moment(at: now, sides: [side ?? .start])))
                return saved(try engine.log(payload, for: baby.id, requestID: id, now: now))
            case .end:
                return try end(.pumping, request: request, baby: baby, resolved: resolved, now: now)
            case .switchSide:
                switch singleActiveTimer(.pumping, request: request, baby: baby, resolved: resolved) {
                case .success(let timer):
                    guard let target = side ?? timer.activePumpingBreast?.opposite else { return .failed("Which Side: left or right?") }
                    return saved(try engine.switchPumpingSide(timer.entryID, to: target, requestID: id, now: now))
                case .failure(let ask):
                    return ask.reply
                }
            }

        case .custom(let name, let verb, let value):
            if family.categories.isEmpty {
                return verb == .end ? .noActiveTimer : .failed("Add a Custom category in BabyKit on your iPhone first.")
            }
            let category: WatchCustomCategory
            switch pick(name, from: family.categories, named: \.name) {
            case .success(let found): category = found
            case .failure(let choices): return .needsValue(.customCategory(choices.names))
            }
            if category.mode == .moment {
                if verb == .end { return .noActiveTimer }
                let wantsValue = category.tracksNumber && value == nil && !request.skipsValue
                let customValue = category.tracksNumber ? value : nil
                if wantsValue { return .needsValue(.customValue(category: category.name, unit: category.unit)) }
                let entry = CustomEntry(categoryID: category.id, timing: .moment(at: now), value: customValue)
                return saved(try engine.log(.custom(entry), for: baby.id, requestID: id, now: now))
            }
            let wantsValue = category.tracksNumber && value == nil && !request.skipsValue
            let customValue = category.tracksNumber ? value : nil
            switch verb {
            case nil, .switchSide?:
                return .needsValue(.customTiming(category: category.name))
            case .end?:
                return try end(.custom(category.id), request: request, baby: baby, resolved: resolved, now: now)
            case .start?:
                if wantsValue { return .needsValue(.customValue(category: category.name, unit: category.unit)) }
                let entry = category.customCategory.newEntry(at: now, value: customValue)
                return started(try engine.start(.custom(entry), for: baby.id, requestID: id, now: now))
            case .moment?:
                if wantsValue { return .needsValue(.customValue(category: category.name, unit: category.unit)) }
                let entry = CustomEntry(categoryID: category.id, timing: .moment(at: now), value: customValue)
                return saved(try engine.log(.custom(entry), for: baby.id, requestID: id, now: now))
            }
        }
    }

    /// Ends the one running timer of `kind`. End never starts anything, and with several running the Member picks.
    private func end(_ kind: TimerKind, request: WatchSiriRequest, baby: WatchBaby, resolved: WatchResolvedState, now: Date) throws -> WatchSiriReply {
        switch singleActiveTimer(kind, request: request, baby: baby, resolved: resolved) {
        case .success(let timer):
            return saved(try engine.endTimer(timer.entryID, requestID: request.requestID, now: now))
        case .failure(let ask):
            return ask.reply
        }
    }

    private func singleActiveTimer(
        _ kind: TimerKind,
        request: WatchSiriRequest,
        baby: WatchBaby,
        resolved: WatchResolvedState
    ) -> Result<WatchTimerSummary, Ask> {
        let matching = resolved.activeTimers(for: baby.id).filter { $0.timerKind == kind }
        if let requestedID = request.timerEntryID {
            guard let picked = matching.first(where: { $0.entryID == requestedID }) else {
                return .failure(Ask(reply: .noActiveTimer))
            }
            return .success(picked)
        }
        if matching.count == 1 { return .success(matching[0]) }
        if matching.isEmpty { return .failure(Ask(reply: .noActiveTimer)) }
        return .failure(Ask(reply: .chooseTimer(matching.sorted { $0.startedAt > $1.startedAt })))
    }

    /// The one item named `name`, ignoring case. Otherwise the names to ask the Member to pick from.
    private func pick<Item>(_ name: String?, from items: [Item], named: KeyPath<Item, String>) -> Result<Item, NameChoices> {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return .failure(NameChoices(names: items.map { $0[keyPath: named] }))
        }
        let matches = items.filter { $0[keyPath: named].caseInsensitiveCompare(name) == .orderedSame }
        if matches.count == 1 { return .success(matches[0]) }
        return .failure(NameChoices(names: (matches.isEmpty ? items : matches).map { $0[keyPath: named] }))
    }

    private struct NameChoices: Error {
        var names: [String]
    }

    private func started(_ result: WatchStartResult) -> WatchSiriReply {
        switch result {
        case .started(let action): saved(action)
        case .alreadyRunning(let timer): .alreadyRunning(timer)
        }
    }

    private func saved(_ action: WatchPendingAction) -> WatchSiriReply {
        if case .rejected(let reason) = action.deliveryState { return .failed(reason.explanation) }
        let isConfirmed = if case .savedOnPhone = action.deliveryState { true } else { false }
        let babyName = engine.resolvedState(now: action.createdAt).family?.baby(action.babyID)?.name ?? ""
        return .saved(WatchSiriSaved(action: action, babyName: babyName, isConfirmedByPhone: isConfirmed))
    }

    /// Answers "When did Robin last feed?" from the snapshot and the Watch's own saves, undone ones left out.
    /// Never saves anything, and says when the Watch's view of the Family may be out of date.
    public func answerRecentCare(_ topic: WatchCareQueryTopic, babyID: BabyID?, confirmedBaby: Bool, now: Date) -> WatchSiriReply {
        let resolved = engine.resolvedState(now: now)
        guard let family = resolved.family else {
            return .recentCare(
                WatchRecentCareAnswer(
                    topic: topic, babyName: nil, finding: .unavailable, isStale: resolved.isStale, lastUpdated: resolved.lastUpdated,
                    spokenText: "Your Watch doesn't have your Family's recent care yet. Open BabyKit on your iPhone, then ask again."
                )
            )
        }
        guard let baby = (babyID ?? resolved.selectedBabyID).flatMap(family.baby) else { return .chooseBaby(family.babies) }
        if family.babies.count > 1, !confirmedBaby { return .confirmBaby(baby) }
        let finding: WatchRecentCareAnswer.Finding =
            switch resolved.latest(topic, for: baby.id) {
            case let entry? where entry.isRunning: .running(entry)
            case let entry?: .latest(entry)
            case nil: .noneKnown
            }
        return .recentCare(
            WatchRecentCareAnswer(
                topic: topic,
                babyName: baby.name,
                finding: finding,
                isStale: resolved.isStale,
                lastUpdated: resolved.lastUpdated,
                spokenText: Self.spoken(finding, topic: topic, babyName: baby.name, isStale: resolved.isStale, lastUpdated: resolved.lastUpdated, now: now)
            )
        )
    }

    static func spoken(_ finding: WatchRecentCareAnswer.Finding, topic: WatchCareQueryTopic, babyName: String, isStale: Bool, lastUpdated: Date?, now: Date)
        -> String
    {
        let topicName =
            switch topic {
            case .feed: "Feed"
            case .sleep: "Sleep"
            case .diaper: "Diaper change"
            }
        let staleNote =
            lastUpdated.map { "Your Watch last heard from your iPhone \(WatchText.ago(now.timeIntervalSince($0))), so there may be newer ones." }
            ?? "Your Watch hasn't heard from your iPhone, so there may be newer ones."
        switch finding {
        case .running(let entry):
            let text = "\(babyName)'s \(entry.summary) started \(WatchText.ago(now.timeIntervalSince(entry.startedAt))) and is still going."
            return isStale ? "\(text) \(staleNote)" : text
        case .latest(let entry):
            let text: String
            if topic == .sleep, let endedAt = entry.endedAt {
                text = "\(babyName)'s last Sleep ended \(WatchText.ago(now.timeIntervalSince(endedAt)))."
            } else {
                text = "\(babyName)'s last \(topicName) was \(entry.summary), \(WatchText.ago(now.timeIntervalSince(entry.startedAt)))."
            }
            return isStale ? "\(text) \(staleNote)" : text
        case .noneKnown:
            return isStale ? "Your Watch doesn't know of a \(topicName) for \(babyName). \(staleNote)" : "No \(topicName) logged for \(babyName) yet."
        case .unavailable:
            return "Your Watch doesn't have your Family's recent care yet."
        }
    }

    static func name(of kind: EntryKind) -> String {
        switch kind {
        case .diaper: "Diaper change"
        case .breastfeed: "Breastfeed"
        case .bottle: "Bottle feed"
        case .pumping: "Pumping"
        case .sleep: "Sleep"
        case .measurement: "Measurement"
        case .custom: "Custom category"
        case .dose: "Dose"
        case .note: "Note"
        }
    }

    static func name(of kind: MeasurementKind) -> String {
        switch kind {
        case .weight: "weight"
        case .height: "height"
        case .headCircumference: "head circumference"
        }
    }

    static func explanation(of error: WatchEngineError) -> String {
        switch error {
        case .notSetUp: "Set up BabyKit on your iPhone first, then try again."
        case .noBabySelected, .babyUnavailable: "That Baby isn't in your Family on this Watch."
        case .invalid(let reason): reason
        case .medicationUnavailable: "That Medication is Archived, so the Dose wasn't saved."
        case .categoryUnavailable: "That category was deleted, so nothing was saved."
        case .timerNotFound: "That timer has already ended."
        case .notContinuable: "That session ended too long ago to continue."
        case .nothingToUndo, .undoExpired: "There's nothing to undo."
        case .permissionDenied: "You can only delete entries you logged."
        }
    }
}
