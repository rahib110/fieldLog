import Foundation

/// The outcome a field agent records after visiting a shop.
enum VisitOutcome: String, Codable, CaseIterable, Identifiable, Sendable {
    case orderPlaced = "order_placed"
    case followUp = "follow_up"
    case noSale = "no_sale"
    case closed = "closed"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .orderPlaced: "Order placed"
        case .followUp: "Follow-up"
        case .noSale: "No sale"
        case .closed: "Closed"
        }
    }

    var systemImage: String {
        switch self {
        case .orderPlaced: "checkmark.seal.fill"
        case .followUp: "phone.arrow.up.right.fill"
        case .noSale: "xmark.circle.fill"
        case .closed: "lock.fill"
        }
    }
}

/// Where a visit is in its journey to the server.
enum SyncStatus: String, Codable, Sendable {
    case pending
    case syncing
    case synced
    case failed
}

/// A single shop visit. It is written to the phone first and synced later.
struct Visit: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var shopName: String
    var outcome: VisitOutcome
    var note: String
    var createdAt: Date
    var photoFilename: String?

    var syncStatus: SyncStatus
    var syncAttempts: Int
    var lastSyncError: String?
    var serverID: String?
    var syncedAt: Date?

    init(
        id: UUID = UUID(),
        shopName: String,
        outcome: VisitOutcome,
        note: String = "",
        createdAt: Date = Date(),
        photoFilename: String? = nil
    ) {
        self.id = id
        self.shopName = shopName
        self.outcome = outcome
        self.note = note
        self.createdAt = createdAt
        self.photoFilename = photoFilename
        self.syncStatus = .pending
        self.syncAttempts = 0
        self.lastSyncError = nil
        self.serverID = nil
        self.syncedAt = nil
    }

    /// Pending and failed visits are picked up by the next sync pass.
    var isWaitingToSync: Bool {
        syncStatus == .pending || syncStatus == .failed
    }
}
