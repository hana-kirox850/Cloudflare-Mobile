//
//  Cloudflare Mobile Widget.swift
//  Shows the pinned zones' requests and cache hit ratio for the last 24 hours.
//  The app writes the numbers to the shared app group; this widget only reads them.
//

import SwiftUI
import WidgetKit

/// Reads the snapshot the app writes (Core/Storage/PinnedZoneSnapshot.swift).
/// Field names and raw status values must match that file.
enum PinnedZonesStore {
    static let appGroup = "group.com.organizationName.Cloudflare-Mobile.shared"
    static let fileName = "pinned-zones.json"

    struct Document: Codable {
        let accountName: String
        let updated: Date
        let zones: [Zone]
    }

    struct Zone: Codable, Identifiable {
        enum Status: String, Codable {
            case active
            case paused
            case developmentMode
            case inactive
        }

        let zoneID: String
        let name: String
        let status: Status
        let requests: Double?
        let cachedRatio: Double?

        var id: String { zoneID }
    }

    static func load() -> Document? {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            return nil
        }
        let url = container.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Document.self, from: data)
    }
}

struct PinnedZonesEntry: TimelineEntry {
    let date: Date
    let document: PinnedZonesStore.Document?
}

struct PinnedZonesProvider: TimelineProvider {
    func placeholder(in context: Context) -> PinnedZonesEntry {
        PinnedZonesEntry(date: Date(), document: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (PinnedZonesEntry) -> Void) {
        completion(PinnedZonesEntry(date: Date(), document: PinnedZonesStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PinnedZonesEntry>) -> Void) {
        let now = Date()
        let entry = PinnedZonesEntry(date: now, document: PinnedZonesStore.load())
        // The app reloads the widget itself whenever it refreshes; this is the fallback.
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

private let cloudflareOrange = Color(red: 0.949, green: 0.392, blue: 0.129)

private func compactCount(_ value: Double) -> String {
    if value >= 1_000_000 { return String(format: "%.1fM", value / 1_000_000) }
    if value >= 1_000 { return String(format: "%.1fK", value / 1_000) }
    return String(format: "%.0f", value)
}

private func percentText(_ ratio: Double?) -> String {
    guard let ratio else { return "—" }
    return String(format: "%.0f%%", ratio * 100)
}

struct PinnedZonesWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PinnedZonesEntry

    var body: some View {
        if let document = entry.document, !document.zones.isEmpty {
            let limit = family == .systemMedium ? 3 : 2
            VStack(alignment: .leading, spacing: 8) {
                Text("Last 24 hours")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                ForEach(document.zones.prefix(limit)) { zone in
                    PinnedZoneRow(zone: zone, compact: family != .systemMedium)
                }
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "globe")
                    .font(.title3)
                    .foregroundStyle(cloudflareOrange)
                Text(entry.document == nil
                     ? "Open Cloudflare Mobile to load your zones."
                     : "Pin zones on the Overview tab to see them here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct PinnedZoneRow: View {
    let zone: PinnedZonesStore.Zone
    /// Small widgets stack the name over the numbers; medium widgets put them on one line.
    let compact: Bool

    var body: some View {
        Link(destination: deepLink) {
            if compact {
                VStack(alignment: .leading, spacing: 2) {
                    nameLine
                    Text(summary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                HStack(spacing: 8) {
                    nameLine
                    Spacer(minLength: 6)
                    Text(zone.requests.map { compactCount($0) } ?? "—")
                        .font(.caption.monospacedDigit())
                        .frame(width: 52, alignment: .trailing)
                    Text(percentText(zone.cachedRatio))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(cloudflareOrange)
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
    }

    private var nameLine: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
            Text(zone.name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var summary: String {
        guard let requests = zone.requests else { return "Traffic unavailable" }
        return "\(compactCount(requests)) requests · \(percentText(zone.cachedRatio)) cached"
    }

    private var dotColor: Color {
        switch zone.status {
        case .active: return .green
        case .paused: return .orange
        case .developmentMode, .inactive: return .gray
        }
    }

    private var deepLink: URL {
        URL(string: "cloudflaremobile://zone/\(zone.zoneID)") ?? URL(string: "cloudflaremobile://")!
    }
}

struct PinnedZonesWidget: Widget {
    let kind = "com.organizationName.Cloudflare-Mobile.cloudflaremobilewidget.widget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PinnedZonesProvider()) { entry in
            PinnedZonesWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Pinned Zones")
        .description("Requests and cache hit ratio for your pinned zones over the last 24 hours.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct CloudflareMobileWidgetBundle: WidgetBundle {
    var body: some Widget {
        PinnedZonesWidget()
    }
}
