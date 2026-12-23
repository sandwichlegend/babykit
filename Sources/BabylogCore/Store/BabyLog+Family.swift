import Foundation

extension BabyLog {
    public func ensureFamily(named name: String, memberDisplayName: String) throws -> Family {
        if let family = try families().first { return family }
        return try createFamily(named: name, memberDisplayName: memberDisplayName)
    }

    public func createFamily(named name: String, memberDisplayName: String) throws -> Family {
        try transaction {
            let family = Family(name: name, createdAt: now, ownerID: currentMemberID)
            try insert(family, in: family.id)
            try insert(Member(id: currentMemberID, familyID: family.id, displayName: memberDisplayName, role: .parent), in: family.id)
            return family
        }
    }

    /// Oldest first.
    public func families() throws -> [Family] {
        try values(of: Family.self).sorted { ($0.createdAt, $0.id.rawValue) < ($1.createdAt, $1.id.rawValue) }
    }

    public func family(_ id: FamilyID) throws -> Family? {
        try value(Family.ref(id))
    }

    @discardableResult
    public func updateFamily(_ id: FamilyID, _ change: (inout Family) throws -> Void) throws -> Family {
        try requireParent(in: id)
        return try update(Family.ref(id), change)
    }

    public func members(in familyID: FamilyID) throws -> [Member] {
        try values(of: Member.self, in: familyID).sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    public func member(_ id: MemberID, in familyID: FamilyID) throws -> Member? {
        try value(RecordRef(familyID: familyID, type: .member, id: id.rawValue))
    }

    /// Saves a Member's name. Their role changes only through `setMemberRole(_:for:in:)`.
    public func saveMember(_ member: Member) throws {
        try transaction {
            if member.id != currentMemberID { try requireParent(in: member.familyID) }
            let ref = RecordRef(familyID: member.familyID, type: .member, id: member.id.rawValue)
            if try record(for: ref) == nil {
                try insert(member, in: member.familyID)
            } else {
                try update(ref, as: Member.self) { $0.displayName = member.displayName }
            }
        }
    }
}

extension BabyLog {
    @discardableResult
    public func addBaby(
        id: BabyID = BabyID(),
        to familyID: FamilyID,
        name: String,
        birthDate: Date,
        sex: Sex,
        dueDate: Date? = nil,
        avatar: BabyAvatar? = nil,
        birthTime: ClockTime? = nil
    ) throws -> Baby {
        try transaction {
            guard try family(familyID) != nil else { throw StoreError.notFound(.family, id: familyID.rawValue) }
            try requireParent(in: familyID)
            let baby = Baby(id: id, familyID: familyID, name: name, birthDate: birthDate, sex: sex, dueDate: dueDate, avatar: avatar,
                            birthTime: birthTime)
            try insert(baby, in: familyID)
            return baby
        }
    }

    @discardableResult
    public func updateBaby(_ id: BabyID, _ change: (inout Baby) throws -> Void) throws -> Baby {
        guard let baby = try baby(id) else { throw StoreError.notFound(.baby, id: id.rawValue) }
        try requireParent(in: baby.familyID)
        return try update(RecordRef(familyID: baby.familyID, type: .baby, id: id.rawValue), change)
    }

    /// Oldest Baby first.
    public func babies(in familyID: FamilyID) throws -> [Baby] {
        try values(of: Baby.self, in: familyID).sorted { ($0.birthDate, $0.id.rawValue) < ($1.birthDate, $1.id.rawValue) }
    }

    public func baby(_ id: BabyID) throws -> Baby? {
        try values(of: Baby.self).first { $0.id == id }
    }
}

extension Family {
    static func ref(_ id: FamilyID) -> RecordRef {
        RecordRef(familyID: id, type: .family, id: id.rawValue)
    }
}
