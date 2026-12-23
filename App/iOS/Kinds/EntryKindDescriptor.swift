import BabylogCore
import SwiftUI

struct EntryKindDescriptor: Sendable {
    let title: LocalizedStringResource
    var symbol: String
    var iconAsset: String?
    let tint: Color

    init(_ kind: EntryKind) {
        let style = kind.style
        title = style.title
        symbol = style.symbol
        iconAsset = style.iconAsset
        tint = style.tint
    }
}

extension EntryKind {
    var descriptor: EntryKindDescriptor {
        switch self {
        case .diaper: .diaper
        case .breastfeed: .breastfeed
        case .bottle: .bottle
        case .pumping: .pumping
        case .sleep: .sleep
        case .measurement: .measurement
        case .custom: .custom
        case .dose: .dose
        case .note: .note
        }
    }
}
