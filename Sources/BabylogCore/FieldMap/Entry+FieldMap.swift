import Foundation

extension FieldKey {
    public static let babyID: FieldKey = "babyID"
    public static let kind: FieldKey = "kind"
    public static let notes: FieldKey = "notes"
    public static let loggedBy: FieldKey = "loggedBy"
    public static let lastEditedBy: FieldKey = "lastEditedBy"
    public static let deletedBy: FieldKey = "deletedBy"
    public static let isImported: FieldKey = "isImported"
    public static let checkInDismissedFor: FieldKey = "checkInDismissedFor"

    public static let startedAt: FieldKey = "startedAt"
    public static let endedAt: FieldKey = "endedAt"
    public static let sides: FieldKey = "sides"

    public static let diaperContents: FieldKey = "diaperContents"

    public static let bottleAmount: FieldKey = "bottleAmount"
    public static let bottleContents: FieldKey = "bottleContents"
    public static let bottleStart: FieldKey = "bottleStart"
    public static let bottleEnd: FieldKey = "bottleEnd"

    public static let pumpedLeft: FieldKey = "pumpedLeft"
    public static let pumpedRight: FieldKey = "pumpedRight"
    public static let pumpedBoth: FieldKey = "pumpedBoth"

    public static let sleepLocation: FieldKey = "sleepLocation"

    public static let measurementKind: FieldKey = "measurementKind"
    public static let measurementValue: FieldKey = "measurementValue"

    public static let customCategoryID: FieldKey = "customCategoryID"
    public static let customMode: FieldKey = "customMode"
    public static let customValue: FieldKey = "customValue"

    public static let medicationID: FieldKey = "medicationID"
    public static let doseAmount: FieldKey = "doseAmount"
}

extension Entry: FieldMapConvertible {
    public static let recordType = RecordType.entry

    public var recordID: String { id.rawValue }

    public var fields: FieldMap {
        var writer = FieldWriter()
        writer.set(.babyID, babyID.rawValue)
        writer.set(.kind, kind.rawValue)
        writer.set(.notes, notes)
        writer.set(.loggedBy, loggedBy.rawValue)
        writer.set(.lastEditedBy, lastEditedBy.rawValue)
        writer.set(.isImported, isImported)
        writer.set(.deletedAt, deletedAt)
        writer.set(.deletedBy, deletedBy?.rawValue)
        writer.set(.createdAt, createdAt)
        writer.set(.checkInDismissedFor, checkInDismissedFor)
        payload.write(to: &writer)
        return writer.fields
    }

    public init(recordID: String, familyID: FamilyID, fields: FieldMap) throws {
        let reader = FieldReader(fields: fields)
        self.init(
            id: EntryID(rawValue: recordID),
            babyID: BabyID(rawValue: try reader.string(.babyID)),
            payload: try EntryPayload(kind: try reader.enum(.kind), reader: reader),
            notes: try reader.string(.notes),
            loggedBy: MemberID(rawValue: try reader.string(.loggedBy)),
            lastEditedBy: MemberID(rawValue: try reader.string(.lastEditedBy)),
            isImported: try reader.bool(.isImported),
            deletedAt: try reader.optionalDate(.deletedAt),
            deletedBy: try reader.optionalString(.deletedBy).map(MemberID.init(rawValue:)),
            createdAt: try reader.date(.createdAt),
            checkInDismissedFor: try reader.optionalDate(.checkInDismissedFor)
        )
    }
}

extension EntryPayload {
    fileprivate func write(to writer: inout FieldWriter) {
        switch self {
        case .diaper(let diaper):
            writer.set(.startedAt, diaper.at)
            writer.set(.diaperContents, diaper.contents.rawValue)
        case .breastfeed(let breastfeed):
            breastfeed.timing.write(to: &writer)
        case .bottle(let bottle):
            writer.set(.startedAt, bottle.at)
            writer.set(.bottleAmount, bottle.amount?.milliliters)
            writer.set(.bottleContents, bottle.contents?.rawValue)
            writer.set(.bottleStart, bottle.start)
            writer.set(.bottleEnd, bottle.end)
        case .pumping(let pumping):
            pumping.timing.write(to: &writer)
            writer.set(.pumpedLeft, pumping.amounts[.left]?.milliliters)
            writer.set(.pumpedRight, pumping.amounts[.right]?.milliliters)
            writer.set(.pumpedBoth, pumping.amounts[.both]?.milliliters)
        case .sleep(let sleep):
            writer.set(.startedAt, sleep.start)
            writer.set(.endedAt, sleep.end)
            writer.set(.sleepLocation, sleep.location?.rawValue)
        case .measurement(let measurement):
            writer.set(.startedAt, measurement.at)
            writer.set(.measurementKind, measurement.kind.rawValue)
            writer.set(.measurementValue, measurement.value)
        case .custom(let custom):
            writer.set(.customCategoryID, custom.categoryID.rawValue)
            writer.set(.customValue, custom.value)
            switch custom.timing {
            case .moment(let at):
                writer.set(.customMode, CustomCategoryMode.moment.rawValue)
                writer.set(.startedAt, at)
                writer.set(.endedAt, nil as Date?)
            case .timed(let start, let end):
                writer.set(.customMode, CustomCategoryMode.timed.rawValue)
                writer.set(.startedAt, start)
                writer.set(.endedAt, end)
            }
        case .dose(let dose):
            writer.set(.startedAt, dose.at)
            writer.set(.medicationID, dose.medicationID.rawValue)
            writer.set(.doseAmount, dose.amount)
        case .note(let note):
            writer.set(.startedAt, note.at)
        }
    }

    fileprivate init(kind: EntryKind, reader: FieldReader) throws {
        switch kind {
        case .diaper:
            self = .diaper(DiaperChange(at: try reader.date(.startedAt), contents: try reader.enum(.diaperContents)))
        case .breastfeed:
            self = .breastfeed(Breastfeed(try SideTiming(reader: reader)))
        case .bottle:
            self = .bottle(BottleFeed(
                at: try reader.date(.startedAt),
                amount: try reader.optionalDouble(.bottleAmount).map(Volume.init(milliliters:)),
                contents: try reader.optionalEnum(.bottleContents),
                start: try reader.optionalDate(.bottleStart),
                end: try reader.optionalDate(.bottleEnd)
            ))
        case .pumping:
            var amounts: [PumpingBreast: Volume] = [:]
            amounts[.left] = try reader.optionalDouble(.pumpedLeft).map(Volume.init(milliliters:))
            amounts[.right] = try reader.optionalDouble(.pumpedRight).map(Volume.init(milliliters:))
            amounts[.both] = try reader.optionalDouble(.pumpedBoth).map(Volume.init(milliliters:))
            self = .pumping(PumpingSession(try SideTiming(reader: reader), amounts: amounts))
        case .sleep:
            self = .sleep(Sleep(
                start: try reader.date(.startedAt),
                end: try reader.optionalDate(.endedAt),
                location: try reader.optionalEnum(.sleepLocation)
            ))
        case .measurement:
            self = .measurement(BabyMeasurement(
                at: try reader.date(.startedAt),
                kind: try reader.enum(.measurementKind),
                value: try reader.double(.measurementValue)
            ))
        case .custom:
            let start = try reader.date(.startedAt)
            let timing: CustomTiming = switch try reader.enum(.customMode, CustomCategoryMode.self) {
            case .moment: .moment(at: start)
            case .timed: .timed(start: start, end: try reader.optionalDate(.endedAt))
            }
            self = .custom(CustomEntry(
                categoryID: CustomCategoryID(rawValue: try reader.string(.customCategoryID)),
                timing: timing,
                value: try reader.optionalDouble(.customValue)
            ))
        case .dose:
            self = .dose(Dose(
                medicationID: MedicationID(rawValue: try reader.string(.medicationID)),
                at: try reader.date(.startedAt),
                amount: try reader.optionalDouble(.doseAmount)
            ))
        case .note:
            self = .note(Note(at: try reader.date(.startedAt)))
        }
    }
}

extension SideTiming {
    /// A Moment is the only Breastfeed or Pumping session with a `startedAt`. Its Sides go out as Sides of no length,
    /// ended at its time, so a babylog from before Moments shows it as a short ended feed rather than dropping it.
    /// Sync merges field by field, so a `startedAt` reads as a Moment only while the Sides and end still match it:
    /// a later timed edit from a phone that never saw the Moment, or from an older babylog, leaves it stale.
    fileprivate func write(to writer: inout FieldWriter) {
        switch self {
        case .timed(let timer):
            writer.set(.startedAt, nil as Date?)
            writer.set(.sides, encoding: timer.sides)
            writer.set(.endedAt, timer.endedAt)
        case .moment(let at, let breasts):
            writer.set(.startedAt, at)
            writer.set(.sides, encoding: breasts.map { Side(breast: $0, start: at, end: at) })
            writer.set(.endedAt, at)
        }
    }

    fileprivate init(reader: FieldReader) throws {
        let sides: [Side<Choice>] = try reader.decoding(.sides)
        let endedAt = try reader.optionalDate(.endedAt)
        if let at = try reader.optionalDate(.startedAt), endedAt == at, sides.allSatisfy({ $0.start == at && $0.end == at }) {
            self = .moment(at: at, sides: sides.map(\.breast))
        } else {
            self = .timed(SideTimer(sides: sides, endedAt: endedAt).reconciled())
        }
    }
}

extension FieldRecord {
    func sides(applyingEditFrom other: FieldMap) -> FieldValue? {
        let reader = FieldReader(fields: fields)
        let edit = FieldReader(fields: other)
        switch fields[.kind] {
        case .string(EntryKind.breastfeed.rawValue): return reader.sides(Breast.self, applying: edit)
        case .string(EntryKind.pumping.rawValue): return reader.sides(PumpingBreast.self, applying: edit)
        default: return nil
        }
    }
}

extension FieldReader {
    fileprivate func sides<Choice: SideChoice>(_ choice: Choice.Type, applying edit: FieldReader) -> FieldValue? {
        guard let sides = try? decoding(.sides, [Side<Choice>].self), let end = sides.last?.end,
              var edited = try? edit.decoding(.sides, [Side<Choice>].self), edited.count == sides.count,
              let last = edited.last, last.start <= end, last.end != nil else { return nil }
        edited[edited.count - 1].end = end
        var writer = FieldWriter()
        writer.set(.sides, encoding: edited)
        return writer.fields[.sides]
    }
}
