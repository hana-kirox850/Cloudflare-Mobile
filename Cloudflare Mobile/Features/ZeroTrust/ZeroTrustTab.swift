//
//  ZeroTrustTab.swift
//  Cloudflare Mobile
//

import SwiftUI

struct ZeroTrustTab: View {
    @Environment(AppState.self) private var app

    var body: some View {
        NavigationStack {
            Group {
                if app.accountID != nil {
                    List {
                        Section("Zero Trust") {
                            NavigationLink {
                                AccessAppsView()
                            } label: {
                                DisclosureRow(title: "Access applications", subtitle: "Apps and their policies", systemImage: "person.badge.key")
                            }
                            NavigationLink {
                                GatewayView()
                            } label: {
                                DisclosureRow(title: "Gateway rules", subtitle: "DNS, network and HTTP policies", systemImage: "arrow.triangle.branch")
                            }
                            NavigationLink {
                                DevicesView()
                            } label: {
                                DisclosureRow(title: "Devices", subtitle: "Seats, posture and last seen", systemImage: "laptopcomputer.and.iphone")
                            }
                        }

                        Section {
                            DashboardLinkRow(
                                title: "WARP enrolment, tunnels and device profiles",
                                url: DashboardLink.account(app.accountID, path: "/one")
                            )
                            Text("Zero Trust screens need a token with Access: Apps and Policies and Zero Trust: Read.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listStyle(.insetGrouped)
                } else {
                    NoAccountStateView()
                }
            }
            .navigationTitle("Zero Trust")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    AccountMenu()
                }
            }
        }
    }
}

// MARK: - Access

struct AccessAppsView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Loadable {
            let loaded: [CFAccessApp] = try await CFClient.shared.list(
                "accounts/\(app.accountID ?? "")/access/apps",
                perPage: 50,
                maxPages: 4
            )
            return loaded
        } content: { apps in
            if apps.isEmpty {
                EmptyStateView(title: "No Access applications", message: "Apps you protect with Access appear here.", systemImage: "person.badge.key")
            } else {
                List {
                    Section {
                        ForEach(apps) { accessApp in
                            NavigationLink {
                                AccessAppView(accessApp: accessApp)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(accessApp.name)
                                        .font(.body.weight(.medium))
                                    Text(accessApp.domain)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                    Text(accessApp.typeLabel)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    } footer: {
                        Text("\(apps.count) application\(apps.count == 1 ? "" : "s")")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Access")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AccessAppView: View {
    let accessApp: CFAccessApp

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var policies: [CFAccessPolicy] = []
    @State private var isLoading = true
    @State private var showsEditor = false
    @State private var confirmsDeleteApp = false
    @State private var pendingDelete: CFAccessPolicy?
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        List {
            Section("Application") {
                KeyValueRow(label: "Domain", value: accessApp.domain, monospaced: true)
                KeyValueRow(label: "Type", value: accessApp.typeLabel)
                if let duration = accessApp.sessionDuration {
                    KeyValueRow(label: "Session", value: duration)
                }
                KeyValueRow(label: "Created", value: CFDate.relative(accessApp.createdAt))
            }

            Section {
                if isLoading {
                    ProgressView()
                } else if policies.isEmpty {
                    Text("No policies yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(policies) { policy in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(policy.decisionLabel)
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.cfOrange.opacity(0.15), in: Capsule())
                                Text(policy.name)
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                if let precedence = policy.precedence {
                                    Text("#\(precedence)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Text(policy.includeSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                pendingDelete = policy
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            } header: {
                Text("Policies")
            } footer: {
                Text("Rules with email, group or IP conditions can be edited fully in the dashboard.")
            }

            Section {
                Button("Delete application", role: .destructive) {
                    confirmsDeleteApp = true
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(accessApp.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showsEditor = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showsEditor) {
            AccessPolicyEditorView(accessApp: accessApp) {
                Task { await load() }
            }
        }
        .confirmationDialog("Delete this application?", isPresented: $confirmsDeleteApp) {
            Button("Delete \(accessApp.name)", role: .destructive) {
                Task { await deleteApp() }
            }
        } message: {
            Text("The app and its policies are removed from Access.")
        }
        .confirmationDialog(
            "Delete this policy?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { policy in
            Button("Delete policy", role: .destructive) {
                Task { await deletePolicy(policy) }
            }
        } message: { policy in
            Text(policy.name)
        }
        .errorAlert($errorMessage)
    }

    private func load() async {
        if let loaded: [CFAccessPolicy] = try? await CFClient.shared.list(
            "accounts/\(accountID)/access/apps/\(accessApp.id)/policies",
            perPage: 50,
            maxPages: 3
        ) {
            policies = loaded
        }
        isLoading = false
    }

    private func deleteApp() async {
        do {
            let _: CFIdentifier = try await CFClient.shared.delete("accounts/\(accountID)/access/apps/\(accessApp.id)")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deletePolicy(_ policy: CFAccessPolicy) async {
        pendingDelete = nil
        do {
            let _: CFIdentifier = try await CFClient.shared.delete("accounts/\(accountID)/access/apps/\(accessApp.id)/policies/\(policy.id)")
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct AccessPolicyEditorView: View {
    let accessApp: CFAccessApp
    var onSaved: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var decision = "allow"
    @State private var email = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let decisions = [
        ("allow", "Allow"),
        ("deny", "Deny"),
        ("bypass", "Bypass"),
        ("non_identity", "Service auth")
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Policy") {
                    TextField("Name", text: $name)
                    Picker("Decision", selection: $decision) {
                        ForEach(decisions, id: \.0) { choice in
                            Text(choice.1).tag(choice.0)
                        }
                    }
                }
                Section {
                    TextField("person@example.com", text: $email)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .font(.callout.monospaced())
                } header: {
                    Text("Include — allow these users")
                } footer: {
                    Text("This creates an email-based include rule. Add groups, IP ranges or device posture in the dashboard.")
                }
            }
            .navigationTitle("New Policy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Create").fontWeight(.semibold) }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || email.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let payload: [String: Any] = [
            "name": name,
            "decision": decision,
            "include": [["email": ["email": email.trimmingCharacters(in: .whitespaces)]]],
            "require": [],
            "exclude": []
        ]
        do {
            let _: CFAccessPolicy = try await CFClient.shared.post(
                "accounts/\(app.accountID ?? "")/access/apps/\(accessApp.id)/policies",
                json: payload
            )
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Gateway

struct GatewayView: View {
    @Environment(AppState.self) private var app

    @State private var rules: [CFGatewayRule] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Loading Gateway rules…")
            } else if let loadError {
                ErrorStateView(message: loadError) { Task { await load() } }
            } else if rules.isEmpty {
                EmptyStateView(title: "No Gateway rules", message: "DNS, network and HTTP policies appear here.", systemImage: "arrow.triangle.branch")
            } else {
                List {
                    Section {
                        ForEach(rules) { rule in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 8) {
                                    Text(rule.actionLabel)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.cfOrange.opacity(0.15), in: Capsule())
                                    Text(rule.name)
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Toggle("", isOn: Binding(
                                        get: { rule.enabled ?? false },
                                        set: { newValue in Task { await toggle(rule, enabled: newValue) } }
                                    ))
                                    .labelsHidden()
                                }
                                Text(rule.traffic ?? "—")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                            .padding(.vertical, 2)
                        }
                    } footer: {
                        Text("Editing filters and precedence stays in the dashboard.")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Gateway")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .errorAlert($errorMessage)
    }

    private func load() async {
        if rules.isEmpty { isLoading = true }
        do {
            rules = try await CFClient.shared.list("accounts/\(accountID)/gateway/rules", perPage: 50, maxPages: 4)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func toggle(_ rule: CFGatewayRule, enabled: Bool) async {
        var payload: [String: Any] = [
            "name": rule.name,
            "enabled": enabled,
            "action": rule.action ?? "block"
        ]
        if let traffic = rule.traffic { payload["traffic"] = traffic }
        if let filters = rule.filters { payload["filters"] = filters }
        do {
            let _: CFGatewayRule = try await CFClient.shared.put("accounts/\(accountID)/gateway/rules/\(rule.id)", json: payload)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Devices

struct DevicesView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Loadable {
            let loaded: [CFDevice] = try await CFClient.shared.list(
                "accounts/\(app.accountID ?? "")/devices",
                perPage: 50,
                maxPages: 4
            )
            return loaded
        } content: { devices in
            if devices.isEmpty {
                EmptyStateView(title: "No devices", message: "Devices enrolled in WARP appear here.", systemImage: "laptopcomputer.and.iphone")
            } else {
                List {
                    Section {
                        ForEach(devices) { device in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(device.title)
                                    .font(.subheadline.weight(.medium))
                                HStack(spacing: 8) {
                                    Text(device.osVersion ?? device.deviceType ?? "Device")
                                    Text("·")
                                    Text("seen \(CFDate.relative(device.lastSeen))")
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                if let ip = device.ip, !ip.isEmpty {
                                    Text(ip)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    } footer: {
                        Text("\(devices.count) device\(devices.count == 1 ? "" : "s")")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Devices")
        .navigationBarTitleDisplayMode(.inline)
    }
}
