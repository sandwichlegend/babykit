import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Quick actions")
struct QuickActionTests {
    private func preferences() -> QuickActionPreferences {
        QuickActionPreferences(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    }

    @Test("A new Member starts with every built-in kind: Breastfeed, Pumping session, Bottle feed, Diaper change, Sleep, Measurement, Note")
    func defaultSet() {
        let arrangement = preferences().arrangement(for: mum)

        #expect(arrangement.actions == [.breastfeed, .pumping, .bottle, .diaper, .sleep, .measurement, .note])
    }

    @Test("A Member's saved arrangement keeps its order")
    func savedOrder() {
        let preferences = preferences()
        let saved = QuickActionArrangement([.bottle, .diaper, .sleep, .pumping, .measurement, .breastfeed])

        preferences.setArrangement(saved, for: mum)

        #expect(preferences.arrangement(for: mum) == saved)
    }

    @Test("Widgets fill their slots in the Member's order with actions available for this Family")
    func widgetOrder() {
        let family = FamilyID()
        let unavailable = MedicationID()
        let books = CustomCategory(familyID: family, name: "Books read", mode: .moment)
        let preferences = preferences()
        let saved = QuickActionArrangement([
            .custom(CustomCategoryID()), .dose(unavailable), .note, .custom(books.id), .measurement, .sleep, .bottle, .diaper,
        ])
        preferences.setArrangement(saved, for: mum)
        let actions = preferences.arrangement(for: mum).actions

        let glance = GlanceItem.shown(actions.map(GlanceItem.action), categories: [books], medications: [], capacity: 3)
        let log = LogWidgetActions.shown(chosen: actions, categories: [books], medications: [], capacity: 3)

        #expect(glance == [.action(.custom(books.id)), .action(.sleep), .action(.bottle)])
        #expect(log == [.note, .custom(books.id), .measurement])
    }

    @Test("Each Member keeps their own arrangement on this device")
    func perMember() {
        let preferences = preferences()
        var mine = preferences.arrangement(for: mum)
        mine.remove(.bottle)
        mine.remove(.measurement)

        preferences.setArrangement(mine, for: mum)

        #expect(preferences.arrangement(for: mum).actions == [.breastfeed, .pumping, .diaper, .sleep, .note])
        #expect(preferences.arrangement(for: dad).actions == QuickAction.defaultSet)
    }

    @Test("A Member who removes every Quick action keeps an empty section rather than the defaults")
    func removeAll() {
        let preferences = preferences()
        var arrangement = preferences.arrangement(for: mum)
        for action in arrangement.actions { arrangement.remove(action) }

        preferences.setArrangement(arrangement, for: mum)

        #expect(preferences.arrangement(for: mum).actions.isEmpty)
    }

    @Test("Adding a Quick action that is already shown changes nothing")
    func addTwice() {
        var arrangement = QuickActionArrangement()
        arrangement.add(.diaper)

        #expect(arrangement.actions == QuickAction.defaultSet)
    }

    @Test("Reordering moves a Quick action before another, or to the end")
    func reorder() {
        var arrangement = QuickActionArrangement([.breastfeed, .bottle, .diaper, .sleep])

        arrangement.move(.sleep, before: .breastfeed)
        #expect(arrangement.actions == [.sleep, .breastfeed, .bottle, .diaper])

        arrangement.move(.breastfeed, before: nil)
        #expect(arrangement.actions == [.sleep, .bottle, .diaper, .breastfeed])
    }

    @Test("Every built-in kind and every Custom category can be added, and shown ones are not offered again")
    func addable() throws {
        let phone = try Phone()
        let tummyTime = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        let categories = try phone.log.customCategories(in: phone.family.id)

        var arrangement = QuickActionArrangement()
        arrangement.remove(.pumping)
        arrangement.remove(.measurement)

        #expect(arrangement.addable(categories: categories, medications: []) == [.pumping, .measurement, .custom(tummyTime.id)])
    }

    @Test("All actions lists every kind the Family can log, including ones the Member removed from Home, but not deleted Custom categories")
    func allActions() throws {
        let phone = try Phone()
        let tummyTime = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        let medicine = try phone.log.createCustomCategory(in: phone.family.id, name: "Medicine", mode: .moment)
        try phone.log.deleteCustomCategory(medicine.id)
        var arrangement = QuickActionArrangement()
        arrangement.remove(.measurement)
        let categories = try phone.log.customCategories(in: phone.family.id)

        #expect(!arrangement.shown(categories: categories, medications: []).contains(.measurement))
        #expect(QuickAction.all(categories: categories, medications: []) == [.breastfeed, .bottle, .diaper, .sleep, .pumping, .measurement, .note, .custom(tummyTime.id)])
    }

    @Test("A Custom category the Family deleted drops out of the Quick actions")
    func deletedCategory() throws {
        let phone = try Phone()
        let medicine = try phone.log.createCustomCategory(in: phone.family.id, name: "Medicine", mode: .moment)
        let preferences = preferences()
        var arrangement = preferences.arrangement(for: mum)
        arrangement.add(.custom(medicine.id))
        preferences.setArrangement(arrangement, for: mum)

        try phone.log.deleteCustomCategory(medicine.id)

        let shown = preferences.arrangement(for: mum).shown(categories: try phone.log.customCategories(in: phone.family.id), medications: [])
        #expect(shown == QuickAction.defaultSet)
    }
}

@Suite("Quick action rows")
struct QuickActionRowTests {
    private let wide: Set<QuickAction> = [.breastfeed, .pumping]

    private func rows(_ actions: [QuickAction]) -> [QuickActionRow] {
        QuickActionRow.rows(actions) { wide.contains($0) }
    }

    @Test("Wide Quick actions take a row each and narrow ones pair up in order")
    func defaults() {
        #expect(rows(QuickAction.defaultSet) == [
            .wide(.breastfeed),
            .wide(.pumping),
            .narrow(.bottle, .diaper),
            .narrow(.sleep, .measurement),
            .narrow(.note, nil),
        ])
    }

    @Test("A narrow Quick action left alone before a wide one sits alone, and pairing starts again after it")
    func aloneBeforeWide() {
        #expect(rows([.bottle, .breastfeed, .diaper, .sleep, .measurement]) == [
            .narrow(.bottle, nil),
            .wide(.breastfeed),
            .narrow(.diaper, .sleep),
            .narrow(.measurement, nil),
        ])
    }

    @Test("Narrow Quick actions alone pair up as a grid")
    func allNarrow() {
        #expect(rows([.bottle, .diaper, .sleep]) == [.narrow(.bottle, .diaper), .narrow(.sleep, nil)])
        #expect(rows([]) == [])
    }

    @Test("Breastfeed and Pumping session are wide whatever the Logging style; others are narrow")
    func widths() {
        let moments = LoggingStyle(moments: [.breastfeed, .pumping])
        #expect(QuickAction.breastfeed.isWide(style: LoggingStyle()))
        #expect(QuickAction.breastfeed.isWide(style: moments))
        #expect(QuickAction.pumping.isWide(style: LoggingStyle()))
        #expect(QuickAction.pumping.isWide(style: moments))
        #expect(!QuickAction.bottle.isWide(style: LoggingStyle()))
        #expect(!QuickAction.custom(CustomCategoryID()).isWide(style: LoggingStyle()))
    }
}

@MainActor
@Suite("Logging style")
struct LoggingStyleTests {
    private func preferences() -> QuickActionPreferences {
        QuickActionPreferences(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    }

    @Test("A new Member starts on timer for every kind")
    func defaults() {
        let style = preferences().loggingStyle(for: mum)

        #expect(style[.breastfeed] == .timer)
        #expect(style[.pumping] == .timer)
        #expect(style[.custom(CustomCategoryID())] == .timer)
    }

    @Test("Each Member keeps their own Logging style on this device")
    func perMember() throws {
        let phone = try Phone()
        let tummyTime = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        let preferences = preferences()
        var mine = preferences.loggingStyle(for: mum)
        mine[.breastfeed] = .moment
        mine[.custom(tummyTime.id)] = .moment

        preferences.setLoggingStyle(mine, for: mum)

        let read = preferences.loggingStyle(for: mum)
        #expect(read[.breastfeed] == .moment)
        #expect(read[.pumping] == .timer)
        #expect(read[.custom(tummyTime.id)] == .moment)
        #expect(preferences.loggingStyle(for: dad) == LoggingStyle())
    }

    @Test("Switching a kind back to timer forgets the Moment")
    func backToTimer() {
        let preferences = preferences()
        var style = LoggingStyle()
        style[.pumping] = .moment
        style[.pumping] = .timer

        preferences.setLoggingStyle(style, for: mum)

        #expect(preferences.loggingStyle(for: mum) == LoggingStyle())
    }

    @Test("Breastfeed, Pumping session, and timed Custom categories have a Logging style; other kinds don't")
    func kinds() throws {
        let phone = try Phone()
        let tummyTime = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        _ = try phone.log.createCustomCategory(in: phone.family.id, name: "Medicine", mode: .moment)
        let categories = try phone.log.customCategories(in: phone.family.id)

        #expect(LoggingStyle.Kind.all(categories: categories) == [.breastfeed, .pumping, .custom(tummyTime.id)])
        #expect(LoggingStyle.Kind(.sleep, categories: categories) == nil)
        #expect(LoggingStyle.Kind(.bottle, categories: categories) == nil)
    }

    @Test("A Custom category the Family deleted drops out of the Logging style")
    func deletedCategory() throws {
        let phone = try Phone()
        let tummyTime = try phone.log.createCustomCategory(in: phone.family.id, name: "Tummy time", mode: .timed)
        let preferences = preferences()
        var style = preferences.loggingStyle(for: mum)
        style[.custom(tummyTime.id)] = .moment
        preferences.setLoggingStyle(style, for: mum)

        try phone.log.deleteCustomCategory(tummyTime.id)

        let categories = try phone.log.customCategories(in: phone.family.id)
        #expect(LoggingStyle.Kind.all(categories: categories) == [.breastfeed, .pumping])
        #expect(LoggingStyle.Kind(.custom(tummyTime.id), categories: categories) == nil)
    }
}

@MainActor
@Suite("Haptics")
struct HapticsTests {
    @Test("Haptics are on for a new Member, and each Member turns them off or back on for themselves")
    func perMember() {
        let preferences = QuickActionPreferences(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        #expect(preferences.haptics(for: mum))

        preferences.setHaptics(false, for: mum)
        #expect(!preferences.haptics(for: mum))
        #expect(preferences.haptics(for: dad))

        preferences.setHaptics(true, for: mum)
        #expect(preferences.haptics(for: mum))
    }
}

@MainActor
@Suite("Opening the editor on a timer start")
struct OpensEditorOnTimerStartTests {
    @Test("A new Member's started timers open the editor, and each Member turns that off or back on for themselves")
    func perMember() {
        let preferences = QuickActionPreferences(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        #expect(preferences.opensEditorOnTimerStart(for: mum))

        preferences.setOpensEditorOnTimerStart(false, for: mum)
        #expect(!preferences.opensEditorOnTimerStart(for: mum))
        #expect(preferences.opensEditorOnTimerStart(for: dad))

        preferences.setOpensEditorOnTimerStart(true, for: mum)
        #expect(preferences.opensEditorOnTimerStart(for: mum))
    }
}
