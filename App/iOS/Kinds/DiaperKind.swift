import BabylogCore
import SwiftUI

extension EntryKindDescriptor {
    static let diaper = EntryKindDescriptor(.diaper)
}

struct DiaperRow: View {
    let entry: Entry
    let diaper: DiaperChange

    var body: some View {
        EntryRowLayout(entry: entry) {
            Text(diaper.contents.summary)
        }
    }
}
