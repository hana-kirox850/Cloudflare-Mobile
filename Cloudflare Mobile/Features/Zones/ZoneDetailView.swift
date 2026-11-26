//
//  ZoneDetailView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct ZoneDetailView: View {
    let zone: CFZone

    var body: some View {
        List {
            Section {
                ZoneHeaderCard(zone: zone)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            Section("Traffic") {
                NavigationLink {
                    ZoneOverviewView(zone: zone)
                } label: {
                    DisclosureRow(title: "Analytics", subtitle: "Requests, bandwidth, cache ratio", systemImage: "chart.bar.xaxis")
                }
                NavigationLink {
                    CacheView(zone: zone)
                } label: {
                    DisclosureRow(title: "Cache", subtitle: "Purge URLs, tags, prefixes or everything", systemImage: "arrow.triangle.2.circlepath")
                }
                NavigationLink {
                    SecurityView(zone: zone)
                } label: {
                    DisclosureRow(title: "Security", subtitle: "WAF rules and firewall events", systemImage: "shield.lefthalf.filled")
                }
            }

            Section("Configuration") {
                NavigationLink {
                    DNSView(zone: zone)
                } label: {
                    DisclosureRow(title: "DNS", subtitle: "Records, proxy status, TTL", systemImage: "network")
                }
                NavigationLink {
                    SSLView(zone: zone)
                } label: {
                    DisclosureRow(title: "SSL/TLS", subtitle: "Encryption mode, certificates", systemImage: "lock")
                }
                NavigationLink {
                    ZoneSettingsView(zone: zone)
                } label: {
                    DisclosureRow(title: "Zone settings", subtitle: "Caching, speed, security level", systemImage: "slider.horizontal.3")
                }
            }

            Section {
                DashboardLinkRow(title: "Open this zone in the dashboard", url: DashboardLink.zone(zone))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(zone.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ZoneHeaderCard: View {
    let zone: CFZone

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Circle()
                    .fill(zone.isActive ? Color.green : (zone.isPaused ? Color.orange : Color.gray))
                    .frame(width: 10, height: 10)
                Text(zone.name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text(zone.planName)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.cfOrange.opacity(0.15), in: Capsule())
            }

            HStack(spacing: 18) {
                label("Status", zone.status?.capitalized ?? "Unknown")
                label("Type", (zone.type ?? "—").capitalized)
                if zone.developmentModeOn {
                    label("Dev mode", "On")
                }
            }

            if let servers = zone.nameServers, !servers.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Nameservers")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(servers.prefix(2), id: \.self) { server in
                        Text(server)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func label(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.footnote.weight(.medium))
        }
    }
}
