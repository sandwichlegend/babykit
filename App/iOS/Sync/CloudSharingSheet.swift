import CloudKit
import SwiftUI
import UIKit

struct CloudSharingSheet: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer
    let title: String
    let onChange: () -> Void

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        // Invited people only, each with read and write. Removing a Member is impossible on a share anyone with the link can join.
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(title: title, onChange: onChange)
    }

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        private let title: String
        private let onChange: () -> Void

        init(title: String, onChange: @escaping () -> Void) {
            self.title = title
            self.onChange = onChange
        }

        func itemTitle(for csc: UICloudSharingController) -> String? {
            title
        }

        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: any Error) {
            onChange()
        }

        func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
            onChange()
        }

        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
            onChange()
        }
    }
}
