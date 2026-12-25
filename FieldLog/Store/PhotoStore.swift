import Foundation
import UIKit

/// Stores shopfront photos as JPEG files next to the visit database.
struct PhotoStore: Sendable {
    let directory: URL

    init(directory: URL = PhotoStore.defaultDirectory()) {
        self.directory = directory
    }

    static func defaultDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FieldLog", isDirectory: true)
            .appendingPathComponent("Photos", isDirectory: true)
    }

    func save(_ jpegData: Data, for visitID: UUID) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let filename = "\(visitID.uuidString).jpg"
        try jpegData.write(to: url(for: filename), options: .atomic)
        return filename
    }

    func url(for filename: String) -> URL {
        directory.appendingPathComponent(filename)
    }

    func loadData(for filename: String) -> Data? {
        try? Data(contentsOf: url(for: filename))
    }

    func delete(_ filename: String) {
        try? FileManager.default.removeItem(at: url(for: filename))
    }

    /// Downscales a picked photo and re-encodes it as JPEG so visits stay small on disk and on the wire.
    @MainActor
    static func prepareForUpload(
        _ data: Data,
        maxDimension: CGFloat = 1200,
        quality: CGFloat = 0.75
    ) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longestSide = max(image.size.width, image.size.height)
        guard longestSide > 0 else { return nil }

        let scale = min(1, maxDimension / longestSide)
        let targetSize = CGSize(
            width: max(1, (image.size.width * scale).rounded()),
            height: max(1, (image.size.height * scale).rounded())
        )

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let resized = renderer.image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: targetSize))
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}
