import XCTest
@testable import FieldLog

final class RemoteSyncAPITests: XCTestCase {

    func testUploadToClosedPortReportsUnreachable() async throws {
        // Nothing is listening on loopback port 1, so the connection is refused right away.
        let api = RemoteSyncAPI(baseURL: try XCTUnwrap(URL(string: "http://127.0.0.1:1")))
        let upload = VisitUpload(
            id: UUID(),
            shopName: "Harbour Cafe",
            outcome: .orderPlaced,
            note: "",
            createdAt: Date(),
            photoJPEGBase64: nil
        )

        do {
            _ = try await api.upload(upload)
            XCTFail("Expected the upload to fail when nothing is listening")
        } catch let error as SyncError {
            XCTAssertEqual(error, .unreachable)
            XCTAssertEqual(error.errorDescription, "No connection to the sync server")
        }
    }
}
