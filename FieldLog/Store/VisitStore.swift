import Foundation
import Observation

/// Single source of truth for visits.
///
/// Writes always go to the phone first. Syncing happens afterwards in a background pass:
/// every waiting visit (pending or failed) is attempted once, oldest first. If anything is
/// still waiting when the pass ends, the next pass is scheduled with exponential backoff.
@MainActor
@Observable
final class VisitStore {
    private(set) var visits: [Visit] = []
    private(set) var isSyncing = false
    private(set) var storageError: String?

    let photoStore: PhotoStore

    private let persistence: VisitPersisting
    private let api: SyncAPI
    private let retryPolicy: RetryPolicy
    private let calendar: Calendar
    private let now: () -> Date

    /// Task waiting to fire the next sync pass. Only ever a *waiting* task, never a running pass.
    private var retryTask: Task<Void, Never>?
    private var isSyncPassRunning = false
    private var failureStreak = 0
    private var hasStarted = false

    init(
        persistence: VisitPersisting,
        api: SyncAPI,
        photoStore: PhotoStore,
        retryPolicy: RetryPolicy = .default,
        calendar: Calendar = .current,
        now: @escaping () -> Date = Date.init
    ) {
        self.persistence = persistence
        self.api = api
        self.photoStore = photoStore
        self.retryPolicy = retryPolicy
        self.calendar = calendar
        self.now = now
        loadFromDisk()
    }

    // MARK: - Derived state

    /// Today's visits, newest first.
    var todaysVisits: [Visit] {
        let today = now()
        return visits
            .filter { calendar.isDate($0.createdAt, inSameDayAs: today) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var waitingCount: Int {
        todaysVisits.filter(\.isWaitingToSync).count
    }

    var syncedCount: Int {
        todaysVisits.filter { $0.syncStatus == .synced }.count
    }

    var failedCount: Int {
        todaysVisits.filter { $0.syncStatus == .failed }.count
    }

    // MARK: - Logging a visit

    /// Saves a visit on the phone immediately and kicks off a sync.
    /// Returns `nil` only when the shop name is blank.
    @discardableResult
    func logVisit(shopName: String, outcome: VisitOutcome, note: String, photoData: Data?) -> Visit? {
        let name = shopName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }

        let id = UUID()
        var photoFilename: String?
        if let photoData {
            do {
                photoFilename = try photoStore.save(photoData, for: id)
            } catch {
                // Losing the photo is bad; losing the whole visit would be worse.
                storageError = "The photo couldn't be saved, so the visit was saved without it."
            }
        }

        let visit = Visit(
            id: id,
            shopName: name,
            outcome: outcome,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: now(),
            photoFilename: photoFilename
        )
        visits.append(visit)
        persist()
        scheduleSync(after: 0)
        return visit
    }

    // MARK: - Syncing

    /// Called when the list appears. Syncs anything left unsynced from a previous session.
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        if visits.contains(where: \.isWaitingToSync) {
            scheduleSync(after: 0)
        }
    }

    /// Manual retry (banner button or pull-to-refresh): resets backoff and syncs immediately.
    func retryNow() {
        failureStreak = 0
        scheduleSync(after: 0)
    }

    /// Pull-to-refresh variant that keeps the spinner up until the pass finishes.
    func retryNowAndWait() async {
        failureStreak = 0
        retryTask?.cancel()
        retryTask = nil
        await runSyncPass()
    }

    private func scheduleSync(after delay: TimeInterval) {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            if delay > 0 {
                do {
                    try await Task.sleep(for: .seconds(delay))
                } catch {
                    return
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.retryTask = nil
            await self.runSyncPass()
        }
    }

    private func runSyncPass() async {
        guard !isSyncPassRunning else { return }
        isSyncPassRunning = true
        isSyncing = true
        defer {
            isSyncPassRunning = false
            isSyncing = false
        }

        var attempted = Set<UUID>()
        while let next = nextVisitToSync(skipping: attempted) {
            attempted.insert(next.id)
            update(next.id) { $0.syncStatus = .syncing }

            let upload = makeUpload(for: next)
            do {
                let receipt = try await api.upload(upload)
                update(next.id) { visit in
                    visit.syncStatus = .synced
                    visit.syncAttempts += 1
                    visit.serverID = receipt.serverID
                    visit.syncedAt = receipt.receivedAt
                    visit.lastSyncError = nil
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                update(next.id) { visit in
                    visit.syncStatus = .failed
                    visit.syncAttempts += 1
                    visit.lastSyncError = message
                }
            }
            persist()
        }

        if visits.contains(where: \.isWaitingToSync) {
            failureStreak += 1
            let delay = retryPolicy.delay(afterFailureCount: failureStreak)
            retryTask = nil
            scheduleSync(after: delay)
        } else {
            failureStreak = 0
        }
    }

    private func nextVisitToSync(skipping attempted: Set<UUID>) -> Visit? {
        visits
            .filter { $0.isWaitingToSync && !attempted.contains($0.id) }
            .min { $0.createdAt < $1.createdAt }
    }

    private func makeUpload(for visit: Visit) -> VisitUpload {
        var photoBase64: String?
        if let filename = visit.photoFilename {
            photoBase64 = photoStore.loadData(for: filename)?.base64EncodedString()
        }
        return VisitUpload(
            id: visit.id,
            shopName: visit.shopName,
            outcome: visit.outcome,
            note: visit.note,
            createdAt: visit.createdAt,
            photoJPEGBase64: photoBase64
        )
    }

    // MARK: - Persistence

    private func loadFromDisk() {
        do {
            visits = try persistence.load().map { visit in
                var restored = visit
                // The app can be killed mid-upload. A "syncing" record on disk was never confirmed
                // by the server, so put it back in the queue and try again.
                if restored.syncStatus == .syncing {
                    restored.syncStatus = .pending
                }
                return restored
            }
        } catch {
            visits = []
            storageError = "Saved visits couldn't be read: \(error.localizedDescription)"
        }
    }

    private func persist() {
        do {
            try persistence.save(visits)
        } catch {
            storageError = "Visits couldn't be saved: \(error.localizedDescription)"
        }
    }

    private func update(_ id: UUID, _ change: (inout Visit) -> Void) {
        guard let index = visits.firstIndex(where: { $0.id == id }) else { return }
        var updated = visits[index]
        change(&updated)
        visits[index] = updated
    }
}
