//
//  TokenSettingsView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct TokenSettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var showsPermissions = false
    @State private var confirmsSignOut = false

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            Section {
                KeyValueRow(label: "Status", value: app.tokenStatus?.status?.capitalized ?? "Unknown")
                KeyValueRow(label: "Token ID", value: app.tokenStatus?.id ?? "—", monospaced: true)
                KeyValueRow(label: "Expires", value: app.tokenStatus?.expiresOn.map { CFDate.short($0) } ?? "Never")
                KeyValueRow(label: "Accounts", value: "\(app.accounts.count)")
            } header: {
                Text("API token")
            }

            Section {
                ForEach(app.accounts) { account in
                    Button {
                        app.selectAccount(account)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.name ?? account.id)
                                    .foregroundStyle(.primary)
                                Text(account.type ?? "Account")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if account.id == app.accountID {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.cfOrange)
                            }
                        }
                    }
                }
            } header: {
                Text("Active account")
            } footer: {
                Text("Every tab below the Zones list is scoped to this account.")
            }

            Section {
                Button("Required permissions") { showsPermissions = true }
                Link("Manage tokens on Cloudflare", destination: DashboardLink.apiTokens)
            }

            Section {
                Button("Refresh token status") {
                    Task { await app.refreshTokenStatus() }
                }
                Button("Sign Out", role: .destructive) {
                    confirmsSignOut = true
                }
            }

            Section {
                KeyValueRow(label: "Version", value: version)
                Text("A native Cloudflare client built on the public API v4. Analytics are sampled by Cloudflare; destructive actions always ask first.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } header: {
                Text("About")
            }
        }
        .navigationTitle("Token & Settings")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsPermissions) {
            RequiredPermissionsView()
        }
        .confirmationDialog("Sign out of Cloudflare?", isPresented: $confirmsSignOut) {
            Button("Sign Out", role: .destructive) {
                dismiss()
                app.signOut()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The token is deleted from this device. You can sign in again with the same token.")
        }
    }
}
