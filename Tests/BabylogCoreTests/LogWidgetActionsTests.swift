import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Log widget actions")
struct LogWidgetActionsTests {
    @Test("A Log widget nobody configured shows today's six buttons in today's order")
    func defaults() {
        for chosen in [nil, [QuickAction]()] {
            let shown = LogWidgetActions.shown(chosen: chosen, categories: [], medications: [], capacity: 6)

            #expect(shown == [.breastfeed, .bottle, .diaper, .sleep, .pumping, .measurement])
        }
    }

    @Test("A Log widget shows the chosen Quick actions in the chosen order, Custom categories included")
    func chosenOrder() throws {
        let phone = try Phone()
        let medicine = try phone.log.createCustomCategory(in: phone.family.id, name: "Medicine", mode: .moment)
        let categories = try phone.log.customCategories(in: phone.family.id)

        let shown = LogWidgetActions.shown(chosen: [.custom(medicine.id), .sleep, .bottle], categories: categories, medications: [], capacity: 6)

        #expect(shown == [.custom(medicine.id), .sleep, .bottle])
    }

    @Test("Each size shows as many chosen Quick actions as fit and drops the rest")
    func capacity() {
        let chosen: [QuickAction] = [.diaper, .bottle, .sleep, .breastfeed, .pumping, .measurement]

        #expect(LogWidgetActions.shown(chosen: chosen, categories: [], medications: [], capacity: 4) == [.diaper, .bottle, .sleep, .breastfeed])
        #expect(LogWidgetActions.shown(chosen: chosen, categories: [], medications: [], capacity: 9) == chosen)
    }

    @Test("A Custom category the Family deleted leaves the Log widget, and the next one moves up")
    func deletedCategory() throws {
        let phone = try Phone()
        let medicine = try phone.log.createCustomCategory(in: phone.family.id, name: "Medicine", mode: .moment)
        let chosen: [QuickAction] = [.custom(medicine.id), .diaper, .bottle]

        try phone.log.deleteCustomCategory(medicine.id)

        let shown = LogWidgetActions.shown(chosen: chosen, categories: try phone.log.customCategories(in: phone.family.id), medications: [], capacity: 2)
        #expect(shown == [.diaper, .bottle])
    }

    @Test("The built-in buttons return when no chosen action remains available")
    func allUnavailable() {
        let removed: [QuickAction] = [.custom(CustomCategoryID()), .dose(MedicationID())]
        let shown = LogWidgetActions.shown(chosen: removed, categories: [], medications: [], capacity: 6)
        #expect(shown == [.breastfeed, .bottle, .diaper, .sleep, .pumping, .measurement])
    }

    @Test("A Quick action chosen twice shows once")
    func duplicates() {
        #expect(LogWidgetActions.shown(chosen: [.sleep, .diaper, .sleep], categories: [], medications: [], capacity: 6) == [.sleep, .diaper])
    }

    @Test("A Quick action reads back from its stored key")
    func storageKey() {
        let actions = QuickAction.builtIn + [.custom(CustomCategoryID(rawValue: "medicine"))]

        #expect(actions.map { QuickAction(storageKey: $0.storageKey) } == actions)
        #expect(QuickAction(storageKey: "nap") == nil)
    }
}
