import Foundation

/// Persistence boundary for visits, so the store can be tested with a temp file or a fake.
protocol VisitPersisting: Sendable {
    func load() throws -> [Visit]
    func save(_ visits: [Visit]) throws
}

/// Saves all visits as one JSON file in Application Support.
///
/// Writes are atomic, so the app being killed mid-write leaves the last good copy intact.
struct FileVisitPersistence: VisitPersisting {
    let fileURL: URL

    init(fileURL: URL = FileVisitPersistence.defaultFileURL()) {
        self.fileURL = fileURL
    }

    static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("FieldLog", isDirectory: true)
            .appendingPathComponent("visits.json")
    }

    func load() throws -> [Visit] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([Visit].self, from: data)
    }

    func save(_ visits: [Visit]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(visits)
        try data.write(to: fileURL, options: [.atomic])
    }
}
