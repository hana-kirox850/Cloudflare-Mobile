//
//  HomeTab.swift
//  Cloudflare Mobile
//
//  The overview: pinned zones with 24-hour traffic at a glance.
//

import SwiftUI

struct ZoneHomeStats {
    var requests: Double = 0
    var cachedRatio: Double = 0
    var threats: Double = 0
    var series: [Double] = []
    var failed = false
}

struct HomeTab: View {
    @Environment(AppState.self) private var app

    @State private var zones: [CFZone] = []
    @State private var pinnedIDs: [String] = []
    @State private var stats: [String: ZoneHomeStats] = [:]
    @State private var isLoadingZones = true
    @State private var loadError: String?
    @State private var showsPinSheet = false
    @State private var activity: [HomeActivityEntry] = []

    private var accountID: String { app.accountID ?? "" }

    private var pinsKey: String { "cfm.pinnedZones.\(accountID)" }

    private var pinnedZones: [CFZone] {
        pinnedIDs.compactMap { id in zones.first { $0.id == id } }
    }

    var body: some View {
        NavigationStack {
            Group {
                if app.accountID != nil {
                    content
                } else {
                    NoAccountStateView()
                }
            }
            .navigationTitle("Overview")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsPinSheet = true
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 36, height: 36)
                            .background(Color(.secondarySystemGroupedBackground), in: Circle())
                    }
                    .disabled(zones.isEmpty)
                }
            }
        }
        .sheet(isPresented: $showsPinSheet) {
            PinZonesView(zones: zones, pinnedIDs: $pinnedIDs)
        }
        .onChange(of: pinnedIDs) { _, _ in
            savePins()
            Task { await refreshStats() }
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Account · \(app.accountName)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)

                if let loadError {
                    loadErrorCard(loadError)
                }

                if isLoadingZones && pinnedZones.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading zones…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }

                ForEach(pinnedZones) { zone in
                    NavigationLink {
                        ZoneDetailView(zone: zone)
                    } label: {
                        zoneCard(zone)
                    }
                    .buttonStyle(.plain)
                }

                pinCard

                if !activity.isEmpty {
                    activitySection
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
        .refreshable { await reload() }
        .task { await reload() }
    }

    // MARK: - Cards

    private func zoneCard(_ zone: CFZone) -> some View {
        let zoneStats = stats[zone.id]
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusColor(zone))
                    .frame(width: 9, height: 9)
                Text(zone.name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            if let subtitle = statusSubtitle(zone) {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, -6)
            }

            sparkline(zoneStats)
                .frame(height: 64)

            HStack(spacing: 0) {
                statCell(value: zoneStats.map { CFFormat.compact($0.requests) }, label: "requests")
                statDivider
                statCell(value: zoneStats.map { CFFormat.percent($0.cachedRatio) }, label: "cached")
                statDivider
                statCell(value: zoneStats.map { CFFormat.compact($0.threats) }, label: "threats")
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private func sparkline(_ zoneStats: ZoneHomeStats?) -> some View {
        if let zoneStats, !zoneStats.series.isEmpty {
            Sparkline(points: zoneStats.series, tint: .cfOrange)
        } else if let zoneStats, zoneStats.failed {
            Text("Traffic unavailable")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
        }
    }

    private func statCell(value: String?, label: String) -> some View {
        VStack(spacing: 3) {
            Text(value ?? "—")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(width: 1, height: 34)
    }

    private var pinCard: some View {
        Button {
            showsPinSheet = true
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 46, height: 46)
                    .background(Color(.tertiarySystemFill), in: Circle())
                Text("Pin another zone")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color(.separator), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            )
        }
        .buttonStyle(.plain)
        .disabled(zones.isEmpty)
    }

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent activity")
                .font(.title3.weight(.semibold))
                .padding(.top, 6)

            VStack(spacing: 0) {
                ForEach(Array(activity.enumerated()), id: \.element.id) { item in
                    activityRow(item.element, showsDivider: item.offset < activity.count - 1)
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    @ViewBuilder
    private func activityRow(_ entry: HomeActivityEntry, showsDivider: Bool) -> some View {
        let zone = zones.first { $0.name == entry.zone }
        Group {
            if let zone {
                NavigationLink {
                    ZoneDetailView(zone: zone)
                } label: {
                    activityLabel(entry)
                }
                .buttonStyle(.plain)
            } else {
                activityLabel(entry)
            }
        }
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle()
                    .fill(Color(.separator))
                    .frame(height: 0.5)
                    .padding(.leading, 58)
            }
        }
    }

    private func activityLabel(_ entry: HomeActivityEntry) -> some View {
        HStack(spacing: 12) {
            Image(systemName: entry.title.contains("Purge") ? "trash" : "doc")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.cfOrange)
                .frame(width: 34, height: 34)
                .background(Color.cfOrange.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Text("\(entry.zone) · \(CFDate.relative(entry.date))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func loadErrorCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Could not load zones", systemImage: "exclamationmark.triangle")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.orange)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Try again") {
                Task { await reload() }
            }
            .font(.footnote.weight(.semibold))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Status

    private func statusColor(_ zone: CFZone) -> Color {
        if zone.isPaused { return .orange }
        if zone.developmentModeOn { return Color(.systemGray2) }
        return zone.isActive ? .green : Color(.systemGray2)
    }

    private func statusSubtitle(_ zone: CFZone) -> String? {
        if zone.isPaused { return "Paused" }
        if zone.developmentModeOn { return "Development mode on" }
        if !zone.isActive { return zone.status?.capitalized }
        return nil
    }

    // MARK: - Data

    private func loadPins() {
        pinnedIDs = UserDefaults.standard.stringArray(forKey: pinsKey) ?? []
    }

    private func savePins() {
        UserDefaults.standard.set(pinnedIDs, forKey: pinsKey)
    }

    private func reload() async {
        guard let accountID = app.accountID else {
            isLoadingZones = false
            return
        }
        loadPins()
        activity = HomeActivityLog.recent()

        if zones.isEmpty { isLoadingZones = true }
        do {
            let loaded: [CFZone] = try await CFClient.shared.list(
                "zones",
                query: [URLQueryItem(name: "account.id", value: accountID)],
                perPage: 50,
                maxPages: 10
            )
            zones = loaded.sorted { $0.name < $1.name }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
            isLoadingZones = false
            return
        }
        isLoadingZones = false

        pinnedIDs = pinnedIDs.filter { id in zones.contains { $0.id == id } }
        await refreshStats()
    }

    private func refreshStats() async {
        let pinned = pinnedZones
        guard !pinned.isEmpty else {
            stats = [:]
            publishSnapshot()
            return
        }

        await withTaskGroup(of: (String, ZoneHomeStats).self) { group in
            for zone in pinned {
                group.addTask {
                    let value = await HomeStatsLoader.load(zoneID: zone.id)
                    return (zone.id, value)
                }
            }
            for await (id, value) in group {
                stats[id] = value
            }
        }
        publishSnapshot()
    }

    /// Writes the numbers the widget shows, then asks WidgetKit to redraw it.
    private func publishSnapshot() {
        let entries = pinnedZones.map { zone -> PinnedZoneSnapshot in
            let zoneStats = stats[zone.id]
            let status: PinnedZoneSnapshot.Status
            if zone.isPaused {
                status = .paused
            } else if zone.developmentModeOn {
                status = .developmentMode
            } else if zone.isActive {
                status = .active
            } else {
                status = .inactive
            }
            let failed = zoneStats?.failed ?? true
            return PinnedZoneSnapshot(
                zoneID: zone.id,
                name: zone.name,
                status: status,
                requests: failed ? nil : zoneStats?.requests,
                cachedRatio: failed ? nil : zoneStats?.cachedRatio
            )
        }

        PinnedZonesSnapshot(
            accountName: app.accountName,
            updated: Date(),
            zones: entries
        ).save()
        WidgetReloader.reloadAll()
    }
}

enum HomeStatsLoader {
    static func load(zoneID: String) async -> ZoneHomeStats {
        var result = ZoneHomeStats(failed: true)

        if let overview = try? await CFAnalytics.overview(zoneID: zoneID, range: .day) {
            result.requests = overview.requests
            result.cachedRatio = overview.cacheRatio
            result.series = overview.series.map(\.value)
            result.failed = false
        }
        if let security = try? await CFAnalytics.security(zoneID: zoneID, range: .day) {
            result.threats = security.total
        }
        return result
    }
}
