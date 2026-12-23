import BabylogCore
import SwiftUI

extension EntryKindDescriptor {
    static let measurement = EntryKindDescriptor(.measurement)
}

struct MeasurementRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.homeRowContext) private var rowContext
    let entry: Entry
    let measurement: BabyMeasurement

    var body: some View {
        let baby = rowContext.baby?.id == entry.babyID ? rowContext.baby : model.read(nil) { try model.store.baby(entry.babyID) }
        let percentile = baby?.percentile(of: measurement)
        let unitSystem = rowContext.unitSystem ?? model.unitSystem
        EntryRowLayout(entry: entry, title: Text(measurement.kind.title)) {
            Text([unitSystem.formatted(measurement), percentile?.formatted].compactMap(\.self).joined(separator: " · "))
        }
    }
}
