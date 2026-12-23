import BabylogCore
import SwiftUI
import UIKit

enum EntryEditorRequest {
    case logging(EntryPayload, for: BabyID)
    case editing(Entry)
    case newMedication(for: BabyID, draft: MedicationDraft)

    fileprivate var payload: EntryPayload? {
        switch self {
        case .editing(let entry): entry.payload
        case .logging(let payload, _): payload
        case .newMedication: nil
        }
    }
}

enum EntryEditorZoomID: Hashable {
    case timer(Entry.ID)
    case quickAction(QuickAction)
    case allActions

    var timerEntry: Entry.ID? {
        if case .timer(let id) = self { id } else { nil }
    }
}

struct ZoomedEntryEditor: Equatable {
    enum Phase: Equatable {
        case open
        case cancelling
        case closing
    }

    let entry: Entry.ID
    let sourceID: EntryEditorZoomID
    let phase: Phase
}

/// Which Entry editor is open. It is an object, so opening and closing an editor redraw only what reads it: the sheet,
/// and a view that holds the zoom's source. Handed down as an environment value, each change would have every List
/// under the presenter update its rows before the sheet could move.
@MainActor
@Observable
final class EntryEditorPresentation {
    fileprivate struct Presented: Identifiable {
        let id = UUID()
        let request: EntryEditorRequest
        let zoomSource: EntryEditorZoomID?
        let timerSheet: TimerSheet?
    }

    var timerSheet: TimerSheet? { presented?.timerSheet }

    func pullUp(_ entry: Entry, distance: CGFloat) {
        if presented == nil {
            guard TimerSheet.isSupported, entry.payload.timerKind != nil else { return }
            open(.editing(entry), zoomingFrom: .timer(entry.id))
        }
        guard activeZoomSource == .timer(entry.id), let timerSheet, timerSheet.isOpening else { return }
        timerSheet.position = .pullingUp(distance)
    }

    func releaseBar(projectedDistance: CGFloat) {
        guard let timerSheet, timerSheet.isOpening else { return }
        if projectedDistance > TimerSheet.releaseDistance {
            timerSheet.expand()
        } else {
            dismissTimerSheet(as: .cancelling)
        }
    }

    func closeTimerSheet() {
        dismissTimerSheet(as: .closing)
    }

    private func dismissTimerSheet(as position: TimerSheet.Position) {
        guard let timerSheet, !timerSheet.isDismissing else { return }
        zoomHost?.view.endEditing(true)
        withAnimation(TimerSheet.spring, completionCriteria: .logicallyComplete) {
            timerSheet.position = position
        } completion: {
            guard self.timerSheet === timerSheet else { return }
            self.presented = nil
            self.dismissed()
        }
    }

    @ObservationIgnored fileprivate weak var zoomHost: UIViewController?
    fileprivate var presented: Presented?
    /// Kept until the editor has gone: `presented` empties as soon as close starts, while the zoom still needs a target.
    fileprivate var activeZoomSource: EntryEditorZoomID?
    fileprivate var zoomTarget: (frame: CGRect, cornerRadius: CGFloat?)?

    fileprivate var plainEditor: Presented? {
        get { activeZoomSource == nil ? presented : nil }
        set { if activeZoomSource == nil { presented = newValue } }
    }

    /// UIKit binds `.navigationTransition(.zoom)` to one `sourceID` at presentation time, so starting a timer inside an
    /// editor opened elsewhere hands `activeZoomSource` over to the Timer bar for dismissal.
    private var redirectedTimerEntry: Entry.ID?

    var zoomed: ZoomedEntryEditor? {
        guard let sourceID = activeZoomSource else { return nil }
        guard let entry = redirectedTimerEntry ?? sourceID.timerEntry else { return nil }
        let phase: ZoomedEntryEditor.Phase = switch timerSheet?.position {
        case .cancelling: .cancelling
        case .closing: .closing
        case nil where presented == nil: .closing
        default: .open
        }
        return ZoomedEntryEditor(entry: entry, sourceID: sourceID, phase: phase)
    }

    fileprivate func usesZoomSource(_ source: EntryEditorZoomID, yieldsToTimerBar: Bool) -> Bool {
        activeZoomSource == source && (!yieldsToTimerBar || redirectedTimerEntry == nil)
    }

    func timerZoomSourceID(for entry: Entry.ID) -> EntryEditorZoomID {
        if let zoomed, zoomed.entry == entry { return zoomed.sourceID }
        return .timer(entry)
    }

    fileprivate func open(_ request: EntryEditorRequest, zoomingFrom source: EntryEditorZoomID? = nil) {
        zoomTarget = nil
        let sheet = source == nil ? nil : TimerSheet(payload: request.payload)
        presented = Presented(request: request, zoomSource: source, timerSheet: sheet)
        activeZoomSource = source
        redirectedTimerEntry = nil
    }

    func updateRunningTimer(_ entry: Entry.ID?) {
        // Editors opened from the Timer bar keep their timer source even after ending, so they still close to the bar.
        guard let source = activeZoomSource, source.timerEntry == nil else { return }
        redirectedTimerEntry = entry
    }

    fileprivate func dismissed() {
        // SwiftUI reports dismissal at release. UIKit still needs the window and the card until the zoom finishes.
        if let transition = zoomHost?.presentedViewController?.transitionCoordinator {
            transition.animate(alongsideTransition: nil) { _ in self.finishDismissal() }
        } else {
            finishDismissal()
        }
    }

    private func finishDismissal() {
        // An editor opened while the last one was still closing keeps its own source.
        if presented == nil {
            activeZoomSource = nil
            zoomTarget = nil
            redirectedTimerEntry = nil
        }
    }
}

struct OpenEntryEditorAction {
    fileprivate let open: (EntryEditorRequest, EntryEditorZoomID?) -> Void

    /// `zoomingFrom` names a view marked with `entryEditorZoomSource(_:)`; the editor grows out of it and shrinks back into it.
    func callAsFunction(_ request: EntryEditorRequest, zoomingFrom source: EntryEditorZoomID? = nil) {
        open(request, source)
    }
}

extension EnvironmentValues {
    @Entry var openEntryEditor = OpenEntryEditorAction { _, _ in
        assertionFailure("No presentsEntryEditor() above this view")
    }
}

extension View {
    /// Attach it outside any List: a sheet attached inside a List's Section dismisses itself the first time it opens after launch.
    func presentsEntryEditor() -> some View {
        modifier(EntryEditorPresenter())
    }

    func entryEditorZoomSource(_ id: EntryEditorZoomID, cornerRadius: CGFloat? = nil, yieldsToTimerBar: Bool = false) -> some View {
        modifier(EntryEditorZoomSource(id: id, cornerRadius: cornerRadius, yieldsToTimerBar: yieldsToTimerBar))
    }
}

private struct EntryEditorZoomSource: ViewModifier {
    @Environment(EntryEditorPresentation.self) private var presentation: EntryEditorPresentation?
    let id: EntryEditorZoomID
    let cornerRadius: CGFloat?
    let yieldsToTimerBar: Bool

    func body(content: Content) -> some View {
        content.background {
            if let presentation, presentation.usesZoomSource(id, yieldsToTimerBar: yieldsToTimerBar) {
                Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    if !frame.isEmpty { presentation.zoomTarget = (frame, cornerRadius) }
                }
            }
        }
    }
}

private struct EntryEditorPresenter: ViewModifier {
    @State private var presentation = EntryEditorPresentation()

    func body(content: Content) -> some View {
        content
            .modifier(EntryEditorSheet(presentation: presentation, zoom: nil))
            .environment(presentation)
            .environment(\.openEntryEditor, OpenEntryEditorAction { presentation.open($0, zoomingFrom: $1) })
    }
}

/// Reads the presentation in a body of its own. Read in the presenter's body, each open and close would hand every
/// view a new `openEntryEditor` and redraw all that read it, Home among them.
private struct EntryEditorSheet: ViewModifier {
    @Environment(AppModel.self) private var model
    @Bindable var presentation: EntryEditorPresentation
    let zoom: Namespace.ID?
    @State private var attached = false

    private var item: Binding<EntryEditorPresentation.Presented?> {
        guard zoom != nil else { return $presentation.plainEditor }
        guard presentation.timerSheet == nil else { return .constant(nil) }
        return attached ? $presentation.presented : .constant(nil)
    }

    func body(content: Content) -> some View {
        content
            .background {
                if zoom == nil, presentation.activeZoomSource != nil {
                    EntryEditorWindow(presentation: presentation)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if zoom != nil, let sheet = presentation.timerSheet, let presented = presentation.presented {
                    TimerSheetView(sheet: sheet, presentation: presentation, target: presentation.zoomTarget?.frame) {
                        zoomedEditor(for: presented.request)
                    }
                    .id(presented.id)
                }
            }
            .onAppear { attached = true }
            .sheet(item: item, onDismiss: presentation.dismissed) { presented in
                if let source = presented.zoomSource, let zoom {
                    zoomedEditor(for: presented.request)
                        .navigationTransition(.zoom(sourceID: source, in: zoom))
                } else {
                    editor(for: presented.request)
                }
            }
    }

    private func zoomedEditor(for request: EntryEditorRequest) -> some View {
        @Bindable var model = model
        return editor(for: request)
            .alert("Something went wrong", isPresented: $model.hasFailure, presenting: model.failure) { _ in
                Button("OK", role: .cancel) {}
            } message: { failure in
                Text(failure)
            }
    }

    @ViewBuilder
    private func editor(for request: EntryEditorRequest) -> some View {
        switch request {
        case .logging(let payload, let babyID): EntryEditorScreen(logging: payload, for: babyID)
        case .editing(let entry): EntryEditorScreen(editing: entry)
        case .newMedication(let babyID, let draft):
            MedicationEditorScreen(item: nil, draft: draft) { medication in
                model.attempt {
                    let firstDose = try model.store.newEntry(.dose(medication.id), style: model.loggingStyle, for: babyID)
                    presentation.open(.logging(firstDose, for: babyID))
                }
            }
        }
    }
}

/// Finishing an interactive zoom lays out the presenting window synchronously. Keep Home and its lists
/// out of that pass by giving the sheet and its matched source their own window in the same scene.
private struct EntryEditorWindow: UIViewRepresentable {
    @Environment(AppModel.self) private var model
    let presentation: EntryEditorPresentation

    func makeUIView(context: Context) -> Anchor {
        Anchor()
    }

    func updateUIView(_ anchor: Anchor, context: Context) {
        let environment = context.environment
        let root = Host(
            presentation: presentation,
            model: model,
            look: environment.outfitLook,
            stage: environment.outfitStage,
            iconStyle: environment.iconStyle,
            scheme: environment.colorScheme
        )
        if let host = anchor.host {
            host.rootView = root
        } else {
            anchor.host = UIHostingController(rootView: root)
            presentation.zoomHost = anchor.host
        }
    }

    final class Anchor: UIView {
        var host: UIHostingController<Host>?
        private var editorWindow: UIWindow?
        private weak var previousKeyWindow: UIWindow?
        private weak var presentingWindow: UIWindow?
        private var wasAccessibilityHidden = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            presentingWindow?.accessibilityElementsHidden = wasAccessibilityHidden
            if editorWindow?.isKeyWindow == true { previousKeyWindow?.makeKey() }
            editorWindow?.isHidden = true
            editorWindow = nil
            guard let window, let scene = window.windowScene, let host else { return }
            presentingWindow = window
            wasAccessibilityHidden = window.accessibilityElementsHidden
            window.accessibilityElementsHidden = true
            previousKeyWindow = scene.keyWindow
            let editor = UIWindow(windowScene: scene)
            editor.backgroundColor = .clear
            host.view.backgroundColor = .clear
            editor.rootViewController = host
            editorWindow = editor
            editor.makeKeyAndVisible()
        }
    }

    struct Host: View {
        let presentation: EntryEditorPresentation
        let model: AppModel
        let look: OutfitLook
        let stage: OutfitStage?
        let iconStyle: IconStyle
        let scheme: ColorScheme
        @Namespace private var zoom

        var body: some View {
            ZStack {
                Color.clear
                if presentation.timerSheet == nil, let source = presentation.activeZoomSource, let target = presentation.zoomTarget {
                    let replica = Color.white.opacity(0.001).frame(width: target.frame.width, height: target.frame.height)
                    Group {
                        if let radius = target.cornerRadius {
                            replica.matchedTransitionSource(id: source, in: zoom) { $0.clipShape(.rect(cornerRadius: radius)) }
                        } else {
                            replica.matchedTransitionSource(id: source, in: zoom)
                        }
                    }
                    .position(x: target.frame.midX, y: target.frame.midY)
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
            .modifier(EntryEditorSheet(presentation: presentation, zoom: zoom))
            .environment(presentation)
            .environment(model)
            .environment(\.outfitLook, look)
            .environment(\.outfitStage, stage)
            .environment(\.iconStyle, iconStyle)
            .tint(look.brand)
            .preferredColorScheme(scheme)
        }
    }
}
