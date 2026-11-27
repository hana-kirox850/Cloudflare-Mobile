//
//  ZonesTab.swift
//  Cloudflare Mobile
//

import SwiftUI

struct ZonesTab: View {
    @Environment(AppState.self) private var app
    @State private var search = ""
    @State private var showsAddZone = false
    /// Bumped when a zone is added, so the list reloads with it.
    @State private var revision = 0
    /// The zones pushed onto the stack. A zone opened from a widget link is pushed here too.
    @State private var path: [CFZone] = []
    @State private var openError: String?

    var body: some View {
        NavigationStack(path: $path) {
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
                    .id("\(accountID)-\(revision)")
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
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showsAddZone = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    AccountMenu()
                }
            }
            .searchable(text: $search, prompt: "Search zones")
            .navigationDestination(for: CFZone.self) { zone in
                ZoneDetailView(zone: zone)
            }
            .sheet(isPresented: $showsAddZone) {
                AddZoneView {
                    revision += 1
                }
            }
            .errorAlert($openError)
            .onAppear {
                Task { await openPendingZone() }
            }
            .onChange(of: app.openedZoneID) { _, _ in
                Task { await openPendingZone() }
            }
        }
    }

    /// Opens the zone a widget or link asked for, if there is one.
    private func openPendingZone() async {
        guard let id = app.openedZoneID else { return }
        app.openedZoneID = nil
        do {
            let zone: CFZone = try await CFClient.shared.get("zones/\(id)")
            path = [zone]
        } catch {
            openError = error.localizedDescription
        }
    }

    @ViewBuilder
    private func zoneList(_ zones: [CFZone]) -> some View {
        let filtered = search.isEmpty
            ? zones
            : zones.filter { $0.name.localizedCaseInsensitiveContains(search) }
        // Zones still waiting for their nameservers come first, so a new domain is easy to find.
        let ordered = filtered.filter(\.isPending) + filtered.filter { !$0.isPending }

        if zones.isEmpty {
            ContentUnavailableView(
                "No zones",
                systemImage: "globe",
                description: Text("This account has no zones, or the token lacks Zone: Read.")
            )
        } else {
            List {
                Section {
                    ForEach(ordered) { zone in
                        NavigationLink(value: zone) {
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
            StatusDot(color: zone.isActive ? .green : (zone.isPending ? Color.cfAmber : (zone.isPaused ? .orange : .gray)))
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
            if zone.isPending {
                Text("Pending")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.cfAmber)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.cfAmber.opacity(0.15), in: Capsule())
            }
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
