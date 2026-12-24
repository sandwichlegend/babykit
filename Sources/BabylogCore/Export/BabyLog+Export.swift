import Foundation

public struct ExportFile: Hashable, Sendable {
    public var name: String
    public var data: Data
}

extension BabyLog {
    /// The whole Family, Trash and Archived Medications included.
    public func archive(of familyID: FamilyID) throws -> FamilyArchive {
        guard let family = try family(familyID) else { throw StoreError.notFound(.family, id: familyID.rawValue) }
        try requireParent(in: familyID)
        let key = familyID.rawValue
        let entries = try self.entries(matching: #Predicate { $0.familyID == key })
        let babies = try babies(in: familyID)
        let defaultDoses = try values(of: DefaultDose.self, in: familyID)
        return FamilyArchive(
            format: FamilyArchive.formatName,
            version: FamilyArchive.currentVersion,
            exportedAt: now,
            family: .init(id: family.id.rawValue, name: family.name, settings: .init(family.settings), ownerID: family.ownerID?.rawValue),
            members: try members(in: familyID).map { .init(id: $0.id.rawValue, displayName: $0.displayName, role: $0.role) },
            babies: babies.map(FamilyArchive.Baby.init),
            customCategories: try values(of: CustomCategory.self, in: familyID)
                .sorted { ($0.name, $0.id.rawValue) < ($1.name, $1.id.rawValue) }
                .map {
                    .init(id: $0.id.rawValue, name: $0.name, mode: $0.mode, tracksNumber: $0.tracksNumber, unit: $0.unit,
                          timerLimit: $0.timerLimit?.timeInterval, iconSymbol: $0.iconSymbol, colorName: $0.colorName, deletedAt: $0.deletedAt)
                },
            medications: try medications(in: familyID, includeArchived: true).map { medication in
                .init(id: medication.id.rawValue, name: medication.name, unit: medication.unit, symbol: medication.symbol,
                      archivedAt: medication.archivedAt,
                      defaultDoses: babies.compactMap { baby in
                          defaultDoses.first { $0.medicationID == medication.id && $0.babyID == baby.id }
                              .map { .init(babyID: baby.id.rawValue, amount: $0.amount) }
                      })
            },
            entries: entries.reversed().map {
                .init(id: $0.id.rawValue, babyID: $0.babyID.rawValue, payload: $0.payload, notes: $0.notes,
                      loggedBy: $0.loggedBy.rawValue, lastEditedBy: $0.lastEditedBy.rawValue,
                      isImported: $0.isImported, createdAt: $0.createdAt, deletedAt: $0.deletedAt)
            },
            goals: try goals(in: familyID, includeArchived: true).map {
                .init(id: $0.id.rawValue, babyID: $0.babyID.rawValue, name: $0.name, subject: $0.subject, metric: $0.metric,
                      schedule: $0.schedule, preset: $0.preset, createdAt: $0.createdAt, archivedAt: $0.archivedAt)
            }
        )
    }

    /// One CSV file per kind of Entry, one per Custom category, and the complete JSON file. Deleted Entries appear only in the JSON.
    public func exportFiles(of familyID: FamilyID, timeZone: TimeZone = .current) throws -> [ExportFile] {
        let archive = try archive(of: familyID)
        let sheets = SpreadsheetExport(archive: archive, timeZone: timeZone)
        return sheets.files() + [ExportFile(name: FamilyArchive.fileName, data: try archive.encoded())]
    }

    /// The Export as one zip a parent can share or save.
    public func exportZip(of familyID: FamilyID, timeZone: TimeZone = .current) throws -> Data {
        ZipArchive.make(try exportFiles(of: familyID, timeZone: timeZone).map { ($0.name, $0.data) }, modified: now)
    }

    /// The Export zip's file name, dated by the local day it is now.
    public func exportFileName(timeZone: TimeZone = .current) -> String {
        "BabyKit Export \(now.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())).zip"
    }
}

public struct RestoreSummary: Hashable, Sendable {
    public var babies: Int
    public var customCategories: Int
    public var medications: Int
    public var entries: Int
    public var goals: Int
}

extension BabyLog {
    /// Restores an Export into a Family with no Babies or Medications yet. Into any Family but the one exported,
    /// Babies, Custom categories, Medications, and Entries get new IDs, because Entries are looked up by ID alone.
    @discardableResult
    public func restore(_ archive: FamilyArchive, into familyID: FamilyID) throws -> RestoreSummary {
        let key = familyID.rawValue
        return try transaction {
            try requireParent(in: familyID)
            guard try babies(in: familyID).isEmpty,
                  try medications(in: familyID, includeArchived: true).isEmpty,
                  try entries(matching: #Predicate { $0.familyID == key }).isEmpty
            else { throw FamilyArchiveError.familyNotEmpty }

            let keepIDs = archive.family.id == familyID.rawValue
            func newID(_ id: String) -> String { keepIDs ? id : UUID().uuidString }
            let babyIDs = Dictionary(archive.babies.map { ($0.id, BabyID(rawValue: newID($0.id))) }, uniquingKeysWith: { a, _ in a })
            let categoryIDs = Dictionary(archive.customCategories.map { ($0.id, CustomCategoryID(rawValue: newID($0.id))) }, uniquingKeysWith: { a, _ in a })
            let medicationIDs = Dictionary(archive.medications.map { ($0.id, MedicationID(rawValue: newID($0.id))) }, uniquingKeysWith: { a, _ in a })

            try updateFamily(familyID) {
                $0.name = archive.family.name
                $0.settings = archive.family.settings.domain
            }
            for archived in archive.members {
                let member = Member(id: MemberID(rawValue: archived.id), familyID: familyID, displayName: archived.displayName,
                                    role: archived.role ?? .parent)
                let ref = RecordRef(familyID: familyID, type: .member, id: archived.id)
                // A Member already in the Family keeps their role, so restoring can't promote or demote anyone.
                if try record(for: ref) == nil {
                    try insert(member, in: familyID)
                } else {
                    try update(ref, as: Member.self) { $0.displayName = member.displayName }
                }
            }
            for baby in archive.babies {
                try insert(
                    Baby(
                        id: babyIDs[baby.id]!,
                        familyID: familyID,
                        name: baby.name,
                        birthDate: baby.birthDate,
                        sex: baby.sex,
                        dueDate: baby.dueDate,
                        avatar: try baby.avatar(),
                        birthTime: baby.birthTime
                    ),
                    in: familyID
                )
            }
            for category in archive.customCategories {
                try insert(CustomCategory(
                    id: categoryIDs[category.id]!,
                    familyID: familyID,
                    name: category.name,
                    mode: category.mode,
                    unit: category.unit,
                    tracksNumber: category.tracksNumber,
                    timerLimit: category.timerLimit.map { .seconds($0) },
                    iconSymbol: category.iconSymbol,
                    colorName: category.colorName,
                    deletedAt: category.deletedAt
                ).normalized, in: familyID)
            }
            for medication in archive.medications {
                let id = medicationIDs[medication.id]!
                try insert(Medication(id: id, familyID: familyID, name: medication.name, unit: medication.unit, symbol: medication.symbol,
                                      archivedAt: medication.archivedAt), in: familyID)
                for dose in medication.defaultDoses {
                    guard let babyID = babyIDs[dose.babyID] else { throw FamilyArchiveError.unknownBaby(dose.babyID) }
                    try insert(DefaultDose(medicationID: id, babyID: babyID, amount: dose.amount), in: familyID)
                }
            }
            for archived in archive.entries {
                guard let babyID = babyIDs[archived.babyID] else { throw FamilyArchiveError.unknownBaby(archived.babyID) }
                var payload = archived.payload
                switch payload {
                case .custom(var custom):
                    guard let categoryID = categoryIDs[custom.categoryID.rawValue] else {
                        throw FamilyArchiveError.unknownCustomCategory(custom.categoryID.rawValue)
                    }
                    custom.categoryID = categoryID
                    payload = .custom(custom)
                case .dose(var dose):
                    guard let medicationID = medicationIDs[dose.medicationID.rawValue] else {
                        throw FamilyArchiveError.unknownMedication(dose.medicationID.rawValue)
                    }
                    dose.medicationID = medicationID
                    payload = .dose(dose)
                default:
                    break
                }
                try insert(Entry(
                    id: EntryID(rawValue: newID(archived.id)),
                    babyID: babyID,
                    payload: payload,
                    notes: archived.notes,
                    loggedBy: MemberID(rawValue: archived.loggedBy),
                    lastEditedBy: MemberID(rawValue: archived.lastEditedBy),
                    isImported: archived.isImported,
                    deletedAt: archived.deletedAt,
                    createdAt: archived.createdAt
                ), in: familyID)
            }
            // Goals a preset made together keep sharing a group, under a new one outside the exported Family.
            var groupIDs: [String: String] = [:]
            for archived in archive.goals {
                guard let babyID = babyIDs[archived.babyID] else { throw FamilyArchiveError.unknownBaby(archived.babyID) }
                var subject = archived.subject
                if case .custom(let id) = subject {
                    guard let categoryID = categoryIDs[id.rawValue] else { throw FamilyArchiveError.unknownCustomCategory(id.rawValue) }
                    subject = .custom(categoryID)
                }
                var preset = archived.preset
                if let tag = preset {
                    preset?.groupID = groupIDs[tag.groupID] ?? newID(tag.groupID)
                    groupIDs[tag.groupID] = preset?.groupID
                }
                try insert(BabylogCore.Goal(
                    id: GoalID(rawValue: newID(archived.id)),
                    familyID: familyID,
                    babyID: babyID,
                    name: archived.name,
                    subject: subject,
                    metric: archived.metric,
                    schedule: archived.schedule,
                    preset: preset,
                    createdAt: archived.createdAt,
                    archivedAt: archived.archivedAt
                ), in: familyID)
            }
            return RestoreSummary(
                babies: archive.babies.count,
                customCategories: archive.customCategories.count,
                medications: archive.medications.count,
                entries: archive.entries.count,
                goals: archive.goals.count
            )
        }
    }

    @discardableResult
    public func replaceAll(with archive: FamilyArchive) throws -> FamilyID {
        try transaction {
            for family in try families() {
                try purge(try records(in: family.id).map(\.ref))
            }
            let family = Family(
                id: FamilyID(rawValue: archive.family.id),
                name: archive.family.name,
                createdAt: now,
                ownerID: archive.family.ownerID.map(MemberID.init(rawValue:)) ?? currentMemberID
            )
            try insert(family, in: family.id)
            try restore(archive, into: family.id)
            return family.id
        }
    }
}

extension FamilyArchive.Baby {
    init(_ baby: Baby) {
        self.init(id: baby.id.rawValue, name: baby.name, birthDate: baby.birthDate, sex: baby.sex, dueDate: baby.dueDate)
        birthTime = baby.birthTime
        switch baby.avatar {
        case .photo(let jpeg): photo = jpeg.base64EncodedString()
        case .emoji(let emoji, let color):
            self.emoji = emoji
            emojiColor = color
        case nil: break
        }
    }

    func avatar() throws -> BabyAvatar? {
        switch (photo, emoji) {
        case (nil, nil) where emojiColor == nil: return nil
        case (nil, let emoji?) where !emoji.isEmpty: return .emoji(emoji, color: emojiColor)
        case (let photo?, nil) where emojiColor == nil:
            guard let jpeg = Data(base64Encoded: photo), !jpeg.isEmpty else { throw FamilyArchiveError.invalidAvatar(id) }
            return .photo(jpeg)
        default: throw FamilyArchiveError.invalidAvatar(id)
        }
    }
}
