import Foundation
@testable import FieldLog

/// Test double for the sync endpoint. Fails a configurable number of times, then succeeds.
actor FakeSyncAPI: SyncAPI {
    private var failuresRemaining: Int
    private(set) var uploads: [VisitUpload] = []

    init(failuresBeforeSuccess: Int = 0) {
        self.failuresRemaining = failuresBeforeSuccess
    }

    func upload(_ upload: VisitUpload) async throws -> SyncReceipt {
        uploads.append(upload)

        if failuresRemaining > 0 {
            failuresRemaining -= 1
            throw SyncError.server(status: 503, message: "Simulated network blip")
        }

        return SyncReceipt(
            serverID: "srv-\(upload.id.uuidString.prefix(8))",
            receivedAt: Date(timeIntervalSince1970: 1_800_000_000),
            duplicate: false
        )
    }
}
