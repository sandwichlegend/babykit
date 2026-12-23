import Foundation

extension BabyLog {
    /// Makes `member` the Member this device logs as, and credits to it everything logged or edited under the ID used until now.
    ///
    /// A device logs under an ID of its own until it learns its iCloud user. Both are the same person,
    /// so their Entries move with them and no other Member ever sees a stranger in the Family.
    public func adoptMemberID(_ member: MemberID) throws {
        let previous = currentMemberID
        guard member != previous else { return }
        try transaction {
            for family in try families() {
                for var record in try records(in: family.id) {
                    let creditKeys: [FieldKey] = switch record.ref.type {
                    case .entry: [.loggedBy, .lastEditedBy, .deletedBy]
                    case .editChange: [.editedBy]
                    case .family, .member, .baby, .customCategory, .medication, .defaultDose, .pendingRole, .goal: []
                    }
                    var credits: FieldMap = [:]
                    for key in creditKeys where record.fields[key] == .string(previous.rawValue) {
                        credits[key] = .string(member.rawValue)
                    }
                    guard !credits.isEmpty else { continue }
                    record.set(credits, at: now)
                    try write(record, isNew: false)
                }
                if family.ownerID == previous {
                    try update(Family.ref(family.id), as: Family.self) { $0.ownerID = member }
                }
                guard let former = try self.member(previous, in: family.id) else { continue }
                if try self.member(member, in: family.id) == nil {
                    try insert(Member(id: member, familyID: family.id, displayName: former.displayName, role: former.role), in: family.id)
                }
                try remove(RecordRef(familyID: family.id, type: .member, id: previous.rawValue))
            }
        }
        currentMemberID = member
    }
}
