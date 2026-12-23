import Foundation

extension BabyLog {
    /// The Bottle feed a Member starts from: the Family default contents (else the last Bottle feed's), and the
    /// amount of this Baby's last Bottle feed that recorded one.
    public func newBottleFeed(for babyID: BabyID) throws -> BottleFeed {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        let babyRaw = babyID.rawValue
        let kindRaw = EntryKind.bottle.rawValue
        let recent = try entries(
            matching: #Predicate { $0.babyID == babyRaw && $0.deletedAt == nil && $0.kind == kindRaw },
            fetchLimit: 10
        )
        let firstAmount: ([Entry]) -> Volume? = { list in
            list.compactMap { entry -> Volume? in
                guard case .bottle(let bottle) = entry.payload else { return nil }
                return bottle.amount
            }.first
        }
        var amount = firstAmount(recent)
        if amount == nil, recent.count == 10 {
            amount = firstAmount(try entries(for: babyID, kind: .bottle))
        }
        let lastContents = recent.lazy.compactMap { entry -> BottleContents? in
            guard case .bottle(let bottle) = entry.payload else { return nil }
            return bottle.contents
        }.first
        let contents = try family(baby.familyID)?.settings.bottleContentsDefault ?? lastContents
        return BottleFeed(at: now, amount: amount, contents: contents)
    }
}
