import Foundation

extension BabyLog {
    @discardableResult
    public func createCustomCategory(
        in familyID: FamilyID,
        name: String,
        mode: CustomCategoryMode,
        tracksNumber: Bool = false,
        unit: String? = nil,
        timerLimit: Duration? = nil,
        iconSymbol: String? = nil,
        colorName: String? = nil
    ) throws -> CustomCategory {
        try transaction {
            guard try family(familyID) != nil else { throw StoreError.notFound(.family, id: familyID.rawValue) }
            try requireParent(in: familyID)
            let category = CustomCategory(
                familyID: familyID,
                name: name,
                mode: mode,
                unit: unit,
                tracksNumber: tracksNumber,
                timerLimit: timerLimit,
                iconSymbol: iconSymbol,
                colorName: colorName
            ).normalized
            try insert(category, in: familyID)
            return category
        }
    }

    /// The Family's Custom categories, deleted ones left out, by name.
    public func customCategories(in familyID: FamilyID) throws -> [CustomCategory] {
        try values(of: CustomCategory.self, in: familyID)
            .filter { $0.deletedAt == nil }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// A Custom category, deleted or not, so Entries logged under a deleted one still show its name.
    public func customCategory(_ id: CustomCategoryID) throws -> CustomCategory? {
        try values(of: CustomCategory.self).first { $0.id == id }
    }

    @discardableResult
    public func updateCustomCategory(_ id: CustomCategoryID, _ change: (inout CustomCategory) throws -> Void) throws -> CustomCategory {
        guard let category = try customCategory(id) else { throw StoreError.notFound(.customCategory, id: id.rawValue) }
        try requireParent(in: category.familyID)
        return try update(RecordRef(familyID: category.familyID, type: .customCategory, id: id.rawValue)) {
            try change(&$0)
            $0 = $0.normalized
        }
    }

    /// Stops offering the category for new Entries. Entries already logged under it keep it.
    public func deleteCustomCategory(_ id: CustomCategoryID) throws {
        let deletedAt = now
        try updateCustomCategory(id) { $0.deletedAt = deletedAt }
    }

    /// Logs a Moment of a Custom category, with its number when the category tracks one. A timed category's Moment never runs.
    @discardableResult
    public func logCustomMoment(
        _ categoryID: CustomCategoryID,
        for babyID: BabyID,
        value: Double? = nil,
        at: Date? = nil,
        notes: String = ""
    ) throws -> Entry {
        guard let category = try customCategory(categoryID) else {
            throw StoreError.notFound(.customCategory, id: categoryID.rawValue)
        }
        let moment = CustomEntry(categoryID: categoryID, timing: .moment(at: at ?? now), value: category.tracksNumber ? value : nil)
        return try log(.custom(moment), for: babyID, notes: notes)
    }
}

extension CustomCategory {
    /// A new Entry of this category: a moment at `at`, or a Timed entry running from `at`.
    public func newEntry(at: Date, value: Double? = nil) -> CustomEntry {
        let timing: CustomTiming = switch mode {
        case .moment: .moment(at: at)
        case .timed: .timed(start: at, end: nil)
        }
        return CustomEntry(categoryID: id, timing: timing, value: tracksNumber ? value : nil)
    }

    var normalized: CustomCategory {
        var category = self
        let unit = unit?.trimmingCharacters(in: .whitespacesAndNewlines)
        category.unit = tracksNumber && unit?.isEmpty == false ? unit : nil
        if mode == .moment { category.timerLimit = nil }
        category.iconSymbol = iconSymbol.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        category.colorName = colorName.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        return category
    }
}
