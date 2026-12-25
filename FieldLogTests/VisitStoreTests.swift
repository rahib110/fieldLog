import UIKit
import XCTest
@testable import FieldLog

final class VisitStoreTests: XCTestCase {

    // MARK: - Core: save locally, survive relaunch

    @MainActor
    func testVisitIsSavedWithPhotoAndStillThereAfterRelaunch() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("visits.json")
        let photoStore = PhotoStore(directory: directory.appendingPathComponent("Photos"))
        let api = FakeSyncAPI()
        let photoBytes = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46])

        let firstLaunch = VisitStore(
            persistence: FileVisitPersistence(fileURL: fileURL),
            api: api,
            photoStore: photoStore,
            retryPolicy: .fast
        )
        let created = try XCTUnwrap(firstLaunch.logVisit(
            shopName: "  Harbour Cafe  ",
            outcome: .followUp,
            note: " Ask about the new range ",
            photoData: photoBytes
        ))
        XCTAssertEqual(created.shopName, "Harbour Cafe")
        XCTAssertEqual(created.note, "Ask about the new range")
        XCTAssertEqual(created.syncStatus, .pending)
        XCTAssertEqual(created.photoFilename, "\(created.id.uuidString).jpg")

        try await waitUntil { firstLaunch.todaysVisits.first?.syncStatus == .synced }

        // A brand new store reading the same file is what an app relaunch looks like.
        let secondLaunch = VisitStore(
            persistence: FileVisitPersistence(fileURL: fileURL),
            api: api,
            photoStore: photoStore,
            retryPolicy: .fast
        )
        let restored = try XCTUnwrap(secondLaunch.todaysVisits.first)
        XCTAssertEqual(restored.id, created.id)
        XCTAssertEqual(restored.shopName, "Harbour Cafe")
        XCTAssertEqual(restored.outcome, .followUp)
        XCTAssertEqual(restored.note, "Ask about the new range")
        XCTAssertEqual(restored.photoFilename, created.photoFilename)
        XCTAssertEqual(restored.syncStatus, .synced)
        XCTAssertEqual(restored.syncAttempts, 1)
        XCTAssertNotNil(restored.syncedAt)

        let uploads = await api.uploads
        XCTAssertEqual(uploads.count, 1)
        XCTAssertEqual(uploads.first?.id, created.id)
        XCTAssertEqual(uploads.first?.shopName, "Harbour Cafe")
        XCTAssertEqual(uploads.first?.outcome, .followUp)
        XCTAssertEqual(uploads.first?.note, "Ask about the new range")
        XCTAssertEqual(uploads.first?.photoJPEGBase64, photoBytes.base64EncodedString())
    }

    // MARK: - Core: failures are kept and retried

    @MainActor
    func testAutomaticRetryAfterFailureSucceeds() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let api = FakeSyncAPI(failuresBeforeSuccess: 1)
        let store = VisitStore(
            persistence: FileVisitPersistence(fileURL: directory.appendingPathComponent("visits.json")),
            api: api,
            photoStore: PhotoStore(directory: directory.appendingPathComponent("Photos")),
            retryPolicy: RetryPolicy(initialDelay: 0.03, multiplier: 2, maxDelay: 0.1)
        )

        let created = try XCTUnwrap(store.logVisit(
            shopName: "Harbour Cafe",
            outcome: .orderPlaced,
            note: "Restocked the chiller",
            photoData: nil
        ))

        // First attempt fails; the store marks it failed and schedules a retry on its own.
        try await waitUntil { store.todaysVisits.first?.syncStatus == .synced }

        let synced = try XCTUnwrap(store.todaysVisits.first)
        XCTAssertEqual(synced.id, created.id)
        XCTAssertEqual(synced.syncAttempts, 2)
        XCTAssertNil(synced.lastSyncError)
        XCTAssertNotNil(synced.serverID)
        XCTAssertEqual(store.waitingCount, 0)

        let uploads = await api.uploads
        XCTAssertEqual(uploads.count, 2, "Expected the failed upload plus one automatic retry")
        XCTAssertEqual(uploads.map(\.id), [created.id, created.id])
    }

    @MainActor
    func testFailedSyncIsPersistedAndManualRetrySucceeds() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("visits.json")
        let photoStore = PhotoStore(directory: directory.appendingPathComponent("Photos"))
        let offlineStore = VisitStore(
            persistence: FileVisitPersistence(fileURL: fileURL),
            api: FakeSyncAPI(failuresBeforeSuccess: 100),
            photoStore: photoStore,
            // Long delay keeps the automatic retry out of the way so we can inspect the failed state.
            retryPolicy: RetryPolicy(initialDelay: 30, multiplier: 2, maxDelay: 60)
        )

        let created = try XCTUnwrap(offlineStore.logVisit(
            shopName: "Corner Store",
            outcome: .noSale,
            note: "",
            photoData: nil
        ))
        try await waitUntil { offlineStore.todaysVisits.first?.syncStatus == .failed }

        let failed = try XCTUnwrap(offlineStore.todaysVisits.first)
        XCTAssertEqual(failed.syncStatus, .failed)
        XCTAssertEqual(failed.syncAttempts, 1)
        XCTAssertEqual(failed.lastSyncError, "Simulated network blip")
        XCTAssertNil(failed.serverID)
        XCTAssertEqual(offlineStore.waitingCount, 1)
        XCTAssertEqual(offlineStore.failedCount, 1)

        // Relaunch: the visit and its failed state are read back from disk.
        let relaunched = VisitStore(
            persistence: FileVisitPersistence(fileURL: fileURL),
            api: FakeSyncAPI(),
            photoStore: photoStore,
            retryPolicy: .fast
        )
        let restored = try XCTUnwrap(relaunched.todaysVisits.first)
        XCTAssertEqual(restored.id, created.id)
        XCTAssertEqual(restored.syncStatus, .failed)
        XCTAssertEqual(restored.syncAttempts, 1)
        XCTAssertEqual(restored.lastSyncError, "Simulated network blip")

        // Now the network is back and the agent retries.
        await relaunched.retryNowAndWait()

        let synced = try XCTUnwrap(relaunched.todaysVisits.first)
        XCTAssertEqual(synced.syncStatus, .synced)
        XCTAssertEqual(synced.syncAttempts, 2)
        XCTAssertNil(synced.lastSyncError)
        XCTAssertNotNil(synced.serverID)
        XCTAssertEqual(relaunched.waitingCount, 0)
    }

    @MainActor
    func testVisitInterruptedMidSyncIsRetriedOnNextLaunch() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let persistence = FileVisitPersistence(fileURL: directory.appendingPathComponent("visits.json"))
        let photoStore = PhotoStore(directory: directory.appendingPathComponent("Photos"))

        // Simulate a record left as "syncing" on disk because the app was killed mid-upload.
        var interrupted = Visit(shopName: "Mid Sync Store", outcome: .orderPlaced, createdAt: Date())
        interrupted.syncStatus = .syncing
        try persistence.save([interrupted])

        let api = FakeSyncAPI()
        let store = VisitStore(
            persistence: persistence,
            api: api,
            photoStore: photoStore,
            retryPolicy: .fast
        )
        XCTAssertEqual(store.todaysVisits.first?.syncStatus, .pending, "Interrupted sync should be queued again")

        store.start()
        try await waitUntil { store.todaysVisits.first?.syncStatus == .synced }

        XCTAssertEqual(store.todaysVisits.first?.syncAttempts, 1)
        let uploads = await api.uploads
        XCTAssertEqual(uploads.count, 1)
        XCTAssertEqual(uploads.first?.id, interrupted.id)
    }

    @MainActor
    func testWaitingVisitsSyncOldestFirst() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let persistence = FileVisitPersistence(fileURL: directory.appendingPathComponent("visits.json"))
        let base = Date()
        let older = Visit(shopName: "Older Shop", outcome: .orderPlaced, createdAt: base.addingTimeInterval(-120))
        let newer = Visit(shopName: "Newer Shop", outcome: .followUp, createdAt: base.addingTimeInterval(-60))
        try persistence.save([newer, older])

        let api = FakeSyncAPI()
        let store = VisitStore(
            persistence: persistence,
            api: api,
            photoStore: PhotoStore(directory: directory.appendingPathComponent("Photos")),
            retryPolicy: .fast
        )
        store.start()

        try await waitUntil { store.visits.allSatisfy { $0.syncStatus == .synced } }

        let uploads = await api.uploads
        XCTAssertEqual(uploads.map(\.shopName), ["Older Shop", "Newer Shop"], "Uploads go oldest first")
        XCTAssertEqual(store.todaysVisits.map(\.shopName), ["Newer Shop", "Older Shop"], "The list shows newest first")
    }

    // MARK: - Core: today's visits only

    @MainActor
    func testOnlyTodaysVisitsAreShownNewestFirst() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let old = Visit(shopName: "Old Shop", outcome: .closed, createdAt: now.addingTimeInterval(-2 * 86_400))
        let morning = Visit(shopName: "Morning Shop", outcome: .orderPlaced, createdAt: now.addingTimeInterval(-3 * 3600))
        let afternoon = Visit(shopName: "Afternoon Shop", outcome: .followUp, createdAt: now.addingTimeInterval(-600))

        let persistence = FileVisitPersistence(fileURL: directory.appendingPathComponent("visits.json"))
        try persistence.save([old, morning, afternoon])

        let store = VisitStore(
            persistence: persistence,
            api: FakeSyncAPI(),
            photoStore: PhotoStore(directory: directory.appendingPathComponent("Photos")),
            calendar: calendar,
            now: { now }
        )

        XCTAssertEqual(store.todaysVisits.map(\.shopName), ["Afternoon Shop", "Morning Shop"])
        XCTAssertEqual(store.visits.count, 3, "Yesterday's visits are still kept on disk, just not shown")
        XCTAssertEqual(store.waitingCount, 2)
    }

    @MainActor
    func testBlankShopNameIsRejected() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = VisitStore(
            persistence: FileVisitPersistence(fileURL: directory.appendingPathComponent("visits.json")),
            api: FakeSyncAPI(),
            photoStore: PhotoStore(directory: directory.appendingPathComponent("Photos"))
        )

        XCTAssertNil(store.logVisit(shopName: "   \n ", outcome: .orderPlaced, note: "No shop", photoData: nil))
        XCTAssertTrue(store.visits.isEmpty)
    }

    // MARK: - Retry policy

    func testRetryPolicyBacksOffAndCaps() {
        let policy = RetryPolicy(initialDelay: 1, multiplier: 2, maxDelay: 15)
        XCTAssertEqual(policy.delay(afterFailureCount: 1), 1)
        XCTAssertEqual(policy.delay(afterFailureCount: 2), 2)
        XCTAssertEqual(policy.delay(afterFailureCount: 3), 4)
        XCTAssertEqual(policy.delay(afterFailureCount: 4), 8)
        XCTAssertEqual(policy.delay(afterFailureCount: 5), 15)
        XCTAssertEqual(policy.delay(afterFailureCount: 50), 15)
        XCTAssertEqual(policy.delay(afterFailureCount: 0), 1)
    }

    // MARK: - Photos

    @MainActor
    func testPhotoStoreSavesLoadsAndDeletes() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = PhotoStore(directory: directory.appendingPathComponent("Photos"))
        let visitID = UUID()
        let payload = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])

        let filename = try store.save(payload, for: visitID)
        XCTAssertEqual(filename, "\(visitID.uuidString).jpg")
        XCTAssertEqual(store.loadData(for: filename), payload)

        store.delete(filename)
        XCTAssertNil(store.loadData(for: filename))
    }

    @MainActor
    func testPhotoIsDownscaledBeforeSaving() throws {
        let size = CGSize(width: 3000, height: 2000)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let bigImage = renderer.image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let bigData = try XCTUnwrap(bigImage.pngData())

        let prepared = try XCTUnwrap(PhotoStore.prepareForUpload(bigData, maxDimension: 1200))
        let result = try XCTUnwrap(UIImage(data: prepared))

        XCTAssertEqual(result.size.width, 1200, accuracy: 1)
        XCTAssertEqual(result.size.height, 800, accuracy: 1)
    }

    // MARK: - Helpers

    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("FieldLogTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor
    private func waitUntil(
        timeout: TimeInterval = 3,
        _ condition: @MainActor () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Timed out after \(timeout)s waiting for condition", file: file, line: line)
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

private extension RetryPolicy {
    static let fast = RetryPolicy(initialDelay: 0.03, multiplier: 2, maxDelay: 0.1)
}
