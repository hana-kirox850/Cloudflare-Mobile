//
//  SignInView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct SignInView: View {
    @Environment(AppState.self) private var app

    @State private var token = ""
    @State private var showsToken = false
    @State private var isVerifying = false
    @State private var errorMessage: String?
    @State private var showsPermissions = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header

                    if let startupError = app.startupError {
                        SectionCard(title: "Saved token rejected") {
                            Text(startupError)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    inputSection
                    actionSection
                    permissionSection
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Connect")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showsPermissions) {
                RequiredPermissionsView()
            }
        }
        .errorAlert($errorMessage)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "cloud.fill")
                .font(.system(size: 38))
                .foregroundStyle(Color.cfOrange)
            Text("Bring your own API token")
                .font(.title2.weight(.semibold))
            Text("This app talks straight to Cloudflare with a scoped token you create. The token is stored in the iOS Keychain on this device and sent only to api.cloudflare.com.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var inputSection: some View {
        SectionCard(title: "API token") {
            HStack(spacing: 10) {
                Group {
                    if showsToken {
                        TextField("Paste your token", text: $token)
                    } else {
                        SecureField("Paste your token", text: $token)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.callout.monospaced())
                .textFieldStyle(.plain)

                Button {
                    showsToken.toggle()
                } label: {
                    Image(systemName: showsToken ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(10)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Link(destination: DashboardLink.apiTokens) {
                HStack(spacing: 6) {
                    Image(systemName: "safari")
                    Text("Create a token in the Cloudflare dashboard")
                    Image(systemName: "arrow.up.right")
                }
                .font(.footnote)
            }
        }
    }

    private var actionSection: some View {
        VStack(spacing: 10) {
            Button {
                Task { await verify() }
            } label: {
                HStack {
                    Spacer()
                    if isVerifying {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text("Verify and Continue")
                            .fontWeight(.semibold)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(.cfOrange)
            .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isVerifying)

            Button("What permissions do I need?") {
                showsPermissions = true
            }
            .font(.footnote)
        }
    }

    private var permissionSection: some View {
        SectionCard(title: "How this works") {
            VStack(alignment: .leading, spacing: 8) {
                bullet("Cloudflare does not offer OAuth sign-in for third-party iOS clients, so a scoped token is the supported route.")
                bullet("Grant only the products you want to manage. Missing scopes surface as a permission error that names what is lacking.")
                bullet("Signing out deletes the token from this device.")
            }
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "circle.fill")
                .font(.system(size: 4))
                .padding(.top, 6)
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func verify() async {
        isVerifying = true
        defer { isVerifying = false }
        do {
            try await app.signIn(with: token)
            token = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct RequiredPermissionsView: View {
    @Environment(\.dismiss) private var dismiss

    private let groups: [(String, [String])] = [
        ("Account", [
            "Account: Account Settings: Read",
            "Account: Workers Scripts: Edit",
            "Account: Cloudflare Pages: Edit",
            "Account: Workers KV Storage: Edit",
            "Account: D1: Edit",
            "Account: Workers R2 Storage: Edit",
            "Account: Queues: Edit",
            "Account: Load Balancers: Edit",
            "Account: Access: Apps and Policies: Edit",
            "Account: Zero Trust: Read",
            "Account: Logpush: Read",
            "Account: Audit Logs: Read",
            "Account: Notifications: Read",
            "Account: Account Rulesets: Read"
        ]),
        ("Zone", [
            "Zone: DNS: Edit",
            "Zone: Cache Purge: Purge",
            "Zone: Zone Settings: Edit",
            "Zone: Analytics: Read",
            "Zone: Zone WAF: Edit",
            "Zone: SSL and Certificates: Read",
            "Zone: Workers Routes: Edit"
        ])
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Create the token at dash.cloudflare.com → My Profile → API Tokens → Create Token, then add these permissions. The app never asks for more than what is listed here.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(groups, id: \.0) { group in
                    Section(group.0) {
                        ForEach(group.1, id: \.self) { permission in
                            Text(permission)
                                .font(.footnote.monospaced())
                        }
                    }
                }
                Section {
                    Link(destination: DashboardLink.apiTokens) {
                        Label("Open Cloudflare API Tokens", systemImage: "safari")
                    }
                }
            }
            .navigationTitle("Required Permissions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
