import SwiftUI

/// Small capsule that tells the agent whether a visit has made it to the server.
struct SyncBadge: View {
    let status: SyncStatus
    let identifier: String

    var body: some View {
        HStack(spacing: 5) {
            if status == .syncing {
                ProgressView()
                    .controlSize(.mini)
                    .tint(tint)
            } else {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.bold))
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .accessibilityIdentifier(identifier)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.13), in: Capsule())
    }

    private var title: String {
        switch status {
        case .pending: "Waiting"
        case .syncing: "Syncing…"
        case .synced: "Synced"
        case .failed: "Retrying"
        }
    }

    private var systemImage: String {
        switch status {
        case .pending: "clock"
        case .syncing: "arrow.triangle.2.circlepath"
        case .synced: "checkmark.circle.fill"
        case .failed: "arrow.clockwise.circle.fill"
        }
    }

    private var tint: Color {
        switch status {
        case .pending: .orange
        case .syncing: .blue
        case .synced: .green
        case .failed: .red
        }
    }
}

/// Outcome label shown on a visit card.
struct OutcomePill: View {
    let outcome: VisitOutcome

    var body: some View {
        Label {
            Text(outcome.title)
        } icon: {
            Image(systemName: outcome.systemImage)
        }
        .font(.caption.weight(.semibold))
        .labelStyle(.titleAndIcon)
        .imageScale(.small)
        .foregroundStyle(outcome.tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(outcome.tint.opacity(0.14), in: Capsule())
    }
}
