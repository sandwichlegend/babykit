/// What an open editor holds for an Entry: the payload and notes the Member sees.
public struct EntryEdit: Hashable, Sendable {
    public var payload: EntryPayload
    public var notes: String

    public init(payload: EntryPayload, notes: String) {
        self.payload = payload
        self.notes = notes
    }

    /// Keeps each field the Member changed from `base` and takes every other field from `latest`.
    public func merged(from base: Entry, onto latest: Entry) -> EntryEdit {
        EntryEdit(
            payload: merge(base.payload, payload, latest.payload),
            notes: merge(base.notes, notes, latest.notes)
        )
    }
}

private func merge<Value: Equatable>(_ base: Value, _ edited: Value, _ latest: Value) -> Value {
    edited == base ? latest : edited
}

private func merge(_ base: EntryPayload, _ edited: EntryPayload, _ latest: EntryPayload) -> EntryPayload {
    if edited == base { return latest }
    switch base {
    case .diaper(let base):
        guard case .diaper(let edited) = edited, case .diaper(let latest) = latest else { return edited }
        return .diaper(DiaperChange(
            at: merge(base.at, edited.at, latest.at),
            contents: merge(base.contents, edited.contents, latest.contents)
        ))
    case .breastfeed(let base):
        guard case .breastfeed(let edited) = edited, case .breastfeed(let latest) = latest else { return edited }
        return .breastfeed(Breastfeed(merge(base.timing, edited.timing, latest.timing)))
    case .bottle(let base):
        guard case .bottle(let edited) = edited, case .bottle(let latest) = latest else { return edited }
        return .bottle(BottleFeed(
            at: merge(base.at, edited.at, latest.at),
            amount: merge(base.amount, edited.amount, latest.amount),
            contents: merge(base.contents, edited.contents, latest.contents),
            start: merge(base.start, edited.start, latest.start),
            end: merge(base.end, edited.end, latest.end)
        ))
    case .pumping(let base):
        guard case .pumping(let edited) = edited, case .pumping(let latest) = latest else { return edited }
        var amounts: [PumpingBreast: Volume] = [:]
        for breast in PumpingBreast.allCases {
            amounts[breast] = merge(base.amounts[breast], edited.amounts[breast], latest.amounts[breast])
        }
        return .pumping(PumpingSession(merge(base.timing, edited.timing, latest.timing), amounts: amounts))
    case .sleep(let base):
        guard case .sleep(let edited) = edited, case .sleep(let latest) = latest else { return edited }
        return .sleep(Sleep(
            start: merge(base.start, edited.start, latest.start),
            end: merge(base.end, edited.end, latest.end),
            location: merge(base.location, edited.location, latest.location)
        ))
    case .measurement(let base):
        guard case .measurement(let edited) = edited, case .measurement(let latest) = latest else { return edited }
        return .measurement(BabyMeasurement(
            at: merge(base.at, edited.at, latest.at),
            kind: merge(base.kind, edited.kind, latest.kind),
            value: merge(base.value, edited.value, latest.value)
        ))
    case .custom(let base):
        guard case .custom(let edited) = edited, case .custom(let latest) = latest else { return edited }
        return .custom(CustomEntry(
            categoryID: latest.categoryID,
            timing: merge(base.timing, edited.timing, latest.timing),
            value: merge(base.value, edited.value, latest.value)
        ))
    case .dose(let base):
        guard case .dose(let edited) = edited, case .dose(let latest) = latest else { return edited }
        return .dose(Dose(
            medicationID: merge(base.medicationID, edited.medicationID, latest.medicationID),
            at: merge(base.at, edited.at, latest.at),
            amount: merge(base.amount, edited.amount, latest.amount)
        ))
    case .note(let base):
        guard case .note(let edited) = edited, case .note(let latest) = latest else { return edited }
        return .note(Note(at: merge(base.at, edited.at, latest.at)))
    }
}
