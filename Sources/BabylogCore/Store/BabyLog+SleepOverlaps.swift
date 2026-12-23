import Foundation

extension BabyLog {
    /// The Baby's Sleeps that overlap one another, for a Member to review. The flag is computed, so it clears
    /// as soon as an edit or delete leaves no overlap.
    public func overlappingSleepGroups(for babyID: BabyID) throws -> [SleepOverlapGroup] {
        SleepOverlapGroup.groups(in: try entries(for: babyID, kind: .sleep))
    }

    public func overlappingSleepIDs(for babyID: BabyID) throws -> Set<EntryID> {
        Set(try overlappingSleepGroups(for: babyID).flatMap(\.entryIDs))
    }

    /// Every Sleep in the Family that overlaps another of the same Baby.
    public func overlappingSleepIDs(in familyID: FamilyID) throws -> Set<EntryID> {
        let family = familyID.rawValue
        let kind = EntryKind.sleep.rawValue
        let sleeps = try entries(matching: #Predicate { $0.familyID == family && $0.deletedAt == nil && $0.kind == kind })
        return Set(SleepOverlapGroup.groups(in: sleeps).flatMap(\.entryIDs))
    }
}
