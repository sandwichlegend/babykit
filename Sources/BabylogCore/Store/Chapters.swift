import Foundation

/// The kind of Entry that splits each day into Chapters on the Home Screen.
public enum ChapterAnchor: String, CaseIterable, Sendable, Identifiable {
    case sleep
    case feeds
    case pumping

    public var id: String { rawValue }

    public func anchors(_ entry: Entry) -> Bool {
        switch self {
        case .sleep: entry.kind == .sleep
        case .feeds: entry.kind == .breastfeed || entry.kind == .bottle
        case .pumping: entry.kind == .pumping
        }
    }

    /// From the older anchor to the start of the newer one. A Sleep counts from when it ended, so the gap is time awake.
    fileprivate func gap(from older: Entry, to newer: Entry) -> TimeInterval? {
        var from = older.startedAt
        if self == .sleep {
            guard case .sleep(let sleep) = older.payload, let end = sleep.end else { return nil }
            from = end
        }
        let gap = newer.startedAt.timeIntervalSince(from)
        return gap >= 0 ? gap : nil
    }
}

public enum Chapter: Hashable, Sendable, Identifiable {
    case anchor(Entry)
    /// What happened between two anchors, newest first and never empty. `after` is the older anchor, or nil for
    /// the day's first stretch. `gap` is set only when an anchor of the same day sits on both sides.
    case between(entries: [Entry], after: EntryID?, gap: TimeInterval?)

    public enum ID: Hashable, Sendable {
        case anchor(EntryID)
        /// A stretch is known by the anchor it follows, so it stays the same stretch while Entries come and go inside it.
        case stretch(after: EntryID?)
    }

    public var id: ID {
        switch self {
        case .anchor(let entry): .anchor(entry.id)
        case .between(_, let after, _): .stretch(after: after)
        }
    }
}

extension DayEntries {
    /// The day's Entries split at every anchor, newest first.
    public func chapters(anchoredBy anchor: ChapterAnchor) -> [Chapter] {
        var chapters: [Chapter] = []
        var between: [Entry] = []
        var newerAnchor: Entry?
        for entry in entries {
            guard anchor.anchors(entry) else {
                between.append(entry)
                continue
            }
            if !between.isEmpty {
                chapters.append(.between(entries: between, after: entry.id, gap: newerAnchor.flatMap { anchor.gap(from: entry, to: $0) }))
                between = []
            }
            chapters.append(.anchor(entry))
            newerAnchor = entry
        }
        if !between.isEmpty {
            chapters.append(.between(entries: between, after: nil, gap: nil))
        }
        return chapters
    }
}
