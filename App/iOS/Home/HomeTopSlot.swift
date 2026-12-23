import BabylogCore
import SwiftUI

struct HomeTopSlot: View {
    @Environment(AppModel.self) private var model
    let baby: Baby
    let categories: [CustomCategory]
    let arrangeQuickActions: () -> Void

    var body: some View {
        let running = model.read([]) { try model.store.runningEntries(for: baby.id) }
        QuickActionsSection(baby: baby, categories: categories, runningEntries: running, arrange: arrangeQuickActions)
    }
}
