import BabylogCore
import SwiftUI

extension EntryKindDescriptor {
    static let pumping = EntryKindDescriptor(.pumping)
}

struct PumpingRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.homeRowContext) private var rowContext
    let entry: Entry
    let pumping: PumpingSession

    var body: some View {
        let unitSystem = rowContext.unitSystem ?? model.unitSystem
        EntryRowLayout(entry: entry) {
            if pumping.timing.isRunning {
                Text("Running")
            } else {
                let total = Volume(milliliters: pumping.amounts.values.reduce(0) { $0 + $1.milliliters })
                if pumping.amounts.isEmpty {
                    sidesSummary(pumping.timing)
                } else {
                    Text("\(sidesSummary(pumping.timing)) · \(unitSystem.formatted(total))")
                }
            }
        }
    }
}
