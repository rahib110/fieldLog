import SwiftUI
import UIKit

/// One visit in today's list: shop, outcome, note, photo thumbnail and sync state.
struct VisitCard: View {
    let visit: Visit
    let photoStore: PhotoStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VisitThumbnail(visit: visit, photoStore: photoStore)

                VStack(alignment: .leading, spacing: 6) {
                    Text(visit.shopName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("visitShopName")

                    HStack(spacing: 8) {
                        OutcomePill(outcome: visit.outcome)
                        Text(visit.createdAt, format: .dateTime.hour().minute())
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    if !visit.note.isEmpty {
                        Text(visit.note)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 0)
            }

            Divider()

            HStack(spacing: 8) {
                SyncBadge(status: visit.syncStatus, identifier: "syncBadge-\(visit.shopName)")

                Spacer(minLength: 8)

                if visit.syncStatus == .failed, let error = visit.lastSyncError {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .padding(14)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color(.separator).opacity(0.22), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }
}

/// Photo of the shop front when there is one, otherwise a colored outcome icon.
struct VisitThumbnail: View {
    let visit: Visit
    let photoStore: PhotoStore

    var body: some View {
        Group {
            if let image = loadedImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .accessibilityLabel("Photo of \(visit.shopName)")
            } else {
                ZStack {
                    visit.outcome.tint.opacity(0.15)
                    Image(systemName: visit.outcome.systemImage)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(visit.outcome.tint)
                }
                .accessibilityHidden(true)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var loadedImage: UIImage? {
        guard let filename = visit.photoFilename,
              let data = photoStore.loadData(for: filename) else { return nil }
        return UIImage(data: data)
    }
}
