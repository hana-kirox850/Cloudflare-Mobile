//
//  ZonesTab.swift
//  Cloudflare Mobile
//

import SwiftUI

struct ZonesTab: View {
    @Environment(AppState.self) private var app
    @State private var search = ""

    var body: some View {
        NavigationStack {
            Group {
                if let accountID = app.accountID {
                    Loadable {
                        let loaded: [CFZone] = try await CFClient.shared.list(
                            "zones",
                            query: [URLQueryItem(name: "account.id", value: accountID)],
                            perPage: 50,
                            maxPages: 10
                        )
                        return loaded
                    } content: { zones in
                        zoneList(zones)
                    }
                    .id(accountID)
                } else {
                    ContentUnavailableView(
                        "No account found",
                        systemImage: "person.crop.circle.badge.questionmark",
                        description: Text(app.startupError ?? "This token is not scoped to an account yet. Add Account: Account Settings: Read, or check the token in Settings.")
                    )
                }
            }
            .navigationTitle("Zones")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    AccountMenu()
                }
            }
            .searchable(text: $search, prompt: "Search zones")
        }
    }

    @ViewBuilder
    private func zoneList(_ zones: [CFZone]) -> some View {
        let filtered = search.isEmpty
            ? zones
            : zones.filter { $0.name.localizedCaseInsensitiveContains(search) }

        if zones.isEmpty {
            ContentUnavailableView(
                "No zones",
                systemImage: "globe",
                description: Text("This account has no zones, or the token lacks Zone: Read.")
            )
        } else {
            List {
                Section {
                    ForEach(filtered) { zone in
                        NavigationLink {
                            ZoneDetailView(zone: zone)
                        } label: {
                            ZoneRow(zone: zone)
                        }
                    }
                } footer: {
                    Text("\(zones.count) zone\(zones.count == 1 ? "" : "s") in \(app.accountName)")
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
        }
    }
}

struct ZoneRow: View {
    let zone: CFZone

    var body: some View {
        HStack(spacing: 12) {
            StatusDot(color: zone.isActive ? .green : (zone.isPaused ? .orange : .gray))
            VStack(alignment: .leading, spacing: 3) {
                Text(zone.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(zone.planName)
                    Text("·")
                    Text(zone.status?.capitalized ?? "Unknown")
                    if zone.developmentModeOn {
                        Text("·")
                        Text("Dev mode")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}

struct AccountMenu: View {
    @Environment(AppState.self) private var app
    @State private var showsSettings = false

    var body: some View {
        Menu {
            Section("Account") {
                ForEach(app.accounts) { account in
                    Button {
                        app.selectAccount(account)
                    } label: {
                        if account.id == app.accountID {
                            Label(account.name ?? account.id, systemImage: "checkmark")
                        } else {
                            Text(account.name ?? account.id)
                        }
                    }
                }
            }
            Divider()
            Button {
                showsSettings = true
            } label: {
                Label("Token & Settings", systemImage: "key")
            }
            Button(role: .destructive) {
                app.signOut()
            } label: {
                Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
            }
        } label: {
            HStack(spacing: 4) {
                Text(app.accountName)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
        }
        .sheet(isPresented: $showsSettings) {
            NavigationStack {
                TokenSettingsView()
            }
        }
    }
}
