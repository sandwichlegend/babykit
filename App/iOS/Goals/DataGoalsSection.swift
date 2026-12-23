import BabylogCore
import SwiftUI

/// Every Goal of the Baby's, including ones whose day-by-day schedule has finished, with a way in to add or find Archived ones.
struct DataGoalsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let baby: Baby

    var body: some View {
        let evaluations = model.read([]) { try model.store.goalEvaluations(for: baby.id, includeArchived: true) }
        let items = GoalDisplayItem.grouped(from: evaluations.filter { !$0.goal.isArchived })
        let archivedCount = GoalDisplayItem.grouped(from: evaluations.filter(\.goal.isArchived)).count
        let categories = model.read([]) { try model.store.customCategories(in: baby.familyID) }
        CardSection {
            if items.isEmpty {
                Text("Set daily targets or a newborn diaper chart.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            }
            ForEach(items) { item in
                Button { window.dataGoalDetail = item.destination } label: {
                    HStack(spacing: 8) {
                        GoalItemView(item: item, categories: categories, unitSystem: model.unitSystem)
                        DisclosureChevron()
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("data.goal.\(item.id)")
            }
            if archivedCount > 0 {
                Button { window.showsArchivedGoals = true } label: {
                    HStack {
                        Text("Archived Goals")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(archivedCount, format: .number)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                        DisclosureChevron()
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("data.goals.archived")
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text("Goals")
                    .coversPrint()
                Spacer()
                Button { window.goalEditor = .create(baby: baby) } label: {
                    Label("Add Goal", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
                .textCase(nil)
                .accessibilityIdentifier("data.goals.add")
                .coversPrint()
            }
        }
    }
}

private struct DisclosureChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}

/// Goals put away, to look back on, bring back, or delete for good.
struct ArchivedGoalsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let baby: Baby

    var body: some View {
        @Bindable var window = window
        let evaluations = model.read([]) { try model.store.goalEvaluations(for: baby.id, includeArchived: true) }
        let items = GoalDisplayItem.grouped(from: evaluations.filter(\.goal.isArchived))
        let categories = model.read([]) { try model.store.customCategories(in: baby.familyID) }
        List {
            OutfitRows {
                if items.isEmpty {
                    ContentUnavailableView("No Archived Goals", systemImage: "archivebox")
                }
                ForEach(items) { item in
                    Button { window.archivedGoalDetail = item.destination } label: {
                        HStack(spacing: 8) {
                            GoalItemView(item: item, categories: categories, unitSystem: model.unitSystem)
                            DisclosureChevron()
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("archivedGoals.goal.\(item.id)")
                }
            }
        }
        .outfitList(.data)
        .navigationTitle("Archived Goals")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $window.archivedGoalDetail) { destination in
            GoalDetailScreen(destination: destination, baby: baby)
        }
    }
}

extension View {
    @MainActor @ViewBuilder
    func goalDestinations(for baby: Baby, in window: WindowState?) -> some View {
        if let window {
            @Bindable var window = window
            navigationDestination(item: $window.dataGoalDetail) { destination in
                GoalDetailScreen(destination: destination, baby: baby)
            }
            .navigationDestination(isPresented: $window.showsArchivedGoals) {
                ArchivedGoalsScreen(baby: baby)
            }
        } else {
            self
        }
    }
}
