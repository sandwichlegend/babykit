import BabylogCore
import SwiftUI

extension EntryKindDescriptor {
    static let bottle = EntryKindDescriptor(.bottle)
}

struct BottleRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.homeRowContext) private var rowContext
    let entry: Entry
    let bottle: BottleFeed

    var body: some View {
        let unitSystem = rowContext.unitSystem ?? model.unitSystem
        EntryRowLayout(entry: entry) {
            let details = [bottle.amount.map(unitSystem.formatted), bottle.contents.map { String(localized: $0.title) }]
            if !details.compactMap(\.self).isEmpty {
                Text(details.compactMap(\.self).formatted(.list(type: .and, width: .narrow)))
            }
        }
    }
}

struct BottleFeedContentsPicker: View {
    let title: LocalizedStringResource
    @Binding var contents: BottleContents?

    var body: some View {
        Picker(selection: $contents) {
            Text("Not set").tag(nil as BottleContents?)
            ForEach(BottleContents.allCases, id: \.self) { contents in
                Text(contents.title).tag(contents as BottleContents?)
            }
        } label: {
            Text(title)
        }
    }
}
