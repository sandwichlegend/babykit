import AppIntents
import BabylogCore
import Foundation

struct BabyEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Baby"
    static let defaultQuery = BabyQuery()

    let id: String
    let name: String

    init(_ baby: Baby) {
        id = baby.id.rawValue
        name = baby.name
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct BabyQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [BabyEntity] {
        try await BabyLog.forShortcut().allBabies().filter { identifiers.contains($0.id.rawValue) }.map(BabyEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [BabyEntity] {
        try await BabyLog.forShortcut().allBabies().map(BabyEntity.init)
    }

    @MainActor
    func defaultResult() async -> BabyEntity? {
        (try? await BabyLog.forShortcut().defaultBaby()).map(BabyEntity.init)
    }
}

extension BabyLog {
    @MainActor
    fileprivate static func forShortcut() async throws -> BabyLog {
        try await BackgroundSync.prepareHandler?()
        return try forReading()
    }

    @MainActor
    static func forReading() throws -> BabyLog {
        Bundle.main.bundleURL.pathExtension == "appex" ? try appGroup() : shared
    }

    func allBabies() throws -> [Baby] {
        try families().flatMap { try babies(in: $0.id) }
    }

    func defaultBaby() throws -> Baby? {
        let babies = try allBabies()
        let selected = AppGroup.defaults.string(forKey: AppGroup.selectedBabyKey)
        return babies.first { $0.id.rawValue == selected } ?? babies.first
    }

    /// The Baby a widget shows: the chosen one, or the default Baby when none is chosen. `nil` when the chosen Baby
    /// is gone, so a widget never shows or logs for another Baby in its place.
    func widgetBaby(_ chosen: BabyEntity?) throws -> Baby? {
        guard let chosen else { return try defaultBaby() }
        return try baby(BabyID(rawValue: chosen.id))
    }
}

enum SideOption: String, AppEnum {
    case left
    case right

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Side"
    static let caseDisplayRepresentations: [SideOption: DisplayRepresentation] = [
        .left: "Left",
        .right: "Right",
    ]

    var breast: Breast {
        switch self {
        case .left: .left
        case .right: .right
        }
    }
}

enum PumpingSideOption: String, AppEnum {
    case left
    case right
    case both

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Side"
    static let caseDisplayRepresentations: [PumpingSideOption: DisplayRepresentation] = [
        .left: "Left",
        .right: "Right",
        .both: "Both",
    ]

    var breast: PumpingBreast {
        switch self {
        case .left: .left
        case .right: .right
        case .both: .both
        }
    }
}

enum DiaperOption: String, AppEnum {
    case wet
    case dirty
    case both

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Diaper"
    static let caseDisplayRepresentations: [DiaperOption: DisplayRepresentation] = [
        .wet: "Wet",
        .dirty: "Dirty",
        .both: "Mixed",
    ]

    var contents: DiaperContents {
        switch self {
        case .wet: .wet
        case .dirty: .dirty
        case .both: .both
        }
    }
}

enum ShortcutError: Error, CustomLocalizedStringResourceConvertible {
    case noBaby
    case babyNotFound
    case emptyNote
    case dose(NamedDoseError)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noBaby: "Add a Baby in BabyKit first."
        case .babyNotFound: "That Baby is no longer in BabyKit."
        case .emptyNote: "Write something to log a Note."
        case .dose(.unknownMedication(let name)): "No Medication called \(name) in BabyKit. Add it in Settings first."
        case .dose(.ambiguous(let name)): "Several Medications are named \(name). Rename one in Settings."
        case .dose(.archived(let medication)): "\(medication) is Archived. Bring it back in Settings to log a Dose."
        case .dose(.noDefaultDose(let medication, let baby)): "\(baby) has no Default dose of \(medication). Give an amount, or set one in BabyKit."
        case .dose(.invalidAmount): "The amount must be more than zero."
        }
    }
}

/// Every Shortcuts action is a LiveActivityIntent, because the system runs those in the app's process even when
/// a control in the widget extension triggers one. There the action changes the same store the app shows,
/// credits the same Member, and can start the Live Activity and reschedule check-ins.
@MainActor
enum ShortcutRun {
    static func change<Result>(_ babyEntity: BabyEntity?, _ change: (BabyLog, Baby) throws -> Result) async throws -> (Baby, Result) {
        try await BackgroundSync.prepareHandler?()
        let store = BabyLog.shared
        let baby: Baby
        if let babyEntity {
            guard let found = try store.baby(BabyID(rawValue: babyEntity.id)) else { throw ShortcutError.babyNotFound }
            baby = found
        } else {
            guard let found = try store.defaultBaby() else { throw ShortcutError.noBaby }
            baby = found
        }
        let result = try change(store, baby)
        await TimerCoordinator.shared.refresh()
        await BackgroundSync.flush()
        return (baby, result)
    }
}

/// A Log widget button set to Log now. Its intent runs in the background, and comes to the foreground only
/// when it has to open the editor.
protocol LogNowIntent: LiveActivityIntent {}

extension LogNowIntent {
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }

    /// Logs what the button logs. When it can't, opens the app's editor for the action, as the widget's link would.
    @MainActor
    func logNow(_ action: QuickAction, for babyEntity: BabyEntity?) async throws -> some IntentResult {
        let (baby, logged) = try await ShortcutRun.change(babyEntity) { store, baby in
            let style = QuickActionPreferences(defaults: AppGroup.defaults).loggingStyle(for: store.currentMemberID)
            return try store.logNow(action, style: style, for: baby.id)
        }
        if logged == .openEditor {
            try await continueInForeground(alwaysConfirm: false)
            AppLinkInbox.shared.receive(.newEntry(action, baby.id))
        }
        return .result()
    }
}

struct StartBreastfeedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Breastfeed Side"
    static let description = IntentDescription(
        "Starts a Breastfeed on a Side, or switches the running one to it. Without a Side, starts on the suggested next Side."
    )

    @Parameter(title: "Side")
    var side: SideOption?

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, entry) = try await ShortcutRun.change(baby) { store, baby in
            try store.startSide(side?.breast, for: baby.id)
        }
        guard case .breastfeed(let breastfeed) = entry.payload, let breast = breastfeed.timing.breasts.last else {
            return .result(dialog: "Breastfeeding \(baby.name).")
        }
        return .result(dialog: "Breastfeeding \(baby.name) on the \(breast.title) Side.")
    }
}

struct EndBreastfeedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End Breastfeed"
    static let description = IntentDescription("Ends the running Breastfeed and its Side.")

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, ended) = try await ShortcutRun.change(baby) { store, baby in try store.endTimer(.side, for: baby.id) }
        return ended == nil ? .result(dialog: "No Breastfeed is running for \(baby.name).") : .result(dialog: "Ended \(baby.name)'s Breastfeed.")
    }
}

struct StartSleepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Sleep"

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, start) = try await ShortcutRun.change(baby) { store, baby in try store.startSleep(for: baby.id) }
        if case .alreadyRunning = start { return .result(dialog: "\(baby.name)'s Sleep is already running.") }
        return .result(dialog: "Started \(baby.name)'s Sleep.")
    }
}

struct EndSleepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End Sleep"

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, ended) = try await ShortcutRun.change(baby) { store, baby in try store.endTimer(.sleep, for: baby.id) }
        return ended == nil ? .result(dialog: "No Sleep is running for \(baby.name).") : .result(dialog: "Ended \(baby.name)'s Sleep.")
    }
}

struct StartPumpingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Pumping"

    @Parameter(title: "Side", default: .both)
    var side: PumpingSideOption

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, start) = try await ShortcutRun.change(baby) { store, baby in try store.startPumping(for: baby.id, on: side.breast) }
        if case .alreadyRunning = start { return .result(dialog: "Pumping is already running.") }
        return .result(dialog: "Started Pumping.")
    }
}

struct EndPumpingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End Pumping"

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, ended) = try await ShortcutRun.change(baby) { store, baby in try store.endTimer(.pumping, for: baby.id) }
        return ended == nil ? .result(dialog: "Pumping isn't running.") : .result(dialog: "Ended Pumping.")
    }
}

struct LogBottleFeedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log Bottle Feed"
    static let description = IntentDescription("Logs a Bottle feed now. Without an amount, it uses the last Bottle feed's.")

    @Parameter(title: "Amount")
    var amount: Measurement<UnitVolume>?

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    init(baby: BabyEntity?) {
        self.baby = baby
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let volume = amount.map { Volume(milliliters: $0.converted(to: .milliliters).value) }
        let (baby, _) = try await ShortcutRun.change(baby) { store, baby in try store.logBottleFeed(for: baby.id, amount: volume) }
        return .result(dialog: "Logged a Bottle feed for \(baby.name).")
    }
}

struct LogDiaperChangeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log Diaper Change"

    @Parameter(title: "Diaper", default: .wet)
    var contents: DiaperOption

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    init(contents: DiaperOption, baby: BabyEntity? = nil) {
        self.contents = contents
        self.baby = baby
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, _) = try await ShortcutRun.change(baby) { store, baby in
            try store.logDiaperChange(for: baby.id, contents: contents.contents)
        }
        return .result(dialog: "Logged a Diaper change for \(baby.name).")
    }
}

struct LogNoteIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log Note"
    static let description = IntentDescription("Logs a Note now, for anything worth remembering that fits no other kind.")

    @Parameter(title: "Note")
    var text: String

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$text) for \(\.$baby)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ShortcutError.emptyNote }
        let (baby, _) = try await ShortcutRun.change(baby) { store, baby in try store.logNote(for: baby.id, trimmed) }
        return .result(dialog: "Logged a note for \(baby.name).")
    }
}

struct LogCustomCategoryIntent: LogNowIntent {
    static let title: LocalizedStringResource = "Log Custom Category"
    static let isDiscoverable = false

    @Parameter(title: "Category")
    var category: String

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    init(category: CustomCategoryID, baby: BabyEntity) {
        self.category = category.rawValue
        self.baby = baby
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await logNow(.custom(CustomCategoryID(rawValue: category)), for: baby)
    }
}

struct MedicationNameOptions: DynamicOptionsProvider {
    @MainActor
    func results() async throws -> [String] {
        let store = try await BabyLog.forShortcut()
        return try store.families().flatMap { try store.medications(in: $0.id) }.map(\.name)
    }
}

struct LogDoseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log Dose"
    static let description = IntentDescription(
        "Logs a Dose of a Medication now. Without an amount, it uses the Baby's Default dose, and never guesses one."
    )

    @Parameter(title: "Medication", optionsProvider: MedicationNameOptions())
    var medication: String

    @Parameter(title: "Amount")
    var amount: Double?

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    static var parameterSummary: some ParameterSummary {
        Summary("Log a Dose of \(\.$medication) for \(\.$baby)") {
            \.$amount
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, logged) = try await ShortcutRun.change(baby) { store, baby in
            do {
                return try store.logDose(named: medication, amount: amount, for: baby.id)
            } catch let error as NamedDoseError {
                throw ShortcutError.dose(error)
            }
        }
        guard case .dose(let dose) = logged.entry.payload, let given = dose.amount else {
            return .result(dialog: "Logged \(logged.medication.name) for \(baby.name).")
        }
        return .result(dialog: "Logged \(logged.medication.unit.formatted(given)) of \(logged.medication.name) for \(baby.name).")
    }
}

struct LogDefaultDoseIntent: LogNowIntent {
    static let title: LocalizedStringResource = "Log Default Dose"
    static let isDiscoverable = false

    @Parameter(title: "Medication")
    var medication: String

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    init(medication: MedicationID, baby: BabyEntity) {
        self.medication = medication.rawValue
        self.baby = baby
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await logNow(.dose(MedicationID(rawValue: medication)), for: baby)
    }
}

struct ToggleBreastfeedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start or End Breastfeed"
    static let description = IntentDescription(
        "Ends the running Breastfeed, or starts one when none runs. A new one starts on the Side you choose, or on the suggested next Side."
    )

    @Parameter(title: "Side")
    var side: SideOption?

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    init(baby: BabyEntity?) {
        self.baby = baby
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, toggle) = try await ShortcutRun.change(baby) { store, baby in
            try store.toggleTimer(.side, for: baby.id, on: side?.breast)
        }
        switch toggle {
        case .started(let entry):
            guard case .breastfeed(let breastfeed) = entry.payload, let breast = breastfeed.timing.breasts.last else {
                return .result(dialog: "Breastfeeding \(baby.name).")
            }
            return .result(dialog: "Breastfeeding \(baby.name) on the \(breast.title) Side.")
        case .ended:
            return .result(dialog: "Ended \(baby.name)'s Breastfeed.")
        }
    }
}

struct TogglePumpingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start or End Pumping"
    static let description = IntentDescription(
        "Ends Pumping if it's running, or starts it when none runs. A new one starts on the Side you choose, or on Both."
    )

    @Parameter(title: "Side")
    var side: PumpingSideOption?

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    init(baby: BabyEntity?) {
        self.baby = baby
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, toggle) = try await ShortcutRun.change(baby) { store, baby in
            try store.togglePumping(for: baby.id, on: side?.breast ?? .both)
        }
        switch toggle {
        case .started: return .result(dialog: "Started Pumping.")
        case .ended: return .result(dialog: "Ended Pumping.")
        }
    }
}

struct ToggleSleepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start or End Sleep"
    static let description = IntentDescription("Ends the running Sleep, or starts one when none runs.")

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    init(baby: BabyEntity?) {
        self.baby = baby
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, toggle) = try await ShortcutRun.change(baby) { store, baby in try store.toggleTimer(.sleep, for: baby.id) }
        switch toggle {
        case .started: return .result(dialog: "Started \(baby.name)'s Sleep.")
        case .ended: return .result(dialog: "Ended \(baby.name)'s Sleep.")
        }
    }
}

struct BreastfeedControlIntent: SetValueIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Start or End Breastfeed"
    static let isDiscoverable = false

    @Parameter(title: "Breastfeeding")
    var value: Bool

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = try await ShortcutRun.change(nil) { store, baby in
            if value {
                _ = try store.startSide(nil, for: baby.id)
            } else {
                _ = try store.endTimer(.side, for: baby.id)
            }
        }
        return .result()
    }
}

/// A One activity widget button. It runs in the background and comes to the foreground only to open an editor.
struct WidgetCommandIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Widget button"
    static let isDiscoverable = false
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }

    @Parameter(title: "Command")
    var command: String

    @Parameter(title: "Newest Entry")
    var latestEntryID: String?

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    init(_ command: WidgetCommand, latestEntryID: EntryID?, baby: BabyEntity) {
        self.command = command.storageKey
        self.latestEntryID = latestEntryID?.rawValue
        self.baby = baby
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let target = baby, let command = WidgetCommand(storageKey: command) else { return .result() }
        let (baby, outcome) = try await ShortcutRun.change(target) { store, baby in
            try store.perform(command, expecting: latestEntryID.map(EntryID.init(rawValue:)), for: baby.id)
        }
        if case .logged(let entry) = outcome {
            // WidgetKit requests the new timeline when the intent returns, after the sync flush.
            WidgetLogReceipt(entry: entry.id, command: command.storageKey, expires: Date.now.addingTimeInterval(8)).save()
        }
        if case .openEditor(let action) = outcome {
            try await continueInForeground(alwaysConfirm: false)
            AppLinkInbox.shared.receive(.newEntry(action, baby.id))
        }
        return .result()
    }
}
