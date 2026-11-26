//
//  ZoneOverviewView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct ZoneOverviewView: View {
    let zone: CFZone
    @State private var range: GQLRange = .day

    var body: some View {
        Loadable {
            let overview: ZoneOverview = try await CFAnalytics.overview(zoneID: zone.id, range: range)
            return overview
        } content: { overview in
            ScrollView {
                VStack(spacing: 14) {
                    statGrid(overview)
                    trafficCard(overview)
                    if !overview.cacheBuckets.isEmpty {
                        SectionCard(title: "Cache status", subtitle: "Where requests were served from") {
                            BarBreakdown(buckets: overview.cacheBuckets, tint: .blue)
                        }
                    }
                    if !overview.statusBuckets.isEmpty {
                        SectionCard(title: "Response codes") {
                            BarBreakdown(buckets: overview.statusBuckets, tint: .purple)
                        }
                    }
                    if !overview.countryBuckets.isEmpty {
                        SectionCard(title: "Top countries") {
                            BarBreakdown(buckets: overview.countryBuckets, tint: .teal)
                        }
                    }
                    SectionCard {
                        Text("Requests are sampled by Cloudflare's adaptive analytics; totals may differ slightly from billing.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
        }
        .id(range)
        .navigationTitle("Analytics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(GQLRange.allCases) { option in
                        Button {
                            range = option
                        } label: {
                            if option == range {
                                Label("Last \(option.title)", systemImage: "checkmark")
                            } else {
                                Text("Last \(option.title)")
                            }
                        }
                    }
                } label: {
                    Text("Last \(range.title)")
                        .font(.footnote.weight(.medium))
                }
            }
        }
    }

    private func statGrid(_ overview: ZoneOverview) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                StatTile(title: "Requests", value: CFFormat.compact(overview.requests), caption: "last \(range.title)")
                StatTile(title: "Bandwidth", value: CFFormat.bytes(overview.bytes), caption: "edge → client")
            }
            HStack(spacing: 10) {
                StatTile(title: "Cached", value: CFFormat.percent(overview.cacheRatio), caption: "hit ratio", tint: .blue)
                StatTile(
                    title: "5xx",
                    value: CFFormat.compact(overview.serverErrors),
                    caption: overview.requests > 0 ? CFFormat.percent(overview.serverErrors / overview.requests) : "—",
                    tint: overview.serverErrors > 0 ? .red : .primary
                )
            }
        }
    }

    private func trafficCard(_ overview: ZoneOverview) -> some View {
        SectionCard(title: "Requests over time", subtitle: range.usesHours ? "hourly buckets" : "minute buckets") {
            if overview.series.isEmpty {
                EmptyStateView(title: "No traffic in this window", message: "Try a longer range.")
            } else {
                Sparkline(points: overview.series.map(\.value))
                    .padding(.top, 4)
                HStack {
                    Text(overview.series.first?.date.formatted(date: .abbreviated, time: .shortened) ?? "")
                    Spacer()
                    Text("peak \(CFFormat.compact(overview.series.map(\.value).max() ?? 0))")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }
}
