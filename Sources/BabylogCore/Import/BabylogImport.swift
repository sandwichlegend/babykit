import CryptoKit
import Foundation

/// Where an Export's Baby lands: one of the Family's Babies, or a new Baby made from the Export's profile.
public enum BabyImportTarget: Hashable, Sendable {
    case existing(BabyID)
    case newBaby
}

public struct BabylogImportSummary: Hashable, Sendable {
    public struct KindCount: Hashable, Sendable, Identifiable {
        public var kind: EntryKind
        public var imported: Int
        /// Entries the Family already has, by ID or by identical contents.
        public var alreadyImported: Int

        public var id: EntryKind { kind }
    }

    /// Kinds the Export has live Entries of, in `EntryKind` order.
    public var kinds: [KindCount]
    public var createdBabies: [String]
    public var createdCategories: [String]
    public var createdMedications: [String]
    public var addedDefaultDoses: Int = 0
    public var addedGoals: Int = 0
    /// Entries in the Export's Trash, brought over only into an empty Family.
    public var trashedImported: Int
    /// The Family was empty, so it takes the Export's name and settings.
    public var restoredFamilySettings: Bool

    public var imported: Int { kinds.map(\.imported).reduce(0, +) }
    public var alreadyImported: Int { kinds.map(\.alreadyImported).reduce(0, +) }

    public var hasChanges: Bool {
        imported > 0 || !createdBabies.isEmpty || !createdCategories.isEmpty || !createdMedications.isEmpty
            || addedDefaultDoses > 0 || addedGoals > 0 || trashedImported > 0 || restoredFamilySettings
    }
}

/// What importing a babylog Export would add, worked out without writing anything.
public struct BabylogImportPlan: Sendable {
    public struct PlannedBaby: Hashable, Sendable, Identifiable {
        public let archived: FamilyArchive.Baby
        public let target: BabyImportTarget
        public let resolvedID: BabyID

        public var id: String { archived.id }
    }

    public let familyID: FamilyID
    public let babies: [PlannedBaby]
    public let summary: BabylogImportSummary
    let archive: FamilyArchive
    let explicitTargets: [String: BabyImportTarget]?
    /// The Export's Family, set only when the Family imported into is empty.
    let restoredFamily: FamilyArchive.Family?
    let members: [Member]
    let newBabies: [Baby]
    let newCategories: [CustomCategory]
    let newMedications: [Medication]
    let defaultDoses: [DefaultDose]
    let newGoals: [Goal]
    let additions: [Entry]
    let trashedAdditions: [Entry]
    let babyNames: [BabyID: String]
    let categoryNames: [CustomCategoryID: String]
    let medicationNames: [MedicationID: String]

    /// The live Entries this plan adds of one kind, in the Export's order.
    public func entries(of kind: EntryKind) -> [Entry] {
        additions.filter { $0.kind == kind }
    }

    public func categoryName(_ id: CustomCategoryID) -> String? {
        categoryNames[id]
    }

    public func medicationName(_ id: MedicationID) -> String? {
        medicationNames[id]
    }

    public func babyName(_ id: BabyID) -> String? {
        babyNames[id]
    }
}

extension BabyLog {
    /// Pairs each of the Export's Babies with the Family's Baby of the same ID, or else of the same name, sex, and birth date.
    /// A Baby with no match gets a new Baby.
    public func defaultBabyTargets(for archive: FamilyArchive, in familyID: FamilyID) throws -> [String: BabyImportTarget] {
        guard try family(familyID) != nil else { throw StoreError.notFound(.family, id: familyID.rawValue) }
        try requireParent(in: familyID)
        let key = familyID.rawValue
        let familyEntries = try entries(matching: #Predicate { $0.familyID == key })
        return defaultTargets(
            for: archive,
            existing: try babies(in: familyID),
            existingEntries: familyEntries,
            familyID: familyID
        )
    }

    /// Works out what importing an Export into a Family would add. Nothing is written.
    /// An Entry the Family already has, in its log or its Trash, is left out, so the same Export twice adds nothing.
    /// Into an empty Family the Export is restored whole: its name, settings, Members, and Trash come too.
    public func planBabylogImport(
        _ archive: FamilyArchive,
        into familyID: FamilyID,
        targets: [String: BabyImportTarget]? = nil
    ) throws -> BabylogImportPlan {
        guard try family(familyID) != nil else { throw StoreError.notFound(.family, id: familyID.rawValue) }
        try requireParent(in: familyID)
        let avatars = try archive.validatedAvatars()

        let key = familyID.rawValue
        let existingBabies = try babies(in: familyID)
        let existingCategories = try values(of: CustomCategory.self, in: familyID)
        let existingMedications = try medications(in: familyID, includeArchived: true)
        let existingGoals = try goals(in: familyID, includeArchived: true)
        let familyEntries = try entries(matching: #Predicate { $0.familyID == key })
        let isEmptyFamily = existingBabies.isEmpty && existingCategories.isEmpty && existingMedications.isEmpty && existingGoals.isEmpty && familyEntries.isEmpty
        func expectedID(kind: String, scope: String = "", sourceID: String) -> String {
            Self.importedID(kind: kind, familyID: familyID, scope: scope, sourceFamilyID: archive.family.id, sourceID: sourceID)
        }

        var chosen = defaultTargets(
            for: archive,
            existing: existingBabies,
            existingEntries: familyEntries,
            familyID: familyID
        )
        chosen.merge(targets ?? [:]) { _, picked in picked }
        let existingBabyIDs = Set(existingBabies.map(\.id))
        var babyNames = Dictionary(existingBabies.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var babyIDs: [String: BabyID] = [:]
        var planned: [BabylogImportPlan.PlannedBaby] = []
        var newBabies: [Baby] = []
        for archived in archive.babies where babyIDs[archived.id] == nil {
            let target = chosen[archived.id] ?? .newBaby
            let id: BabyID
            switch target {
            case .existing(let babyID):
                guard existingBabyIDs.contains(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
                id = babyID
            case .newBaby:
                let derivedID = BabyID(rawValue: expectedID(kind: "baby", sourceID: archived.id))
                id = !existingBabyIDs.contains(derivedID) ? derivedID : BabyID()
                newBabies.append(Baby(
                    id: id,
                    familyID: familyID,
                    name: archived.name,
                    birthDate: archived.birthDate,
                    sex: archived.sex,
                    dueDate: archived.dueDate,
                    avatar: avatars[archived.id] ?? nil,
                    birthTime: archived.birthTime
                ))
                babyNames[id] = archived.name
            }
            babyIDs[archived.id] = id
            planned.append(.init(archived: archived, target: target, resolvedID: id))
        }

        var usedArchivedCategoryIDs = Set(archive.entries.compactMap { entry -> String? in
            guard entry.deletedAt == nil || isEmptyFamily, case .custom(let custom) = entry.payload else { return nil }
            return custom.categoryID.rawValue
        })
        for goal in archive.goals where goal.archivedAt == nil || isEmptyFamily {
            if case .custom(let id) = goal.subject { usedArchivedCategoryIDs.insert(id.rawValue) }
        }
        let existingLiveCategories = existingCategories.filter { $0.deletedAt == nil }
        let existingDeletedCategories = existingCategories.filter { $0.deletedAt != nil }
        let (categories, unmatchedCategories) = Self.resolveCategories(
            archive.customCategories,
            usedIDs: usedArchivedCategoryIDs,
            existing: existingCategories,
            live: existingLiveCategories,
            deleted: existingDeletedCategories,
            familyID: familyID,
            sourceFamilyID: archive.family.id,
            isEmptyFamily: isEmptyFamily
        )

        let usedArchivedMedicationIDs = Set(archive.entries.compactMap { entry -> String? in
            guard entry.deletedAt == nil || isEmptyFamily, case .dose(let dose) = entry.payload else { return nil }
            return dose.medicationID.rawValue
        })
        let (medications, unmatchedMedications) = Self.resolveMedications(
            archive.medications,
            usedIDs: usedArchivedMedicationIDs,
            existing: existingMedications,
            familyID: familyID,
            sourceFamilyID: archive.family.id,
            isEmptyFamily: isEmptyFamily
        )

        var usedEntryIDs = Set(familyEntries.map(\.id.rawValue))
        func expectedEntryID(for archived: FamilyArchive.Entry) -> String {
            expectedID(kind: "entry", scope: babyIDs[archived.babyID]!.rawValue, sourceID: archived.id)
        }
        func mapped(_ archived: FamilyArchive.Entry) -> (entry: Entry, expectedID: String) {
            var payload = archived.payload
            var notes = archived.notes
            switch payload {
            case .custom(var custom):
                let (category, archivedUnit) = categories[custom.categoryID.rawValue]!
                custom.categoryID = category.id
                // A number stays with the unit it was logged in, so it moves to the notes rather than change meaning.
                if let value = custom.value {
                    let targetUnit = Self.normalizedUnit(category.unit)
                    let sameUnit = archivedUnit?.lowercased() == targetUnit?.lowercased()
                    if !category.tracksNumber || !sameUnit {
                        let formatted = Self.formattedAmount(value)
                        notes = joinedNotes(archivedUnit.map { "\(formatted) \($0)" } ?? formatted, notes)
                        custom.value = nil
                    }
                }
                payload = .custom(custom)
            case .dose(var dose):
                let (medication, archivedUnit) = medications[dose.medicationID.rawValue]!
                dose.medicationID = medication.id
                // A number stays with the unit it was logged in, so it moves to the notes rather than change meaning.
                if medication.unit != archivedUnit, let amount = dose.amount {
                    notes = joinedNotes("\(Self.formattedAmount(amount)) \(archivedUnit.spreadsheetName)", notes)
                    dose.amount = nil
                }
                payload = .dose(dose)
            default:
                break
            }
            let expected = expectedEntryID(for: archived)
            let entryID = EntryID(rawValue: usedEntryIDs.insert(expected).inserted ? expected : UUID().uuidString)
            let entry = Entry(
                id: entryID,
                babyID: babyIDs[archived.babyID]!,
                payload: payload,
                notes: notes,
                loggedBy: MemberID(rawValue: archived.loggedBy),
                lastEditedBy: MemberID(rawValue: archived.lastEditedBy),
                isImported: archived.isImported,
                deletedAt: archived.deletedAt,
                createdAt: archived.createdAt
            )
            return (entry, expected)
        }

        let fingerprinter = EntryFingerprint.Encoder()
        var expectedEntryIDsByBaby: [BabyID: Set<String>] = [:]
        for archived in archive.entries where archived.deletedAt == nil {
            let babyID = babyIDs[archived.babyID]!
            expectedEntryIDsByBaby[babyID, default: []].insert(expectedEntryID(for: archived))
        }
        let targetedBabies = Set(planned.compactMap { baby -> BabyID? in
            if case .existing(let id) = baby.target { return id }
            return nil
        })
        var histories: [BabyID: BabyHistory] = [:]
        for entry in familyEntries where targetedBabies.contains(entry.babyID) {
            var history = histories[entry.babyID] ?? BabyHistory()
            history.ids.insert(entry.id.rawValue)
            if !(expectedEntryIDsByBaby[entry.babyID]?.contains(entry.id.rawValue) ?? false) {
                history.fingerprints[try fingerprinter.fingerprint(entry), default: 0] += 1
            }
            histories[entry.babyID] = history
        }

        var counts: [EntryKind: BabylogImportSummary.KindCount] = [:]
        var additions: [Entry] = []
        var trashedAdditions: [Entry] = []
        for archived in archive.entries {
            guard archived.deletedAt == nil else {
                if isEmptyFamily { trashedAdditions.append(mapped(archived).entry) }
                continue
            }
            let (entry, expected) = mapped(archived)
            var count = counts[entry.kind] ?? .init(kind: entry.kind, imported: 0, alreadyImported: 0)
            defer { counts[entry.kind] = count }
            if histories[entry.babyID]?.ids.contains(expected) == true {
                count.alreadyImported += 1
                continue
            }
            let fingerprint = try fingerprinter.fingerprint(entry)
            if let remaining = histories[entry.babyID]?.fingerprints[fingerprint], remaining > 0 {
                histories[entry.babyID]?.fingerprints[fingerprint] = remaining - 1
                count.alreadyImported += 1
                continue
            }
            additions.append(entry)
            count.imported += 1
        }

        var usedGoalIDs = Set(existingGoals.map(\.id.rawValue))
        var newGoals: [Goal] = []
        for archived in archive.goals {
            guard isEmptyFamily || archived.archivedAt == nil else { continue }
            guard let babyID = babyIDs[archived.babyID] else { throw FamilyArchiveError.unknownBaby(archived.babyID) }
            var subject = archived.subject
            if case .custom(let id) = subject {
                guard let (category, _) = categories[id.rawValue] else { throw FamilyArchiveError.unknownCustomCategory(id.rawValue) }
                subject = .custom(category.id)
            }
            let expected = expectedID(kind: "goal", scope: babyID.rawValue, sourceID: archived.id)
            guard usedGoalIDs.insert(expected).inserted else { continue }
            var preset = archived.preset
            if let tag = preset {
                preset?.groupID = expectedID(kind: "goalGroup", scope: babyID.rawValue, sourceID: tag.groupID)
            }
            newGoals.append(Goal(
                id: GoalID(rawValue: expected),
                familyID: familyID,
                babyID: babyID,
                name: archived.name,
                subject: subject,
                metric: archived.metric,
                schedule: archived.schedule,
                preset: preset,
                createdAt: archived.createdAt,
                archivedAt: archived.archivedAt
            ))
        }

        let imported = additions + trashedAdditions
        var usedCategories = Set(imported.compactMap { entry -> CustomCategoryID? in
            if case .custom(let custom) = entry.payload { return custom.categoryID }
            return nil
        })
        for goal in newGoals {
            if case .custom(let id) = goal.subject { usedCategories.insert(id) }
        }
        let usedMedications = Set(imported.compactMap { entry -> MedicationID? in
            if case .dose(let dose) = entry.payload { return dose.medicationID }
            return nil
        })
        let newCategories = unmatchedCategories.filter { isEmptyFamily || $0.deletedAt == nil || usedCategories.contains($0.id) }
        let newMedications = unmatchedMedications.filter { isEmptyFamily || !$0.isArchived || usedMedications.contains($0.id) }

        let presentMedications = Set(existingMedications.map(\.id) + newMedications.map(\.id))
        var presentDefaultDoses = Set(try values(of: DefaultDose.self, in: familyID).map { DefaultDose.recordID(of: $0.medicationID, for: $0.babyID) })
        var defaultDoses: [DefaultDose] = []
        for archived in archive.medications {
            guard isEmptyFamily || archived.archivedAt == nil || usedArchivedMedicationIDs.contains(archived.id) else { continue }
            let (medication, archivedUnit) = medications[archived.id]!
            guard medication.unit == archivedUnit, presentMedications.contains(medication.id) else { continue }
            for dose in archived.defaultDoses {
                let babyID = babyIDs[dose.babyID]!
                guard presentDefaultDoses.insert(DefaultDose.recordID(of: medication.id, for: babyID)).inserted else { continue }
                defaultDoses.append(DefaultDose(medicationID: medication.id, babyID: babyID, amount: dose.amount))
            }
        }

        let presentMembers = Set(try members(in: familyID).map(\.id.rawValue))
        let creditedMembers = Set(additions.flatMap { [$0.loggedBy.rawValue, $0.lastEditedBy.rawValue] })
        let members = archive.members
            .filter { !presentMembers.contains($0.id) && (isEmptyFamily || creditedMembers.contains($0.id)) }
            .map { Member(id: MemberID(rawValue: $0.id), familyID: familyID, displayName: $0.displayName, role: $0.role ?? .parent) }

        let allCategories = existingCategories + newCategories
        let allMedications = existingMedications + newMedications
        return BabylogImportPlan(
            familyID: familyID,
            babies: planned,
            summary: BabylogImportSummary(
                kinds: EntryKind.allCases.compactMap { counts[$0] },
                createdBabies: newBabies.map(\.name),
                createdCategories: newCategories.map(\.name),
                createdMedications: newMedications.map(\.name),
                addedDefaultDoses: defaultDoses.count,
                addedGoals: newGoals.count,
                trashedImported: trashedAdditions.count,
                restoredFamilySettings: isEmptyFamily
            ),
            archive: archive,
            explicitTargets: targets,
            restoredFamily: isEmptyFamily ? archive.family : nil,
            members: members,
            newBabies: newBabies,
            newCategories: newCategories,
            newMedications: newMedications,
            defaultDoses: defaultDoses,
            newGoals: newGoals,
            additions: additions,
            trashedAdditions: trashedAdditions,
            babyNames: babyNames,
            categoryNames: Dictionary(allCategories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }),
            medicationNames: Dictionary(allMedications.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        )
    }

    /// Adds what the plan found, all at once. Re-plans inside the transaction so records that arrived after previewing are never duplicated or overwritten.
    @discardableResult
    public func importBabylog(_ plan: BabylogImportPlan) throws -> BabylogImportSummary {
        try transaction {
            let livePlan = try planBabylogImport(plan.archive, into: plan.familyID, targets: plan.explicitTargets)
            if let family = livePlan.restoredFamily {
                try updateFamily(livePlan.familyID) {
                    $0.name = family.name
                    $0.settings = family.settings.domain
                }
            }
            // A Member already in the Family keeps their role, so importing can't promote or demote anyone.
            for member in livePlan.members {
                guard try record(for: RecordRef(familyID: livePlan.familyID, type: .member, id: member.id.rawValue)) == nil else { continue }
                try insert(member, in: livePlan.familyID)
            }
            for baby in livePlan.newBabies { try insert(baby, in: livePlan.familyID) }
            for category in livePlan.newCategories { try insert(category, in: livePlan.familyID) }
            for medication in livePlan.newMedications { try insert(medication, in: livePlan.familyID) }
            for dose in livePlan.defaultDoses { try insert(dose, in: livePlan.familyID) }
            for goal in livePlan.newGoals { try insert(goal, in: livePlan.familyID) }
            for entry in livePlan.additions + livePlan.trashedAdditions { try insert(entry, in: livePlan.familyID) }
            return livePlan.summary
        }
    }

    /// Plans and confirms an Import of a babylog Export in one step.
    @discardableResult
    public func importBabylog(
        _ archive: FamilyArchive,
        into familyID: FamilyID,
        targets: [String: BabyImportTarget]? = nil
    ) throws -> BabylogImportSummary {
        try importBabylog(try planBabylogImport(archive, into: familyID, targets: targets))
    }

    private static func formattedAmount(_ amount: Double) -> String {
        amount.formatted(.number.precision(.fractionLength(0...6)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    private static func normalizedUnit(_ unit: String?) -> String? {
        let trimmed = unit?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private static func wholeSecond(_ date: Date?) -> Int64? {
        date.map { Int64(floor($0.timeIntervalSince1970)) }
    }

    // Entries are looked up by ID across Families, so an Export from another Family derives a deterministic
    // RFC 4122 UUID scoped to the target Family, keeping IDs disjoint while recognizing re-imports even after edits.
    nonisolated fileprivate static func importedID(kind: String, familyID: FamilyID, scope: String = "", sourceFamilyID: String, sourceID: String) -> String {
        if sourceFamilyID == familyID.rawValue { return sourceID }
        var hasher = SHA256()
        for part in ["babylog.import.v1", kind, familyID.rawValue, scope, sourceFamilyID, sourceID] {
            let utf8 = Array(part.utf8)
            var count = UInt64(utf8.count).littleEndian
            withUnsafeBytes(of: &count) { hasher.update(bufferPointer: $0) }
            hasher.update(data: utf8)
        }
        var bytes = Array(hasher.finalize().prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        )).uuidString
    }

    private static func resolveCategories(
        _ archivedCategories: [FamilyArchive.CustomCategory],
        usedIDs: Set<String>,
        existing: [CustomCategory],
        live: [CustomCategory],
        deleted: [CustomCategory],
        familyID: FamilyID,
        sourceFamilyID: String,
        isEmptyFamily: Bool
    ) -> ([String: (category: CustomCategory, archivedUnit: String?)], [CustomCategory]) {
        var resolved: [String: (category: CustomCategory, archivedUnit: String?)] = [:]
        var claimed: Set<CustomCategoryID> = []
        let activeDeleted = archivedCategories.filter { $0.deletedAt != nil && (isEmptyFamily || usedIDs.contains($0.id)) }
        let archivedLive = archivedCategories.filter { $0.deletedAt == nil }

        func unit(of archived: FamilyArchive.CustomCategory) -> String? {
            archived.tracksNumber ? normalizedUnit(archived.unit) : nil
        }

        func expectedID(for archived: FamilyArchive.CustomCategory) -> String {
            importedID(kind: "category", familyID: familyID, sourceFamilyID: sourceFamilyID, sourceID: archived.id)
        }

        for archived in archivedCategories {
            let expected = expectedID(for: archived)
            if let match = existing.first(where: { $0.id.rawValue == expected }) {
                resolved[archived.id] = (match, unit(of: archived))
                claimed.insert(match.id)
            }
        }

        // Exact attributes match before name-only fallback so two same-named categories never steal each other's match.
        for archived in archivedLive where resolved[archived.id] == nil {
            let key = CategoryName(name: archived.name, mode: archived.mode)
            let archivedUnit = unit(of: archived)
            if let match = live.first(where: {
                !claimed.contains($0.id) && CategoryName(name: $0.name, mode: $0.mode) == key
                    && $0.tracksNumber == archived.tracksNumber
                    && normalizedUnit($0.unit)?.lowercased() == archivedUnit?.lowercased()
            }) {
                resolved[archived.id] = (match, archivedUnit)
                claimed.insert(match.id)
            }
        }
        for archived in archivedLive where resolved[archived.id] == nil {
            let key = CategoryName(name: archived.name, mode: archived.mode)
            let match = live.first { !claimed.contains($0.id) && CategoryName(name: $0.name, mode: $0.mode) == key }
                ?? live.first { CategoryName(name: $0.name, mode: $0.mode) == key }
            if let match {
                resolved[archived.id] = (match, unit(of: archived))
                claimed.insert(match.id)
            }
        }

        for archived in activeDeleted where resolved[archived.id] == nil {
            let key = CategoryName(name: archived.name, mode: archived.mode)
            let deletedSecond = wholeSecond(archived.deletedAt)
            let archivedUnit = unit(of: archived)
            if let match = deleted.first(where: {
                !claimed.contains($0.id) && CategoryName(name: $0.name, mode: $0.mode) == key
                    && wholeSecond($0.deletedAt) == deletedSecond
                    && $0.tracksNumber == archived.tracksNumber
                    && normalizedUnit($0.unit)?.lowercased() == archivedUnit?.lowercased()
            }) {
                resolved[archived.id] = (match, archivedUnit)
                claimed.insert(match.id)
            }
        }
        for archived in activeDeleted where resolved[archived.id] == nil {
            let key = CategoryName(name: archived.name, mode: archived.mode)
            let deletedSecond = wholeSecond(archived.deletedAt)
            if let match = deleted.first(where: {
                !claimed.contains($0.id) && CategoryName(name: $0.name, mode: $0.mode) == key
                    && wholeSecond($0.deletedAt) == deletedSecond
            }) {
                resolved[archived.id] = (match, unit(of: archived))
                claimed.insert(match.id)
            }
        }
        for archived in activeDeleted where resolved[archived.id] == nil {
            let key = CategoryName(name: archived.name, mode: archived.mode)
            if let match = deleted.first(where: { !claimed.contains($0.id) && CategoryName(name: $0.name, mode: $0.mode) == key }) {
                resolved[archived.id] = (match, unit(of: archived))
                claimed.insert(match.id)
            }
        }

        var usedIDs = Set(existing.map(\.id.rawValue))
        var unmatched: [CustomCategory] = []
        for archived in archivedCategories where resolved[archived.id] == nil {
            let candidate = expectedID(for: archived)
            let category = CustomCategory(
                id: CustomCategoryID(rawValue: usedIDs.insert(candidate).inserted ? candidate : UUID().uuidString),
                familyID: familyID,
                name: archived.name,
                mode: archived.mode,
                unit: archived.unit,
                tracksNumber: archived.tracksNumber,
                timerLimit: archived.timerLimit.map { .seconds($0) },
                iconSymbol: archived.iconSymbol,
                colorName: archived.colorName,
                deletedAt: archived.deletedAt
            ).normalized
            resolved[archived.id] = (category, unit(of: archived))
            unmatched.append(category)
        }
        return (resolved, unmatched)
    }

    private static func resolveMedications(
        _ archivedMedications: [FamilyArchive.Medication],
        usedIDs: Set<String>,
        existing: [Medication],
        familyID: FamilyID,
        sourceFamilyID: String,
        isEmptyFamily: Bool
    ) -> ([String: (medication: Medication, archivedUnit: MedicationUnit)], [Medication]) {
        func key(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        func expectedID(for archived: FamilyArchive.Medication) -> String {
            importedID(kind: "medication", familyID: familyID, sourceFamilyID: sourceFamilyID, sourceID: archived.id)
        }
        var resolved: [String: (medication: Medication, archivedUnit: MedicationUnit)] = [:]
        var claimed: Set<MedicationID> = []
        let matchable = archivedMedications.filter { isEmptyFamily || $0.archivedAt == nil || usedIDs.contains($0.id) }

        for archived in matchable {
            let expected = expectedID(for: archived)
            if let match = existing.first(where: { $0.id.rawValue == expected }) {
                resolved[archived.id] = (match, archived.unit)
                claimed.insert(match.id)
            }
        }
        for archived in matchable where resolved[archived.id] == nil {
            let name = key(archived.name)
            let archivedSecond = wholeSecond(archived.archivedAt)
            if let match = existing.first(where: {
                !claimed.contains($0.id) && key($0.name) == name && $0.unit == archived.unit
                    && wholeSecond($0.archivedAt) == archivedSecond
            }) {
                resolved[archived.id] = (match, archived.unit)
                claimed.insert(match.id)
            }
        }
        for archived in matchable where resolved[archived.id] == nil {
            let name = key(archived.name)
            if let match = existing.first(where: { !claimed.contains($0.id) && key($0.name) == name && $0.unit == archived.unit }) {
                resolved[archived.id] = (match, archived.unit)
                claimed.insert(match.id)
            }
        }
        for archived in matchable where resolved[archived.id] == nil {
            let name = key(archived.name)
            let match = existing.first { !claimed.contains($0.id) && key($0.name) == name }
                ?? existing.first { key($0.name) == name }
            if let match {
                resolved[archived.id] = (match, archived.unit)
                claimed.insert(match.id)
            }
        }

        var usedMedicationIDs = Set(existing.map(\.id.rawValue))
        var unmatched: [Medication] = []
        for archived in archivedMedications where resolved[archived.id] == nil {
            let candidate = expectedID(for: archived)
            let medication = Medication(
                id: MedicationID(rawValue: usedMedicationIDs.insert(candidate).inserted ? candidate : UUID().uuidString),
                familyID: familyID,
                name: archived.name,
                unit: archived.unit,
                symbol: archived.symbol,
                archivedAt: archived.archivedAt
            ).normalized
            resolved[archived.id] = (medication, archived.unit)
            unmatched.append(medication)
        }
        return (resolved, unmatched)
    }
}

private func defaultTargets(
    for archive: FamilyArchive,
    existing: [Baby],
    existingEntries: [Entry],
    familyID: FamilyID
) -> [String: BabyImportTarget] {
    var targets: [String: BabyImportTarget] = [:]
    var claimed: Set<BabyID> = []
    for baby in archive.babies {
        let expected = BabyLog.importedID(kind: "baby", familyID: familyID, sourceFamilyID: archive.family.id, sourceID: baby.id)
        guard let match = existing.first(where: { $0.id.rawValue == expected && !claimed.contains($0.id) }) else { continue }
        targets[baby.id] = .existing(match.id)
        claimed.insert(match.id)
    }
    var entryIDsByBaby: [BabyID: Set<String>] = [:]
    for entry in existingEntries {
        entryIDsByBaby[entry.babyID, default: []].insert(entry.id.rawValue)
    }
    let archivedEntryIDsByBaby = Dictionary(grouping: archive.entries, by: \.babyID).mapValues { $0.map(\.id) }
    // A pre-existing Baby keeps its own ID after a merge; recognizing derived Entry IDs it received keeps it matched if renamed.
    for baby in archive.babies where targets[baby.id] == nil {
        guard let archivedEntryIDs = archivedEntryIDsByBaby[baby.id], !archivedEntryIDs.isEmpty else { continue }
        let match = existing.first { candidate in
            guard let existingIDs = entryIDsByBaby[candidate.id] else { return false }
            return archivedEntryIDs.contains { sourceID in
                existingIDs.contains(BabyLog.importedID(
                    kind: "entry",
                    familyID: familyID,
                    scope: candidate.id.rawValue,
                    sourceFamilyID: archive.family.id,
                    sourceID: sourceID
                ))
            }
        }
        if let match {
            targets[baby.id] = .existing(match.id)
            claimed.insert(match.id)
        }
    }
    func sameName(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(b.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }
    for baby in archive.babies where targets[baby.id] == nil {
        let match = existing.first {
            !claimed.contains($0.id) && sameName($0.name, baby.name) && $0.sex == baby.sex
                && abs($0.birthDate.timeIntervalSince(baby.birthDate)) < 86_400
        }
        if let match {
            targets[baby.id] = .existing(match.id)
            claimed.insert(match.id)
        } else {
            targets[baby.id] = .newBaby
        }
    }
    return targets
}

extension FamilyArchive {
    fileprivate func validatedAvatars() throws -> [String: BabyAvatar?] {
        var avatars: [String: BabyAvatar?] = [:]
        for baby in babies { avatars[baby.id] = try baby.avatar() }
        let babyIDs = Set(babies.map(\.id))
        let medicationIDs = Set(medications.map(\.id))
        let categoryIDs = Set(customCategories.map(\.id))
        for dose in medications.flatMap(\.defaultDoses) where !babyIDs.contains(dose.babyID) {
            throw FamilyArchiveError.unknownBaby(dose.babyID)
        }
        for entry in entries {
            guard babyIDs.contains(entry.babyID) else { throw FamilyArchiveError.unknownBaby(entry.babyID) }
            switch entry.payload {
            case .custom(let custom) where !categoryIDs.contains(custom.categoryID.rawValue):
                throw FamilyArchiveError.unknownCustomCategory(custom.categoryID.rawValue)
            case .dose(let dose) where !medicationIDs.contains(dose.medicationID.rawValue):
                throw FamilyArchiveError.unknownMedication(dose.medicationID.rawValue)
            default:
                break
            }
        }
        return avatars
    }
}

/// The Entries a Baby already has, in the log or the Trash.
private struct BabyHistory {
    var ids: Set<String> = []
    /// Entries not matched by ID, counted so two identical Entries in the file match two here, not one.
    var fingerprints: [EntryFingerprint: Int] = [:]
}

/// An Entry's contents and notes, with every time to the whole second so Export round-trips match identically.
private struct EntryFingerprint: Hashable {
    let contents: Data

    struct Encoder {
        private let json: JSONEncoder = {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            // ISO8601FormatStyle truncates fractional seconds inside [0, 1) and can drift by 1 ms on double
            // round-trips, whereas whole seconds are exact integers in Double and stay invariant.
            encoder.dateEncodingStrategy = .custom { date, encoder in
                var container = encoder.singleValueContainer()
                try container.encode(Int64(floor(date.timeIntervalSince1970)))
            }
            return encoder
        }()

        func fingerprint(_ entry: Entry) throws -> EntryFingerprint {
            EntryFingerprint(contents: try json.encode(FamilyArchive.Entry(
                id: "",
                babyID: "",
                payload: entry.payload,
                notes: entry.notes,
                loggedBy: "",
                lastEditedBy: "",
                isImported: false,
                createdAt: .distantPast,
                deletedAt: nil
            )))
        }
    }
}
