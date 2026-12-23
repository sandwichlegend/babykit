import Foundation

extension BabyLog {
    /// A Member with no record yet, such as one still joining, reads as a Parent, like Members from before roles existed.
    public func role(of memberID: MemberID, in familyID: FamilyID) throws -> MemberRole {
        if try family(familyID)?.ownerID == memberID { return .parent }
        return try member(memberID, in: familyID)?.role ?? .parent
    }

    public func permissions(in familyID: FamilyID) throws -> FamilyPermissions {
        let ownerID = try family(familyID)?.ownerID
        return FamilyPermissions(
            role: try role(of: currentMemberID, in: familyID),
            isFamilyOwner: ownerID == currentMemberID,
            currentMemberID: currentMemberID,
            familyOwnerID: ownerID
        )
    }

    func requireParent(in familyID: FamilyID) throws {
        guard try role(of: currentMemberID, in: familyID) == .parent else { throw PermissionError.parentOnly }
    }

    /// A Parent may demote themselves, but nobody can demote the Family owner.
    @discardableResult
    public func setMemberRole(_ role: MemberRole, for memberID: MemberID, in familyID: FamilyID) throws -> Member {
        try transaction {
            try requireParent(in: familyID)
            if role == .caregiver, try family(familyID)?.ownerID == memberID { throw PermissionError.cannotDemoteFamilyOwner }
            let ref = RecordRef(familyID: familyID, type: .member, id: memberID.rawValue)
            guard try record(for: ref) != nil else { throw StoreError.notFound(.member, id: memberID.rawValue) }
            return try update(ref, as: Member.self) { $0.role = role }
        }
    }

    /// Checks that the current Member may take `memberID` out of the Family. iCloud removes them from the share.
    public func validateRemoveMember(_ memberID: MemberID, from familyID: FamilyID) throws {
        try requireParent(in: familyID)
        if try family(familyID)?.ownerID == memberID { throw PermissionError.cannotRemoveFamilyOwner }
    }

    /// Records who holds a Family made before roles existed. A Family that already has an owner keeps it.
    public func setFamilyOwner(_ ownerID: MemberID, in familyID: FamilyID) throws {
        try transaction {
            guard let family = try family(familyID) else { throw StoreError.notFound(.family, id: familyID.rawValue) }
            guard family.ownerID == nil else { return }
            try update(Family.ref(familyID), as: Family.self) { $0.ownerID = ownerID }
        }
    }
}

extension BabyLog {
    public func setPendingRole(_ role: MemberRole, for participantKey: String, in familyID: FamilyID) throws {
        try transaction {
            guard try family(familyID) != nil else { throw StoreError.notFound(.family, id: familyID.rawValue) }
            try requireParent(in: familyID)
            let ref = PendingRole.ref(participantKey, in: familyID)
            let existing = try record(for: ref)
            var updated = existing ?? FieldRecord(ref: ref)
            updated.set(PendingRole(id: participantKey, familyID: familyID, role: role).fields, at: now)
            // A fresh invite with the same role as an old one still needs a new timestamp to win over later role changes.
            updated.fieldModifiedAt[.role] = now
            try write(updated, isNew: existing == nil)
        }
    }

    public func pendingRole(for participantKey: String, in familyID: FamilyID) throws -> MemberRole? {
        try value(PendingRole.ref(participantKey, in: familyID), as: PendingRole.self)?.role
    }

    /// The newest pending role across `participantKeys`, so a fresh invite under a new participant ID beats a stale one under the Member ID.
    public func pendingRole(for participantKeys: [String], in familyID: FamilyID) throws -> MemberRole? {
        try matchedPendingRole(for: participantKeys, includeCurrentMember: false, in: familyID)?.role
    }

    public func pendingRoles(in familyID: FamilyID) throws -> [String: MemberRole] {
        Dictionary(try values(of: PendingRole.self, in: familyID).map { ($0.id, $0.role) }, uniquingKeysWith: { first, _ in first })
    }

    public func removePendingRole(for participantKey: String, in familyID: FamilyID) throws {
        try transaction {
            try requireParent(in: familyID)
            try remove(PendingRole.ref(participantKey, in: familyID))
        }
    }

    /// The role a Parent picked when inviting whoever answers to any of `participantKeys`. Someone nobody picked a role for joins as a Caregiver.
    public func resolveJoiningRole(for participantKeys: [String], in familyID: FamilyID) throws -> MemberRole {
        try matchedPendingRole(for: participantKeys, includeCurrentMember: true, in: familyID)?.role ?? .caregiver
    }

    /// Adds the current Member to a Family they were invited to, or applies a newer invite role when a removed Member returns.
    @discardableResult
    public func joinFamily(_ familyID: FamilyID, displayName: String, participantKeys: [String] = []) throws -> Member {
        try transaction {
            let matched = try matchedPendingRole(for: participantKeys, includeCurrentMember: true, in: familyID)
            let ref = RecordRef(familyID: familyID, type: .member, id: currentMemberID.rawValue)
            if let existing = try member(currentMemberID, in: familyID) {
                guard let matched, try family(familyID)?.ownerID != currentMemberID else { return existing }
                let memberStamp = try record(for: ref)?.fieldModifiedAt[.role] ?? .distantPast
                guard matched.modifiedAt >= memberStamp, matched.role != existing.role else { return existing }
                return try update(ref, as: Member.self) { $0.role = matched.role }
            }
            let member = Member(id: currentMemberID, familyID: familyID, displayName: displayName, role: matched?.role ?? .caregiver)
            try insert(member, in: familyID)
            return member
        }
    }

    private func matchedPendingRole(
        for participantKeys: [String],
        includeCurrentMember: Bool,
        in familyID: FamilyID
    ) throws -> (role: MemberRole, modifiedAt: Date)? {
        var keys = participantKeys
        if includeCurrentMember, !keys.contains(currentMemberID.rawValue) { keys.append(currentMemberID.rawValue) }
        var newest: (role: MemberRole, modifiedAt: Date)?
        for key in keys {
            guard let pending = try record(for: PendingRole.ref(key, in: familyID)) else { continue }
            let role = try pending.decoded(as: PendingRole.self).role
            let modifiedAt = pending.fieldModifiedAt[.role] ?? .distantPast
            if newest == nil || modifiedAt > newest!.modifiedAt {
                newest = (role, modifiedAt)
            }
        }
        return newest
    }
}

extension PendingRole {
    static func ref(_ participantKey: String, in familyID: FamilyID) -> RecordRef {
        RecordRef(familyID: familyID, type: .pendingRole, id: participantKey)
    }
}
