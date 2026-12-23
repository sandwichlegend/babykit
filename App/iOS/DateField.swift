import SwiftUI
import UIKit

struct DateField: View {
    private let title: LocalizedStringResource
    @Binding private var selection: Date
    private let minimum: Date?
    private let maximum: Date?
    private let mode: UIDatePicker.Mode
    @State private var isPicking = false

    init(_ title: LocalizedStringResource, selection: Binding<Date>, displayedComponents: DatePickerComponents = [.date, .hourAndMinute]) {
        self.init(title, selection: selection, minimum: nil, maximum: nil, displayedComponents: displayedComponents)
    }

    init(_ title: LocalizedStringResource, selection: Binding<Date>, in range: ClosedRange<Date>, displayedComponents: DatePickerComponents = [.date, .hourAndMinute]) {
        self.init(title, selection: selection, minimum: range.lowerBound, maximum: range.upperBound, displayedComponents: displayedComponents)
    }

    init(_ title: LocalizedStringResource, selection: Binding<Date>, in range: PartialRangeThrough<Date>, displayedComponents: DatePickerComponents = [.date, .hourAndMinute]) {
        self.init(title, selection: selection, minimum: nil, maximum: range.upperBound, displayedComponents: displayedComponents)
    }

    private init(_ title: LocalizedStringResource, selection: Binding<Date>, minimum: Date?, maximum: Date?, displayedComponents: DatePickerComponents) {
        self.title = title
        _selection = selection
        self.minimum = minimum
        self.maximum = maximum
        mode = switch displayedComponents {
        case .date: .date
        case .hourAndMinute: .time
        default: .dateAndTime
        }
    }

    var body: some View {
        LabeledContent {
            CompactDatePicker(title: String(localized: title), selection: $selection, isPicking: $isPicking, minimum: minimum, maximum: maximum, mode: mode)
        } label: {
            Text(title)
        }
        .preference(key: DatePickerOpenKey.self, value: isPicking)
    }
}

/// Whether any `DateField` below has its calendar or time wheels open. The tap that closes them also reaches
/// whatever lies under it, so a screen turns off taps beneath while this is true.
struct DatePickerOpenKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

private struct CompactDatePicker: UIViewRepresentable {
    let title: String
    @Binding var selection: Date
    @Binding var isPicking: Bool
    let minimum: Date?
    let maximum: Date?
    let mode: UIDatePicker.Mode

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.preferredDatePickerStyle = .compact
        picker.contentHorizontalAlignment = .trailing
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        picker.addTarget(context.coordinator, action: #selector(Coordinator.opened), for: .editingDidBegin)
        picker.addTarget(context.coordinator, action: #selector(Coordinator.closed), for: .editingDidEnd)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.selection = $selection
        context.coordinator.isPicking = $isPicking
        picker.accessibilityLabel = title
        picker.datePickerMode = mode
        picker.locale = context.environment.locale
        picker.calendar = context.environment.calendar
        picker.timeZone = context.environment.timeZone
        picker.minimumDate = minimum
        picker.maximumDate = maximum
        picker.isEnabled = context.environment.isEnabled
        if picker.date != selection { picker.date = selection }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView picker: UIDatePicker, context: Context) -> CGSize? {
        let fitting = picker.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        return CGSize(width: min(fitting.width, proposal.width ?? fitting.width), height: fitting.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection, isPicking: $isPicking) }

    final class Coordinator: NSObject {
        var selection: Binding<Date>
        var isPicking: Binding<Bool>

        init(selection: Binding<Date>, isPicking: Binding<Bool>) {
            self.selection = selection
            self.isPicking = isPicking
        }

        @objc func changed(_ picker: UIDatePicker) {
            selection.wrappedValue = picker.date
        }

        @objc func opened() { isPicking.wrappedValue = true }

        @objc func closed() { isPicking.wrappedValue = false }
    }
}
