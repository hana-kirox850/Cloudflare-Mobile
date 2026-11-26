//
//  AlertPolicies.swift
//  Cloudflare Mobile
//
//  Creating and editing notification policies.
//

import SwiftUI

struct AlertTypeOption: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
}

enum AlertTypeCatalog {
    static let options: [AlertTypeOption] = [
        AlertTypeOption(
            id: "http_alert_origin_error",
            title: "Origin errors",
            detail: "Your origin returns errors to Cloudflare's edge."
        ),
        AlertTypeOption(
            id: "health_check_status_notification",
            title: "Health checks",
            detail: "A load balancer health check changes state."
        ),
        AlertTypeOption(
            id: "usage_based_billing",
            title: "Usage-based billing",
            detail: "A usage-based product approaches its limit."
        ),
        AlertTypeOption(
            id: "waf_alert_l7",
            title: "WAF events",
            detail: "A spike in blocked or challenged requests."
        ),
        AlertTypeOption(
            id: "script_error",
            title: "Workers errors",
            detail: "A Worker logs an elevated error rate."
        )
    ]

    static func title(for identifier: String?) -> String {
        guard let identifier, !identifier.isEmpty else { return "Unknown alert" }
        if let match = options.first(where: { $0.id == identifier }) { return match.title }
        return identifier.replacingOccurrences(of: "_", with: " ").capitalized
    }
}

struct AlertPolicyEditorTarget: Identifiable {
    let id = UUID()
    var draft: AlertPolicyDraft
}

struct AlertPolicyDraft {
    var id: String?
    var name: String
    var alertType: String
    var description: String
    var enabled: Bool
    var emails: [String]
    var webhookIDs: [String]
    var filters: CFJSONValue?

    var isEditing: Bool { id != nil }

    init() {
        id = nil
        name = ""
        alertType = AlertTypeCatalog.options[0].id
        description = ""
        enabled = true
        emails = []
        webhookIDs = []
        filters = nil
    }

    init(policy: CFAlertPolicy) {
        id = policy.id
        name = policy.name ?? ""
        alertType = policy.alertType ?? AlertTypeCatalog.options[0].id
        description = policy.description ?? ""
        enabled = policy.enabled ?? true
        emails = policy.mechanisms?.email?.compactMap(\.id) ?? []
        webhookIDs = policy.mechanisms?.webhooks?.compactMap(\.id) ?? []
        filters = policy.filters
    }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!emails.isEmpty || !webhookIDs.isEmpty)
    }

    func payload() -> [String: Any] {
        var mechanisms: [String: Any] = [:]
        if !emails.isEmpty {
            mechanisms["email"] = emails.map { ["id": $0] }
        }
        if !webhookIDs.isEmpty {
            mechanisms["webhooks"] = webhookIDs.map { ["id": $0] }
        }

        var body: [String: Any] = [
            "name": name.trimmingCharacters(in: .whitespacesAndNewlines),
            "alert_type": alertType,
            "description": description,
            "enabled": enabled,
            "mechanisms": mechanisms
        ]
        if let filters {
            body["filters"] = filters.anyValue
        }
        return body
    }
}

struct AlertPolicyEditorView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var draft: AlertPolicyDraft
    @State private var emailText: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    let webhooks: [CFAlertDestination]
    var onSaved: () -> Void

    init(draft: AlertPolicyDraft, webhooks: [CFAlertDestination], onSaved: @escaping () -> Void) {
        _draft = State(initialValue: draft)
        _emailText = State(initialValue: draft.emails.joined(separator: ", "))
        self.webhooks = webhooks
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                    Picker("Alert type", selection: $draft.alertType) {
                        ForEach(typeOptions) { option in
                            Text(option.title).tag(option.id)
                        }
                    }
                    TextField("Description", text: $draft.description, axis: .vertical)
                        .lineLimit(1...3)
                } footer: {
                    if let option = typeOptions.first(where: { $0.id == draft.alertType }) {
                        Text(option.detail)
                    }
                }

                Section {
                    TextField("ops@example.com, oncall@example.com", text: $emailText, axis: .vertical)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .lineLimit(1...3)
                } header: {
                    Text("Email recipients")
                } footer: {
                    Text("Separate addresses with commas.")
                }

                Section {
                    if webhooks.isEmpty {
                        Text("No webhooks on this account yet. Create one in the dashboard, then pick it here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(webhooks) { hook in
                            Toggle(isOn: webhookBinding(hook.id)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hook.name ?? "Webhook")
                                    Text(hook.target)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Webhooks")
                } footer: {
                    Text("A policy needs at least one email recipient or webhook.")
                }

                Section {
                    Toggle("Enabled", isOn: $draft.enabled)
                } footer: {
                    Text("Paused policies stay in the list and send nothing.")
                }
            }
            .navigationTitle(draft.isEditing ? "Edit Policy" : "New Policy")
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
                    .disabled(!canSave)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private var typeOptions: [AlertTypeOption] {
        if draft.alertType.isEmpty || AlertTypeCatalog.options.contains(where: { $0.id == draft.alertType }) {
            return AlertTypeCatalog.options
        }
        return [AlertTypeOption(
            id: draft.alertType,
            title: AlertTypeCatalog.title(for: draft.alertType),
            detail: "Alert type set previously on the dashboard."
        )] + AlertTypeCatalog.options
    }

    private var parsedEmails: [String] {
        emailText
            .split(whereSeparator: { ",;\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.contains("@") }
    }

    private var canSave: Bool {
        guard !isSaving else { return false }
        var candidate = draft
        candidate.emails = parsedEmails
        return candidate.isValid
    }

    private func webhookBinding(_ identifier: String) -> Binding<Bool> {
        Binding(
            get: { draft.webhookIDs.contains(identifier) },
            set: { isOn in
                if isOn {
                    if !draft.webhookIDs.contains(identifier) {
                        draft.webhookIDs.append(identifier)
                    }
                } else {
                    draft.webhookIDs.removeAll { $0 == identifier }
                }
            }
        )
    }

    private func save() async {
        draft.emails = parsedEmails
        isSaving = true
        defer { isSaving = false }

        let accountID = app.accountID ?? ""
        do {
            if let policyID = draft.id {
                let _: CFAlertPolicy = try await CFClient.shared.put(
                    "accounts/\(accountID)/alerting/v3/policies/\(policyID)",
                    json: draft.payload()
                )
            } else {
                let _: CFAlertPolicy = try await CFClient.shared.post(
                    "accounts/\(accountID)/alerting/v3/policies",
                    json: draft.payload()
                )
            }
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
