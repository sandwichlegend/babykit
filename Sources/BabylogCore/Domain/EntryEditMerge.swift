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
    switch (base, edited, latest) {
    case (.diaper(let base), .diaper(let edited), .diaper(let latest)):
        return .diaper(DiaperChange(
            at: merge(base.at, edited.at, latest.at),
            contents: merge(base.contents, edited.contents, latest.contents)
        ))
    case (.breastfeed(let base), .breastfeed(let edited), .breastfeed(let latest)):
        return .breastfeed(Breastfeed(merge(base.timing, edited.timing, latest.timing)))
    case (.bottle(let base), .bottle(let edited), .bottle(let latest)):
        return .bottle(BottleFeed(
            at: merge(base.at, edited.at, latest.at),
            amount: merge(base.amount, edited.amount, latest.amount),
            contents: merge(base.contents, edited.contents, latest.contents),
            start: merge(base.start, edited.start, latest.start),
            end: merge(base.end, edited.end, latest.end)
        ))
    case (.pumping(let base), .pumping(let edited), .pumping(let latest)):
        var amounts: [PumpingBreast: Volume] = [:]
        for breast in PumpingBreast.allCases {
            amounts[breast] = merge(base.amounts[breast], edited.amounts[breast], latest.amounts[breast])
        }
        return .pumping(PumpingSession(merge(base.timing, edited.timing, latest.timing), amounts: amounts))
    case (.sleep(let base), .sleep(let edited), .sleep(let latest)):
        return .sleep(Sleep(
            start: merge(base.start, edited.start, latest.start),
            end: merge(base.end, edited.end, latest.end),
            location: merge(base.location, edited.location, latest.location)
        ))
    case (.measurement(let base), .measurement(let edited), .measurement(let latest)):
        return .measurement(BabyMeasurement(
            at: merge(base.at, edited.at, latest.at),
            kind: merge(base.kind, edited.kind, latest.kind),
            value: merge(base.value, edited.value, latest.value)
        ))
    case (.custom(let base), .custom(let edited), .custom(let latest)):
        return .custom(CustomEntry(
            categoryID: latest.categoryID,
            timing: merge(base.timing, edited.timing, latest.timing),
            value: merge(base.value, edited.value, latest.value)
        ))
    case (.note(let base), .note(let edited), .note(let latest)):
        return .note(Note(at: merge(base.at, edited.at, latest.at)))
    default:
        return edited
    }
}
