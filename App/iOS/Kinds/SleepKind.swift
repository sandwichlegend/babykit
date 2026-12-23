import BabylogCore
import SwiftUI

extension EntryKindDescriptor {
    static let sleep = EntryKindDescriptor(.sleep)
}

struct SleepRow: View {
    @Environment(AppModel.self) private var model
    let entry: Entry
    let sleep: Sleep

    var body: some View {
        EntryRowLayout(entry: entry, title: Text(sleep.period(overnight: model.familyOvernight).title)) {
            let length = sleep.end.map { Text($0.timeIntervalSince(sleep.start).minutesText) } ?? Text("Running")
            if let location = sleep.location {
                Text("\(length) · \(Text(location.title))")
            } else {
                length
            }
        }
    }
}
