//
//  SecurityView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct SecurityView: View {
    let zone: CFZone

    enum Segment: String, CaseIterable, Identifiable {
        case events, waf
        var id: String { rawValue }
        var title: String { self == .events ? "Events" : "WAF" }
    }

    @State private var segment: Segment = .events
    @State private var range: GQLRange = .day
    @State private var snapshot: SecuritySnapshot?
    @State private var analyticsError: String?
    @State private var refreshToken = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $segment) {
                ForEach(Segment.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            switch segment {
            case .events:
                eventsView
            case .waf:
                wafView
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Security")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if segment == .events {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(GQLRange.allCases) { option in
                            Button {
                                range = option
                                Task { await loadAnalytics() }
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
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        refreshToken += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .task { await loadAnalytics() }
    }

    // MARK: - Events

    @ViewBuilder
    private var eventsView: some View {
        if let analyticsError, snapshot == nil {
            ErrorStateView(message: analyticsError) {
                Task { await loadAnalytics() }
            }
        } else if let snapshot {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 10) {
                        StatTile(title: "Events", value: CFFormat.compact(snapshot.total), caption: "last \(range.title)")
                        StatTile(
                            title: "Mitigated",
                            value: CFFormat.compact(snapshot.blocked),
                            caption: snapshot.total > 0 ? CFFormat.percent(snapshot.blocked / snapshot.total) : "—",
                            tint: .red
                        )
                    }
                    SectionCard(title: "Events over time") {
                        if snapshot.series.isEmpty {
                            EmptyStateView(title: "No security events", message: "Nothing triggered a rule in this window.")
                        } else {
                            Sparkline(points: snapshot.series.map(\.value), tint: .red)
                        }
                    }
                    if !snapshot.byAction.isEmpty {
                        SectionCard(title: "By action") {
                            BarBreakdown(buckets: snapshot.byAction, tint: .red)
                        }
                    }
                    if !snapshot.topRules.isEmpty {
                        SectionCard(title: "Top rules") {
                            BarBreakdown(buckets: snapshot.topRules, tint: .orange, limit: 8)
                        }
                    }
                    SectionCard {
                        Text("Firewall events come from Cloudflare's adaptive event dataset; sampling may apply on high-traffic zones.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        DashboardLinkRow(title: "Full event log in the dashboard", url: DashboardLink.zone(zone, path: "/security/events"))
                    }
                }
                .padding(16)
            }
        } else {
            LoadingStateView(label: "Querying firewall events…")
        }
    }

    // MARK: - WAF

    private var wafView: some View {
        ScrollView {
            VStack(spacing: 14) {
                WAFRulesCard(zone: zone, refreshToken: refreshToken)
                WAFManagedRulesCard(zone: zone, refreshToken: refreshToken)
                WAFRateLimitCard(zone: zone, refreshToken: refreshToken)

                SectionCard {
                    Text("Changes apply to new requests within seconds. Rules keep the same ids and expressions the dashboard edits, so either screen can change them.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    DashboardLinkRow(title: "WAF analytics in the dashboard", url: DashboardLink.zone(zone, path: "/security/waf"))
                }
            }
            .padding(16)
        }
    }

    // MARK: - Actions

    private func loadAnalytics() async {
        do {
            snapshot = try await CFAnalytics.security(zoneID: zone.id, range: range)
            analyticsError = nil
        } catch {
            analyticsError = error.localizedDescription
        }
    }
}
