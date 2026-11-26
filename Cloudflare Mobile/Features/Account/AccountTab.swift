//
//  AccountTab.swift
//  Cloudflare Mobile
//

import SwiftUI

struct AccountTab: View {
    @Environment(AppState.self) private var app

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.accountName)
                            .font(.title3.weight(.semibold))
                        Text(app.selectedAccount?.type ?? "Account")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section("Traffic") {
                    NavigationLink {
                        LoadBalancingView()
                    } label: {
                        DisclosureRow(title: "Load Balancing", subtitle: "Pools, monitors and load balancers", systemImage: "arrow.triangle.swap")
                    }
                }

                Section("Observability") {
                    NavigationLink {
                        LogpushView()
                    } label: {
                        DisclosureRow(title: "Logpush", subtitle: "Log export jobs", systemImage: "arrow.up.forward.app")
                    }
                    NavigationLink {
                        AuditLogsView()
                    } label: {
                        DisclosureRow(title: "Audit logs", subtitle: "Who changed what, and when", systemImage: "list.bullet.rectangle")
                    }
                    NavigationLink {
                        AlertsView()
                    } label: {
                        DisclosureRow(title: "Notifications", subtitle: "Alert policies and destinations", systemImage: "bell")
                    }
                }

                Section("This device") {
                    NavigationLink {
                        TokenSettingsView()
                    } label: {
                        DisclosureRow(title: "Token & settings", subtitle: "Status, accounts, sign out", systemImage: "key")
                    }
                }

                Section {
                    DashboardLinkRow(title: "Billing, members and invoices", url: DashboardLink.account(app.accountID, path: "/billing"))
                    Text("Billing changes stay on the web because they need card details and 2FA.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Account")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    AccountMenu()
                }
            }
        }
    }
}
