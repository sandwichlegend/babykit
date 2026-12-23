import BabylogSync
import CloudKit

extension SendFailure {
    init(_ code: CKError.Code) {
        switch code {
        case .quotaExceeded:
            self = .persistent(.storageFull)
        case .serverRecordChanged, .unknownItem, .zoneNotFound, .userDeletedZone:
            self = .handled
        case .batchRequestFailed, .networkUnavailable, .networkFailure, .serviceUnavailable,
             .requestRateLimited, .zoneBusy, .operationCancelled:
            self = .transient
        default:
            self = .persistent(.couldNotSync)
        }
    }
}
