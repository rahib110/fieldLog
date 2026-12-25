import SwiftUI

/// Home screen: today's visits, their sync state, and the entry point to log a new one.
struct TodayVisitsView: View {
    let store: VisitStore
    @State private var isLoggingVisit = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()

                if store.todaysVisits.isEmpty {
                    VStack(spacing: 0) {
                        if let message = store.storageError {
                            MessageBanner(message: message, tint: .red)
                                .padding(.horizontal, 16)
                                .padding(.top, 8)
                        }
                        EmptyVisitsView { isLoggingVisit = true }
                    }
                } else {
                    visitsList
                }
            }
            .navigationTitle("Today's Visits")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isLoggingVisit = true
                    } label: {
                        Label("Log visit", systemImage: "plus")
                    }
                    .accessibilityIdentifier("logVisitButton")
                }
            }
            .sheet(isPresented: $isLoggingVisit) {
                LogVisitView(store: store)
            }
        }
        .task { store.start() }
    }

    private var visitsList: some View {
        ScrollView {
            VStack(spacing: 16) {
                TodayHeaderCard(
                    total: store.todaysVisits.count,
                    synced: store.syncedCount,
                    waiting: store.waitingCount
                )

                if let message = store.storageError {
                    MessageBanner(message: message, tint: .red)
                }

                if store.waitingCount > 0 {
                    SyncBanner(
                        waiting: store.waitingCount,
                        failed: store.failedCount,
                        isSyncing: store.isSyncing,
                        onRetry: { store.retryNow() }
                    )
                }

                LazyVStack(spacing: 12) {
                    ForEach(store.todaysVisits) { visit in
                        VisitCard(visit: visit, photoStore: store.photoStore)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .refreshable { await store.retryNowAndWait() }
    }
}

// MARK: - Header

struct TodayHeaderCard: View {
    let total: Int
    let synced: Int
    let waiting: Int

    private var dateText: String {
        Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("TODAY")
                    .font(.caption.weight(.bold))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.8))
                Text(dateText)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
            }

            HStack(spacing: 0) {
                stat(value: total, label: "Logged")
                divider
                stat(value: synced, label: "Synced")
                divider
                stat(value: waiting, label: "Waiting")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color.brandGradient, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color.brandBottom.opacity(0.25), radius: 12, y: 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("todayHeader")
    }

    private func stat(value: Int, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var divider: some View {
        Rectangle()
            .fill(.white.opacity(0.22))
            .frame(width: 1, height: 34)
            .padding(.horizontal, 12)
    }
}

// MARK: - Banners

struct SyncBanner: View {
    let waiting: Int
    let failed: Int
    let isSyncing: Bool
    let onRetry: () -> Void

    private var title: String {
        if failed > 0 {
            return "\(failed) visit\(failed == 1 ? "" : "s") waiting to sync"
        }
        return "Syncing \(waiting) visit\(waiting == 1 ? "" : "s")…"
    }

    private var subtitle: String {
        if failed > 0 {
            return "Saved on this phone. Retrying automatically."
        }
        return "Saved on this phone. You can keep using the app."
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: failed > 0 ? "wifi.exclamationmark" : "arrow.triangle.2.circlepath")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.orange)
                .frame(width: 28)
                .symbolEffect(.pulse, isActive: isSyncing)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button("Retry now", action: onRetry)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityIdentifier("retryNowButton")
        }
        .padding(14)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }
}

struct MessageBanner: View {
    let message: String
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(tint)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Empty state

struct EmptyVisitsView: View {
    let onLogVisit: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 104, height: 104)
                Image(systemName: "storefront")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(spacing: 6) {
                Text("No visits yet today")
                    .font(.title3.weight(.semibold))
                Text("Log your first shop visit. It's saved on this phone straight away — even with no signal.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: onLogVisit) {
                Label("Log a visit", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("emptyLogVisitButton")
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview("Empty") {
    EmptyVisitsView {}
}
