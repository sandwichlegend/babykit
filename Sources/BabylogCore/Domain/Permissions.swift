import Foundation

public enum PermissionError: Error, Equatable {
    case parentOnly
    case notYoursToDelete
    case notYoursToRestore
    case notYoursToUndo
    case cannotDemoteFamilyOwner
    case cannotRemoveFamilyOwner
}

/// What the current Member may do in a Family. The app hides what this refuses, and the store refuses it again (ADR 0004).
public struct FamilyPermissions: Hashable, Sendable {
    public let role: MemberRole
    public let isFamilyOwner: Bool
    public let currentMemberID: MemberID
    public let familyOwnerID: MemberID?

    public init(role: MemberRole, isFamilyOwner: Bool, currentMemberID: MemberID, familyOwnerID: MemberID?) {
        self.role = role
        self.isFamilyOwner = isFamilyOwner
        self.currentMemberID = currentMemberID
        self.familyOwnerID = familyOwnerID
    }

    public var isParent: Bool { role == .parent }
    public var canEditFamilySetup: Bool { isParent }
    public var canImportOrExport: Bool { isParent }
    public var canManageMembers: Bool { isParent }
    public var canDeleteFamily: Bool { isFamilyOwner }

    public func canChangeRole(of memberID: MemberID) -> Bool {
        isParent && memberID != familyOwnerID
    }

    public func canRemove(_ memberID: MemberID) -> Bool {
        isParent && memberID != familyOwnerID && memberID != currentMemberID
    }

    public func canDelete(_ entry: Entry) -> Bool {
        isParent || entry.loggedBy == currentMemberID
    }

    /// An Entry deleted before `deletedBy` existed counts as deleted by whoever logged it.
    public func canRestore(_ entry: Entry) -> Bool {
        isParent || (entry.deletedBy ?? entry.loggedBy) == currentMemberID
    }

    public func canUndo(_ change: EditChange) -> Bool {
        isParent || change.editedBy == currentMemberID
    }
}
