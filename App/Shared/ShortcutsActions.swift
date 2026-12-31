import AppIntents
import BabylogCore
import Foundation

struct BabyEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Baby"
    static let defaultQuery = BabyQuery()

    let id: String

    @Property(title: "Name")
    var name: String

    init(_ baby: Baby) {
        id = baby.id.rawValue
        name = baby.name
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

/// Enumerable so Siri can match a spoken name to a Baby.
struct BabyQuery: EnumerableEntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [BabyEntity] {
        try await BabyLog.forShortcut().allBabies().filter { identifiers.contains($0.id.rawValue) }.map(BabyEntity.init)
    }

    @MainActor
    func allEntities() async throws -> [BabyEntity] {
        try await BabyLog.forShortcut().allBabies().map(BabyEntity.init)
    }

    @MainActor
    func defaultResult() async -> BabyEntity? {
        (try? await BabyLog.forShortcut().defaultBaby()).map(BabyEntity.init)
    }
}

/// Offers the Babies without `BabyQuery`'s default, which would fill in a Baby nobody chose and stop the action asking.
struct BabyOptions: DynamicOptionsProvider {
    func results() async throws -> [BabyEntity] {
        try await BabyQuery().allEntities()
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

/// Its only case lets one App Shortcut hold both "Log a bottle" and "Repeat the last bottle", because an app gets 10.
enum BottleRepeatOption: String, AppEnum {
    case last

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Bottle feed to repeat"
    static let caseDisplayRepresentations: [BottleRepeatOption: DisplayRepresentation] = [
        .last: DisplayRepresentation(title: "Last", synonyms: ["Same", "Previous", "Most recent"])
    ]
}

enum ShortcutError: Error, CustomLocalizedStringResourceConvertible {
    case noBaby
    case babyNotFound
    case emptyNote
    case noLastBottleAmount(baby: String)
    case bottleAmount
    case dose(NamedDoseError)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noBaby: "Add a Baby in BabyKit first."
        case .babyNotFound: "That Baby is no longer in BabyKit."
        case .emptyNote: "Write something to log a Note."
        case .noLastBottleAmount(let baby): "\(baby) has no Bottle feed amount to repeat."
        case .bottleAmount: "That amount doesn't fit a bottle, so nothing was logged."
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
        let baby = try baby(babyEntity, in: store)
        let result = try change(store, baby)
        await TimerCoordinator.shared.refresh()
        await BackgroundSync.flush()
        return (baby, result)
    }

    static func baby(_ entity: BabyEntity?, in store: BabyLog) throws -> Baby {
        if let entity {
            guard let found = try store.baby(BabyID(rawValue: entity.id)) else { throw ShortcutError.babyNotFound }
            return found
        }
        guard let found = try store.defaultBaby() else { throw ShortcutError.noBaby }
        return found
    }

    static func startedPumping(on breast: PumpingBreast) -> IntentDialog {
        switch breast {
        case .left, .right: "Started Pumping on the \(breast.title) Side."
        case .both: "Started Pumping on both Sides."
        }
    }
}

extension IntentParameter<BabyEntity?> {
    /// The Baby set on the action, or the one picked aloud when there are several and none is set.
    @MainActor
    func resolved() async throws -> BabyEntity? {
        if let wrappedValue { return wrappedValue }
        let babies = try await BabyQuery().allEntities()
        return babies.count > 1 ? try await requestDisambiguation(among: babies, dialog: "Which Baby?") : babies.first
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
        "Starts a Breastfeed on a Side, or switches the running one to it. Without a Side, starts on the suggested next Side.",
        searchKeywords: ["nurse", "nursing", "switch sides"]
    )

    @Parameter(title: "Side", description: "If no Side was named, leave this empty to start on the suggested one.")
    var side: SideOption?

    @Parameter(title: "Baby", description: "If nobody was named, leave this empty so BabyKit can ask.", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, entry) = try await ShortcutRun.change($baby.resolved()) { store, baby in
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
    static let description = IntentDescription(
        "Ends the running Breastfeed and its Side.",
        searchKeywords: ["stop", "nursing", "done feeding"]
    )

    @Parameter(title: "Baby", description: "If nobody was named, leave this empty so BabyKit can ask.", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, ended) = try await ShortcutRun.change($baby.resolved()) { store, baby in try store.endTimer(.side, for: baby.id) }
        return ended == nil ? .result(dialog: "No Breastfeed is running for \(baby.name).") : .result(dialog: "Ended \(baby.name)'s Breastfeed.")
    }
}

struct StartSleepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Sleep"
    static let description = IntentDescription(
        "Starts timing a Baby's Sleep now.",
        searchKeywords: ["nap", "fell asleep", "bedtime"]
    )

    @Parameter(title: "Baby", description: "If nobody was named, leave this empty so BabyKit can ask.", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, start) = try await ShortcutRun.change($baby.resolved()) { store, baby in try store.startSleep(for: baby.id) }
        if case .alreadyRunning = start { return .result(dialog: "\(baby.name)'s Sleep is already running.") }
        return .result(dialog: "Started \(baby.name)'s Sleep.")
    }
}

struct EndSleepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End Sleep"
    static let description = IntentDescription(
        "Ends the Baby's running Sleep now.",
        searchKeywords: ["stop", "nap", "woke up", "awake"]
    )

    @Parameter(title: "Baby", description: "If nobody was named, leave this empty so BabyKit can ask.", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, ended) = try await ShortcutRun.change($baby.resolved()) { store, baby in try store.endTimer(.sleep, for: baby.id) }
        return ended == nil ? .result(dialog: "No Sleep is running for \(baby.name).") : .result(dialog: "Ended \(baby.name)'s Sleep.")
    }
}

struct StartPumpingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Pumping"
    static let description = IntentDescription(
        "Starts timing Pumping now, on the left, the right or both Sides.",
        searchKeywords: ["pump", "express milk"]
    )

    @Parameter(title: "Side", description: "Both, unless one Side was named.", default: .both)
    var side: PumpingSideOption

    @Parameter(title: "Baby", description: "If nobody was named, leave this empty so BabyKit can ask.", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, start) = try await ShortcutRun.change($baby.resolved()) { store, baby in try store.startPumping(for: baby.id, on: side.breast) }
        if case .alreadyRunning = start { return .result(dialog: "Pumping is already running.") }
        return .result(dialog: ShortcutRun.startedPumping(on: side.breast))
    }
}

struct EndPumpingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End Pumping"
    static let description = IntentDescription(
        "Ends the running Pumping now.",
        searchKeywords: ["stop", "pump"]
    )

    @Parameter(title: "Baby", description: "If nobody was named, leave this empty so BabyKit can ask.", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, ended) = try await ShortcutRun.change($baby.resolved()) { store, baby in try store.endTimer(.pumping, for: baby.id) }
        return ended == nil ? .result(dialog: "Pumping isn't running.") : .result(dialog: "Ended Pumping.")
    }
}

struct LogBottleFeedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log Bottle Feed"
    static let description = IntentDescription(
        "Logs a Bottle feed now. Without an amount, it asks for one. Set Repeat to Last to use the last Bottle feed's instead.",
        searchKeywords: ["milk", "formula", "ounces", "milliliters"]
    )

    @Parameter(title: "Amount", description: "Only for an amount given with a unit, such as 2 fluid ounces. Otherwise leave this empty.")
    var amount: Measurement<UnitVolume>?

    /// What the action asks for, because the system reads a bare "2" for `amount` as 2 liters.
    @Parameter(title: "Amount in my units", description: "Only for an amount given without a unit. It uses the units you chose in BabyKit. If no amount was given, leave this empty to be asked.")
    var number: Double?

    @Parameter(title: "Repeat", description: "Choose Last only to log the same amount as the last Bottle feed.")
    var repeating: BottleRepeatOption?

    @Parameter(title: "Baby", description: "If nobody was named, leave this empty so BabyKit can ask.", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    static var parameterSummary: some ParameterSummary {
        // The system can only ask for a parameter that is listed here.
        Summary("Log a Bottle feed of \(\.$amount) for \(\.$baby)") {
            \.$repeating
            \.$number
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let chosen = try await $baby.resolved()
        let units = UnitPreferences(defaults: AppGroup.defaults).unitSystem(for: BabyLog.shared.currentMemberID)
        var volume = repeating == nil ? amount.map(BottleAmountChoice.legacyVolume) ?? number.map { Volume($0, units.volume) } : nil
        if volume == nil, repeating == nil {
            let question: IntentDialog = switch units {
            case .imperial: "How many ounces were in the bottle?"
            case .metric: "How many milliliters were in the bottle?"
            }
            volume = Volume(try await $number.requestValue(question), units.volume)
        }
        let (baby, logged) = try await ShortcutRun.change(chosen) { [volume] store, baby in
            guard let volume = try volume ?? store.newBottleFeed(for: baby.id).amount else {
                throw ShortcutError.noLastBottleAmount(baby: baby.name)
            }
            guard volume.isUsableForOneTapBottle else { throw ShortcutError.bottleAmount }
            try store.logBottleFeed(for: baby.id, amount: volume)
            return units.formatted(volume)
        }
        return .result(dialog: "Logged a \(logged) Bottle feed for \(baby.name).")
    }
}

struct LogDiaperChangeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log Diaper Change"
    static let description = IntentDescription(
        "Logs a wet, dirty or mixed Diaper change now.",
        searchKeywords: ["nappy", "pee", "poop"]
    )

    @Parameter(title: "Diaper", description: "Mixed is both wet and dirty. If the type wasn't given, leave this empty to be asked.")
    var contents: DiaperOption?

    @Parameter(title: "Baby", description: "If nobody was named, leave this empty so BabyKit can ask.", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let chosen = try await $baby.resolved()
        let contents = if let contents { contents } else { try await $contents.requestValue("Wet, dirty, or mixed?") }
        let (baby, _) = try await ShortcutRun.change(chosen) { store, baby in
            try store.logDiaperChange(for: baby.id, contents: contents.contents)
        }
        switch contents {
        case .wet: return .result(dialog: "Logged a wet Diaper change for \(baby.name).")
        case .dirty: return .result(dialog: "Logged a dirty Diaper change for \(baby.name).")
        case .both: return .result(dialog: "Logged a mixed Diaper change for \(baby.name).")
        }
    }
}

/// The Control Center button. It logs for the Baby the app last showed and never asks.
struct DiaperControlIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log Diaper Change"
    static let isDiscoverable = false

    @Parameter(title: "Diaper")
    var contents: DiaperOption

    init() {}

    init(contents: DiaperOption) {
        self.contents = contents
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = try await ShortcutRun.change(nil) { store, baby in
            try store.logDiaperChange(for: baby.id, contents: contents.contents)
        }
        return .result()
    }
}

struct LogNoteIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log Note"
    static let description = IntentDescription("Logs a Note now, for anything worth remembering that fits no other kind.")

    @Parameter(title: "Note", description: "What to write down, in the person's own words.")
    var text: String

    @Parameter(title: "Baby", description: "If nobody was named, leave this empty so BabyKit can ask.", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$text) for \(\.$baby)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ShortcutError.emptyNote }
        let (baby, _) = try await ShortcutRun.change($baby.resolved()) { store, baby in try store.logNote(for: baby.id, trimmed) }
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
        "Logs a Dose of a Medication now, after you confirm it. Without an amount, it uses the Baby's Default dose or asks.",
        searchKeywords: ["medicine", "vitamin", "drops"]
    )

    @Parameter(title: "Medication", description: "The Medication's name in BabyKit.", optionsProvider: MedicationNameOptions())
    var medication: String

    @Parameter(title: "Amount", description: "A number in the Medication's own unit. If no amount was given, leave this empty to use the Default dose.")
    var amount: Double?

    @Parameter(title: "Baby", description: "If nobody was named, leave this empty so BabyKit can ask.", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    static var parameterSummary: some ParameterSummary {
        Summary("Log a Dose of \(\.$medication) for \(\.$baby)") {
            \.$amount
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let chosen = try await $baby.resolved()
        let store = BabyLog.shared
        let baby = try ShortcutRun.baby(chosen, in: store)
        let dose: (medication: Medication, amount: Double)
        do {
            do {
                dose = try store.dose(named: medication, amount: amount, for: baby.id)
            } catch NamedDoseError.noDefaultDose(let medication, _) {
                let given = try await $amount.requestValue("How much \(medication)?")
                dose = try store.dose(named: medication, amount: given, for: baby.id)
            }
        } catch let error as NamedDoseError {
            throw ShortcutError.dose(error)
        }
        let given = dose.medication.unit.formatted(dose.amount, fractionDigits: 6)
        try await requestConfirmation(actionName: .log, dialog: "Log \(given) of \(dose.medication.name) for \(baby.name)?")
        _ = try await ShortcutRun.change(chosen) { store, baby in
            try store.logDose(dose.medication.id, for: baby.id, amount: dose.amount)
        }
        return .result(dialog: "Logged \(given) of \(dose.medication.name) for \(baby.name).")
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

    @Parameter(title: "Baby", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    init(baby: BabyEntity?) {
        self.baby = baby
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, toggle) = try await ShortcutRun.change($baby.resolved()) { store, baby in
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

    @Parameter(title: "Baby", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    init(baby: BabyEntity?) {
        self.baby = baby
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let breast = side?.breast ?? .both
        let (_, toggle) = try await ShortcutRun.change($baby.resolved()) { store, baby in
            try store.togglePumping(for: baby.id, on: breast)
        }
        switch toggle {
        case .started: return .result(dialog: ShortcutRun.startedPumping(on: breast))
        case .ended: return .result(dialog: "Ended Pumping.")
        }
    }
}

struct ToggleSleepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start or End Sleep"
    static let description = IntentDescription("Ends the running Sleep, or starts one when none runs.")

    @Parameter(title: "Baby", optionsProvider: BabyOptions())
    var baby: BabyEntity?

    init() {}

    init(baby: BabyEntity?) {
        self.baby = baby
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (baby, toggle) = try await ShortcutRun.change($baby.resolved()) { store, baby in try store.toggleTimer(.sleep, for: baby.id) }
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
