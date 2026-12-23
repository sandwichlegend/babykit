import BabylogCore
import SwiftUI

extension TimerError: @retroactive LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notATimer: String(localized: "This Entry has no timer.")
        case .hasNoSides: String(localized: "Only a Breastfeed or Pumping has Sides.")
        case .alreadyEnded: String(localized: "This timer has already ended.")
        case .notEnded: String(localized: "This timer is still running.")
        case .noSides: String(localized: "Add at least one Side.")
        case .endsBeforeStart: String(localized: "An end time comes before its start time.")
        case .sidesOverlap: String(localized: "Sides can't overlap. Each Side has to end before the next one starts.")
        case .inFuture: String(localized: "Times can't be in the future.")
        case .noOtherSide: String(localized: "Choose the Side to switch to.")
        }
    }
}
