import BabylogCore
import Foundation

/// The checks a new Entry from the Watch passes before it is saved, on the Watch and again on the iPhone.
enum WatchEntryRules {
    /// Why `payload` can't be saved, or `nil` when it can.
    static func problem(with payload: EntryPayload, notes: String, now: Date) -> String? {
        switch payload {
        case .note where notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            return "A Note needs some text."
        case .measurement(let measurement) where !(measurement.value > 0 && measurement.value.isFinite):
            return "A Measurement needs a value above zero."
        case .dose(let dose) where dose.amount.map { !($0 > 0 && $0.isFinite) } ?? false:
            return "A Dose amount must be more than zero."
        case .bottle(let bottle) where bottle.amount.map { !($0.milliliters > 0 && $0.milliliters.isFinite) } ?? false:
            return "A Bottle feed amount must be more than zero."
        case .custom(let custom) where custom.value.map { !$0.isFinite } ?? false:
            return "That number can't be saved."
        default:
            break
        }
        do {
            try payload.validateTimes(now: now)
            return nil
        } catch .inFuture {
            return "It can't be in the future."
        } catch {
            return "Its times don't fit together."
        }
    }
}
