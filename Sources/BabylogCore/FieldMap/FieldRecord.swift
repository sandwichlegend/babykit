import Foundation

package struct TimerStop: Hashable, Codable, Sendable {
    package struct SavedSides: Hashable, Codable, Sendable {
        package let data: Data
        package let modifiedAt: Date
        package let end: Date
    }

    /// The stamp of `endedAt` while it was nil identifies the run, even after Continue.
    package let run: Date
    package var resolvedConflict = false
    package var beforeSwitch: SavedSides?
}

public struct FieldRecord: Hashable, Codable, Sendable {
    public var ref: RecordRef
    public var fields: FieldMap
    public var fieldModifiedAt: [FieldKey: Date]
    package var timerStop: TimerStop?

    public init(ref: RecordRef, fields: FieldMap = [:], fieldModifiedAt: [FieldKey: Date] = [:]) {
        self.ref = ref
        self.fields = fields
        self.fieldModifiedAt = fieldModifiedAt
    }

    /// Writes `newFields` and stamps each key whose value changed with `now`.
    /// Keys this version does not know stay as they are, so a newer version's fields survive an edit here.
    /// Any change but a delete or restore also stamps `lastEditedBy` when `newFields` names it, unchanged or not,
    /// so the Member who edits last wins the credit in a merge.
    public mutating func set(_ newFields: FieldMap, at now: Date) {
        if let saved = timerStop?.beforeSwitch, let sides = newFields[.sides], sides != fields[.sides],
           sides != (try? decoded(as: Entry.self).fields[.sides]),
           case .data(let data) = asStopped.sides(applyingEditFrom: newFields) {
            timerStop?.beforeSwitch = TimerStop.SavedSides(data: data, modifiedAt: now, end: saved.end)
        }
        var edited = false
        for (key, value) in newFields where fields[key] != value {
            if ref.type == .entry, key == .endedAt {
                timerStop = fields[key] == .null ? fieldModifiedAt[key].map { TimerStop(run: $0) } : nil
            }
            fields[key] = value
            fieldModifiedAt[key] = now
            if key != .deletedAt && key != .deletedBy { edited = true }
        }
        if edited, newFields[.lastEditedBy] != nil { fieldModifiedAt[.lastEditedBy] = now }
    }

    /// Continue and explicit end edits start a newer revision. Within a revision the first stop wins.
    public func merged(with other: FieldRecord) -> FieldRecord {
        if let revision = timerRevision, let otherRevision = other.timerRevision {
            if revision != otherRevision {
                return revision > otherRevision ? keepingTimerAndMerging(other) : other.keepingTimerAndMerging(self)
            }
            if let stop, let otherStop = other.stop, stop != otherStop {
                let (first, later) = stop < otherStop ? (self, other) : (other, self)
                var result = first.asStopped.keepingTimerAndMerging(later.asStopped)
                result.timerStop?.resolvedConflict = true
                return result
            }
            if resolvedStop != other.resolvedStop {
                return resolvedStop ? keepingTimerAndMerging(other.asStopped) : other.keepingTimerAndMerging(asStopped)
            }
            if timerStop != nil, other.fields[.endedAt] == .null { return mergingRunningTimer(other) }
            if other.timerStop != nil, fields[.endedAt] == .null { return other.mergingRunningTimer(self) }
            if timerStop?.beforeSwitch != nil || other.timerStop?.beforeSwitch != nil {
                let own = fieldModifiedAt[.sides] ?? .distantPast
                let incoming = other.fieldModifiedAt[.sides] ?? .distantPast
                if own != incoming {
                    return own > incoming ? mergingFields(from: other, keeping: [.endedAt]) : other.mergingFields(from: self, keeping: [.endedAt])
                }
            }
        }
        return mergingFields(from: other)
    }

    private var resolvedStop: Bool { timerStop?.resolvedConflict == true }

    private var timerRevision: Date? {
        guard ref.type == .entry else { return nil }
        return timerStop?.run ?? fieldModifiedAt[.endedAt]
    }

    private var stop: (savedAt: Date, end: Date)? {
        guard timerStop != nil, let savedAt = fieldModifiedAt[.endedAt], case .date(let end) = fields[.endedAt] else { return nil }
        return (savedAt, timerStop?.beforeSwitch?.end ?? end)
    }

    private var asStopped: FieldRecord {
        guard let saved = timerStop?.beforeSwitch else { return self }
        var result = self
        result.fields[.sides] = .data(saved.data)
        result.fieldModifiedAt[.sides] = saved.modifiedAt
        result.fields[.endedAt] = .date(saved.end)
        result.timerStop?.beforeSwitch = nil
        return result
    }

    private func mergingRunningTimer(_ running: FieldRecord) -> FieldRecord {
        var result = mergingFields(from: running, keeping: [.endedAt])
        guard result.fields[.sides] != fields[.sides], case .data(let data) = fields[.sides],
              let modifiedAt = fieldModifiedAt[.sides], let end = stop?.end else { return result }
        if timerStop?.beforeSwitch == nil {
            result.timerStop?.beforeSwitch = TimerStop.SavedSides(data: data, modifiedAt: modifiedAt, end: end)
        }
        result.fields[.endedAt] = .date(end)
        if let effectiveEnd = try? result.decoded(as: Entry.self).payload.endedAt {
            result.fields[.endedAt] = .date(effectiveEnd)
        }
        return result
    }

    private func keepingTimerAndMerging(_ other: FieldRecord) -> FieldRecord {
        var keep: Set<FieldKey> = [.endedAt, .sides]
        if let startEdit = other.fieldModifiedAt[.startedAt], let revision = timerRevision, startEdit < revision,
           other.fields[.endedAt] == .null || startEdit <= (other.fieldModifiedAt[.endedAt] ?? .distantPast) {
            keep.insert(.startedAt)
        }
        var result = mergingFields(from: other, keeping: keep)
        guard case .date = fields[.endedAt], fields[.sides] != nil else { return result }
        if case .date = other.fields[.endedAt],
           let edit = other.fieldModifiedAt[.sides], let saved = other.fieldModifiedAt[.endedAt],
           edit > saved, edit > (fieldModifiedAt[.sides] ?? .distantPast),
           let sides = sides(applyingEditFrom: other.fields) {
            result.fields[.sides] = sides
            result.fieldModifiedAt[.sides] = edit
        }
        return result
    }

    private func mergingFields(from other: FieldRecord, keeping: Set<FieldKey> = []) -> FieldRecord {
        var result = self
        for (key, otherValue) in other.fields where !keeping.contains(key) {
            let otherTime = other.fieldModifiedAt[key] ?? .distantPast
            if let value = fields[key] {
                let time = fieldModifiedAt[key] ?? .distantPast
                if key == .endedAt, time == otherTime, value == otherValue, let stop = other.timerStop {
                    result.timerStop = stop
                }
                guard otherTime > time || (otherTime == time && otherValue > value) else { continue }
            }
            if key == .endedAt { result.timerStop = other.timerStop }
            result.fields[key] = otherValue
            result.fieldModifiedAt[key] = other.fieldModifiedAt[key]
        }
        if case .date(let start) = result.fields[.startedAt], case .date(let end) = result.fields[.endedAt], start > end {
            let winner = result.fields[.endedAt] == fields[.endedAt] ? self : other
            result.fields[.startedAt] = winner.fields[.startedAt]
            result.fieldModifiedAt[.startedAt] = winner.fieldModifiedAt[.startedAt]
        }
        return result
    }

    public func decoded<Record: FieldMapConvertible>(as type: Record.Type = Record.self) throws -> Record {
        try Record(recordID: ref.id, familyID: ref.familyID, fields: fields)
    }
}
