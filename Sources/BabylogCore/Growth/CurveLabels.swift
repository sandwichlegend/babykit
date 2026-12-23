import Foundation

/// Labels beside the ends of a growth chart's curves, kept apart where the curves run close together.
public enum CurveLabels {
    /// A position for each of `ends`, in the same order, at least `spacing` apart and inside `bounds`. Labels that
    /// would crowd are centered as a group on their curves' ends. When `bounds` can't fit them all at `spacing`, they
    /// share it evenly.
    public static func positions(for ends: [Double], spacing: Double, within bounds: ClosedRange<Double>) -> [Double] {
        guard ends.count > 1 else { return ends.map { min(max($0, bounds.lowerBound), bounds.upperBound) } }
        let spacing = min(spacing, (bounds.upperBound - bounds.lowerBound) / Double(ends.count - 1))
        let order = ends.indices.sorted { ends[$0] < ends[$1] }

        typealias Group = (firstRank: Int, offsets: [Double])
        func first(_ group: Group) -> Double {
            let mean = group.offsets.reduce(0, +) / Double(group.offsets.count) + Double(group.firstRank) * spacing
            return min(max(mean, bounds.lowerBound), bounds.upperBound - Double(group.offsets.count - 1) * spacing)
        }
        var groups: [Group] = []
        for (rank, index) in order.enumerated() {
            groups.append((rank, [ends[index] - Double(rank) * spacing]))
            while groups.count > 1, let last = groups.last, let previous = groups.dropLast().last,
                first(last) < first(previous) + Double(previous.offsets.count) * spacing
            {
                groups.removeLast()
                groups[groups.count - 1].offsets += last.offsets
            }
        }

        var positions = ends
        for group in groups {
            for step in group.offsets.indices {
                positions[order[group.firstRank + step]] = first(group) + Double(step) * spacing
            }
        }
        return positions
    }
}
