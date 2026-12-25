import Foundation

/// What FieldLog sends to the server for one visit.
struct VisitUpload: Codable, Equatable, Sendable {
    let id: UUID
    let shopName: String
    let outcome: VisitOutcome
    let note: String
    let createdAt: Date
    let photoJPEGBase64: String?
}

/// What the server sends back once a visit is stored.
struct SyncReceipt: Codable, Equatable, Sendable {
    let serverID: String
    let receivedAt: Date
    let duplicate: Bool
}

/// The network boundary. The real implementation talks to the local stub; tests use a fake.
protocol SyncAPI: Sendable {
    func upload(_ upload: VisitUpload) async throws -> SyncReceipt
}

enum SyncError: LocalizedError, Equatable {
    case unreachable
    case server(status: Int, message: String?)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unreachable:
            "No connection to the sync server"
        case let .server(status, message):
            if let message, !message.isEmpty {
                message
            } else {
                "Server error (\(status))"
            }
        case .invalidResponse:
            "Unexpected response from the sync server"
        }
    }
}

/// Talks HTTP to the local stub server (see `Stub/stub_server.py`).
struct RemoteSyncAPI: SyncAPI {
    let baseURL: URL
    let session: URLSession

    init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    func upload(_ upload: VisitUpload) async throws -> SyncReceipt {
        var request = URLRequest(url: baseURL.appendingPathComponent("visits"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 10

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        request.httpBody = try encoder.encode(upload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw SyncError.unreachable
        }

        guard let http = response as? HTTPURLResponse else {
            throw SyncError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = try? JSONDecoder().decode(StubErrorResponse.self, from: data).error
            throw SyncError.server(status: http.statusCode, message: message)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(SyncReceipt.self, from: data)
        } catch {
            throw SyncError.invalidResponse
        }
    }
}

private struct StubErrorResponse: Decodable {
    let error: String
}
