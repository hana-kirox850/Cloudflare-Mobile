//
//  ObservabilityViews.swift
//  Cloudflare Mobile
//
//  Logpush jobs, audit logs and alerting policies.
//

import SwiftUI

struct LogpushEditorTarget: Identifiable {
    let id = UUID()
    let job: CFLogpushJob?
}

struct LogpushView: View {
    @Environment(AppState.self) private var app

    @State private var jobs: [CFLogpushJob] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var errorMessage: String?
    @State private var editorTarget: LogpushEditorTarget?
    @State private var pendingDelete: CFLogpushJob?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Loading Logpush jobs…")
            } else if let loadError {
                ErrorStateView(message: loadError) { Task { await load() } }
            } else {
                List {
                    Section {
                        if jobs.isEmpty {
                            Text("No Logpush jobs yet. Add one to ship logs to R2, S3, GCS or another supported destination.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(jobs) { job in
                                row(job)
                            }
                        }
                    } header: {
                        Text("Jobs")
                    } footer: {
                        Text("Tap a job to change its name, destination, filter or state.")
                    }

                    Section {
                        DashboardLinkRow(
                            title: "Log retention and dataset fields in the dashboard",
                            url: DashboardLink.account(accountID, path: "/logs")
                        )
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Logpush")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorTarget = LogpushEditorTarget(job: nil)
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $editorTarget) { target in
            LogpushJobEditorView(job: target.job) {
                Task { await load() }
            }
        }
        .confirmationDialog(
            "Delete this job?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { job in
            Button("Delete job \(job.id)", role: .destructive) {
                Task { await delete(job) }
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { _ in
            Text("Logs stop shipping once the job is gone. What was already delivered stays where it was sent.")
        }
        .errorAlert($errorMessage)
    }

    private func row(_ job: CFLogpushJob) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                editorTarget = LogpushEditorTarget(job: job)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(job.name ?? job.dataset ?? "job")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(job.dataset ?? "dataset")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(job.destinationSummary)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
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
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Toggle("", isOn: Binding(
                get: { job.enabled ?? false },
                set: { newValue in Task { await toggle(job, enabled: newValue) } }
            ))
            .labelsHidden()
        }
        .padding(.vertical, 2)
        .swipeActions {
            Button(role: .destructive) {
                pendingDelete = job
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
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

    private func delete(_ job: CFLogpushJob) async {
        pendingDelete = nil
        do {
            let _: CFIdentifier = try await CFClient.shared.delete("accounts/\(accountID)/logpush/jobs/\(job.id)")
            jobs.removeAll { $0.id == job.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct LogpushJobEditorView: View {
    let job: CFLogpushJob?
    var onSaved: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var dataset = "workers_trace_events"
    @State private var destination = ""
    @State private var filter = ""
    @State private var enabled = true
    @State private var isSaving = false
    @State private var isValidating = false
    @State private var validationMessage: String?
    @State private var validationPassed = false
    @State private var errorMessage: String?

    private let datasets = [
        "workers_trace_events",
        "http_requests",
        "firewall_events",
        "dns_logs",
        "audit_logs",
        "nel_reports",
        "spectrum_events",
        "gateway_dns",
        "gateway_http",
        "gateway_network"
    ]

    private var accountID: String { app.accountID ?? "" }
    private var isEditing: Bool { job != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    if isEditing {
                        KeyValueRow(label: "Dataset", value: dataset)
                    } else {
                        Picker("Dataset", selection: $dataset) {
                            ForEach(datasetOptions, id: \.self) { value in
                                Text(value).tag(value)
                            }
                        }
                    }
                } footer: {
                    Text(isEditing
                         ? "A job's dataset cannot be changed. Create a new job for a different dataset."
                         : "The dataset decides which log records the job ships.")
                }

                Section {
                    TextField("Destination", text: $destination)
                        .font(.callout.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .lineLimit(1...3)
                    Button {
                        Task { await validate() }
                    } label: {
                        HStack {
                            Label("Check destination", systemImage: "checkmark.seal")
                            Spacer()
                            if isValidating { ProgressView() }
                        }
                    }
                    .disabled(isValidating || destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let validationMessage {
                        Text(validationMessage)
                            .font(.caption)
                            .foregroundStyle(validationPassed ? .green : .red)
                    }
                } header: {
                    Text("Destination")
                } footer: {
                    Text("A URL Cloudflare writes to, such as r2://bucket/path?account-id=…&access-key-id=…&secret-access-key=…. Create the R2 API token in the dashboard first.")
                }

                Section {
                    TextField("Filter (optional)", text: $filter)
                        .font(.callout.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .lineLimit(1...3)
                } footer: {
                    Text("A Cloudflare log filter expression. Leave it empty to ship every record in the dataset.")
                }

                Section {
                    Toggle("Enabled", isOn: $enabled)
                } footer: {
                    Text("Disabled jobs keep their settings and ship nothing.")
                }
            }
            .navigationTitle(isEditing ? "Edit Job" : "New Job")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Save").fontWeight(.semibold) }
                    }
                    .disabled(!isValid || isSaving)
                }
            }
            .task { fill() }
            .errorAlert($errorMessage)
        }
    }

    private var datasetOptions: [String] {
        datasets.contains(dataset) ? datasets : [dataset] + datasets
    }

    private var isValid: Bool {
        !destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func fill() {
        guard let job else { return }
        name = job.name ?? ""
        dataset = job.dataset ?? "http_requests"
        destination = job.destinationConf ?? ""
        filter = job.filter ?? ""
        enabled = job.enabled ?? true
    }

    private func validate() async {
        isValidating = true
        defer { isValidating = false }
        do {
            let valid: Bool = try await CFClient.shared.post(
                "accounts/\(accountID)/logpush/validate/destination/exists",
                json: ["destination_conf": destination.trimmingCharacters(in: .whitespacesAndNewlines)]
            )
            validationPassed = valid
            validationMessage = valid
                ? "Cloudflare can write to this destination."
                : "That destination is not reachable with these credentials."
        } catch {
            validationPassed = false
            validationMessage = error.localizedDescription
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }

        let conf = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedFilter = filter.trimmingCharacters(in: .whitespacesAndNewlines)

        var payload: [String: Any] = [
            "enabled": enabled,
            "destination_conf": conf
        ]
        if !trimmedName.isEmpty { payload["name"] = trimmedName }
        if !trimmedFilter.isEmpty { payload["filter"] = trimmedFilter }

        do {
            if let job {
                let _: CFLogpushJob = try await CFClient.shared.put(
                    "accounts/\(accountID)/logpush/jobs/\(job.id)",
                    json: payload
                )
            } else {
                payload["dataset"] = dataset
                let _: CFLogpushJob = try await CFClient.shared.post(
                    "accounts/\(accountID)/logpush/jobs",
                    json: payload
                )
            }
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct AuditLogsView: View {
    enum Range: String, CaseIterable, Identifiable {
        case day, week, month

        var id: String { rawValue }

        var title: String {
            switch self {
            case .day: return "24h"
            case .week: return "7d"
            case .month: return "30d"
            }
        }

        var seconds: TimeInterval {
            switch self {
            case .day: return 86_400
            case .week: return 7 * 86_400
            case .month: return 30 * 86_400
            }
        }
    }

    @Environment(AppState.self) private var app
    @State private var range: Range = .week
    @State private var entries: [CFAuditLog] = []
    @State private var isLoading = true
    @State private var loadError: String?

    var body: some View {
        Group {
            if isLoading && entries.isEmpty {
                LoadingStateView(label: "Loading audit logs…")
            } else if let loadError, entries.isEmpty {
                ErrorStateView(message: loadError) { Task { await load() } }
            } else if entries.isEmpty {
                EmptyStateView(
                    title: "No audit entries",
                    message: "Nothing account members changed in the last \(range.title).",
                    systemImage: "list.bullet.rectangle"
                )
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
                        Text("\(entries.count) entries, newest first, from the last \(range.title).")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Audit logs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(Range.allCases) { option in
                        Button {
                            range = option
                            Task { await load() }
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
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        isLoading = entries.isEmpty
        let now = Date()
        do {
            entries = try await CFClient.shared.list(
                "accounts/\(app.accountID ?? "")/audit_logs",
                query: [
                    URLQueryItem(name: "direction", value: "desc"),
                    URLQueryItem(name: "since", value: CFDate.rfc3339(now.addingTimeInterval(-range.seconds))),
                    URLQueryItem(name: "before", value: CFDate.rfc3339(now))
                ],
                perPage: 50,
                maxPages: 4
            )
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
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
