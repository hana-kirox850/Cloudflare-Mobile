//
//  ObservabilityViews.swift
//  Cloudflare Mobile
//
//  Logpush jobs, audit logs and alerting policies.
//

import SwiftUI

struct LogpushView: View {
    @Environment(AppState.self) private var app

    @State private var jobs: [CFLogpushJob] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Loading Logpush jobs…")
            } else if let loadError {
                ErrorStateView(message: loadError) { Task { await load() } }
            } else if jobs.isEmpty {
                EmptyStateView(title: "No Logpush jobs", message: "Log export jobs appear here.", systemImage: "arrow.up.forward.app")
            } else {
                List {
                    Section {
                        ForEach(jobs) { job in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(job.dataset ?? "dataset")
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Toggle("", isOn: Binding(
                                        get: { job.enabled ?? false },
                                        set: { newValue in Task { await toggle(job, enabled: newValue) } }
                                    ))
                                    .labelsHidden()
                                }
                                Text(job.destinationSummary)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                HStack(spacing: 8) {
                                    Text("last complete \(CFDate.relative(job.lastComplete))")
                                    if let error = job.lastError, !error.isEmpty {
                                        Text("· \(error)")
                                            .foregroundStyle(.red)
                                            .lineLimit(1)
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 2)
                        }
                    } footer: {
                        Text("Create and configure jobs in the dashboard; enabling and disabling works here.")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Logpush")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .errorAlert($errorMessage)
    }

    private func load() async {
        if jobs.isEmpty { isLoading = true }
        do {
            jobs = try await CFClient.shared.list("accounts/\(accountID)/logpush/jobs", perPage: 50, maxPages: 3)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func toggle(_ job: CFLogpushJob, enabled: Bool) async {
        do {
            let _: CFLogpushJob = try await CFClient.shared.put(
                "accounts/\(accountID)/logpush/jobs/\(job.id)",
                json: ["enabled": enabled]
            )
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct AuditLogsView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Loadable {
            let loaded: [CFAuditLog] = try await CFClient.shared.list(
                "accounts/\(app.accountID ?? "")/audit_logs",
                query: [URLQueryItem(name: "direction", value: "desc")],
                perPage: 50,
                maxPages: 4
            )
            return loaded
        } content: { entries in
            if entries.isEmpty {
                EmptyStateView(title: "No audit entries", message: "Changes made by account members appear here.", systemImage: "list.bullet.rectangle")
            } else {
                List {
                    Section {
                        ForEach(entries) { entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    StatusDot(color: entry.isSuccess ? .green : .red)
                                    Text(entry.actionLabel)
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text(CFDate.relative(entry.when))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                if let description = entry.action?.description, !description.isEmpty {
                                    Text(description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Text("\(entry.actorLabel)\(entry.actor?.ip.map { " · \($0)" } ?? "")")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 2)
                        }
                    } footer: {
                        Text("\(entries.count) entries, newest first")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Audit logs")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AlertsView: View {
    @Environment(AppState.self) private var app

    @State private var policies: [CFAlertPolicy] = []
    @State private var webhooks: [CFAlertDestination] = []
    @State private var history: [CFAlertHistoryEnvelope] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var historyError: String?
    @State private var errorMessage: String?
    @State private var editorTarget: AlertPolicyEditorTarget?
    @State private var pendingDelete: CFAlertPolicy?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Loading alert policies…")
            } else if let loadError {
                ErrorStateView(message: loadError) { Task { await load() } }
            } else {
                List {
                    Section {
                        if policies.isEmpty {
                            Text("No alert policies yet. Add one to be told when something breaks.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(policies) { policy in
                                policyRow(policy)
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            pendingDelete = policy
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    } header: {
                        Text("Alert policies")
                    } footer: {
                        Text("Tap a policy to edit its name, description, alert type and destinations.")
                    }

                    Section("Destinations") {
                        if webhooks.isEmpty {
                            Text("No webhook destinations configured yet.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(webhooks) { hook in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hook.name ?? "Webhook")
                                        .font(.subheadline)
                                    Text(hook.target)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }

                    Section {
                        if let historyError {
                            Text(historyError)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if history.isEmpty {
                            Text("Nothing has fired in the last 7 days.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(history.enumerated()), id: \.offset) { item in
                                historyRow(item.element)
                            }
                        }
                    } header: {
                        Text("Recent alerts")
                    }

                    Section {
                        DashboardLinkRow(
                            title: "Webhook destinations and full alert history",
                            url: DashboardLink.account(accountID, path: "/notifications")
                        )
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorTarget = AlertPolicyEditorTarget(draft: AlertPolicyDraft())
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $editorTarget) { target in
            AlertPolicyEditorView(draft: target.draft, webhooks: webhooks) {
                Task { await load() }
            }
        }
        .confirmationDialog(
            "Delete this policy?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { policy in
            Button("Delete \(policy.name ?? "policy")", role: .destructive) {
                Task { await delete(policy) }
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { _ in
            Text("Cloudflare stops sending this alert to its destinations.")
        }
        .errorAlert($errorMessage)
    }

    private func policyRow(_ policy: CFAlertPolicy) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                editorTarget = AlertPolicyEditorTarget(draft: AlertPolicyDraft(policy: policy))
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        StatusDot(color: policy.enabled == false ? .gray : .green)
                        Text(policy.name ?? AlertTypeCatalog.title(for: policy.alertType))
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                    }
                    Text(AlertTypeCatalog.title(for: policy.alertType))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let description = policy.description, !description.isEmpty {
                        Text(description)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(2)
                    }
                    if let summary = destinationSummary(policy) {
                        Text(summary)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Toggle("", isOn: Binding(
                get: { policy.enabled ?? true },
                set: { value in Task { await setEnabled(policy, enabled: value) } }
            ))
            .labelsHidden()
        }
        .padding(.vertical, 2)
    }

    private func historyRow(_ entry: CFAlertHistoryEnvelope) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(entry.name ?? AlertTypeCatalog.title(for: entry.alertType))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(CFDate.relative(entry.sent))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let body = entry.alertBody, !body.isEmpty {
                Text(body)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, 2)
    }

    private func destinationSummary(_ policy: CFAlertPolicy) -> String? {
        var parts: [String] = []
        if let emails = policy.mechanisms?.email?.compactMap(\.id), !emails.isEmpty {
            parts.append(emails.count == 1 ? emails[0] : "\(emails.count) email recipients")
        }
        if let hooks = policy.mechanisms?.webhooks?.compactMap(\.id), !hooks.isEmpty {
            parts.append(hooks.count == 1 ? "1 webhook" : "\(hooks.count) webhooks")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func setEnabled(_ policy: CFAlertPolicy, enabled: Bool) async {
        var draft = AlertPolicyDraft(policy: policy)
        draft.enabled = enabled
        do {
            let _: CFAlertPolicy = try await CFClient.shared.put(
                "accounts/\(accountID)/alerting/v3/policies/\(policy.id)",
                json: draft.payload()
            )
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ policy: CFAlertPolicy) async {
        pendingDelete = nil
        do {
            let _: CFIdentifier = try await CFClient.shared.delete("accounts/\(accountID)/alerting/v3/policies/\(policy.id)")
            policies.removeAll { $0.id == policy.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func load() async {
        if policies.isEmpty { isLoading = true }
        do {
            let loadedPolicies: [CFAlertPolicy] = try await CFClient.shared.get("accounts/\(accountID)/alerting/v3/policies")
            policies = loadedPolicies
            let loadedWebhooks: [CFAlertDestination] = (try? await CFClient.shared.get("accounts/\(accountID)/alerting/v3/destinations/webhooks")) ?? []
            webhooks = loadedWebhooks
            loadError = nil
        } catch {
            loadError = error.localizedDescription
            isLoading = false
            return
        }

        await loadHistory()
        isLoading = false
    }

    private func loadHistory() async {
        let payload: [String: Any] = [
            "since": CFDate.rfc3339(Date().addingTimeInterval(-7 * 86_400)),
            "until": CFDate.rfc3339(Date())
        ]
        do {
            let items: [CFAlertHistoryEnvelope] = try await CFClient.shared.post(
                "accounts/\(accountID)/alerting/v3/history",
                json: payload
            )
            history = Array(items.prefix(20))
            historyError = nil
        } catch {
            historyError = error.localizedDescription
        }
    }
}
