import BabylogCore
import SwiftUI

extension EntryKindDescriptor {
    static let breastfeed = EntryKindDescriptor(.breastfeed)
}

struct BreastfeedRow: View {
    let entry: Entry
    let breastfeed: Breastfeed

    var body: some View {
        EntryRowLayout(entry: entry) {
            if breastfeed.timing.isRunning {
                Text("Running")
            } else {
                sidesSummary(breastfeed.timing)
            }
        }
    }
}
