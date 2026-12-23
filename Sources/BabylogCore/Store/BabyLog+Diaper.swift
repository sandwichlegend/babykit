import Foundation

extension BabyLog {
    /// The Diaper change a Member starts from now: the Family default contents, else this Baby's last
    /// Diaper change's contents, else Wet.
    public func newDiaperChange(for babyID: BabyID) throws -> DiaperChange {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        let babyRaw = babyID.rawValue
        let kindRaw = EntryKind.diaper.rawValue
        let last: DiaperContents? = try entries(
            matching: #Predicate { $0.babyID == babyRaw && $0.deletedAt == nil && $0.kind == kindRaw },
            fetchLimit: 1
        ).compactMap { entry in
            guard case .diaper(let diaper) = entry.payload else { return nil }
            return diaper.contents
        }.first
        let contents = try family(baby.familyID)?.settings.diaperContentsDefault ?? last ?? .wet
        return DiaperChange(at: now, contents: contents)
    }
}
