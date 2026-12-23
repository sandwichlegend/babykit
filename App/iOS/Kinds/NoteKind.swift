import BabylogCore
import SwiftUI

extension EntryKindDescriptor {
    static let note = EntryKindDescriptor(.note)
}

struct NoteRow: View {
    let entry: Entry

    var body: some View {
        EntryRowLayout(entry: entry)
    }
}
