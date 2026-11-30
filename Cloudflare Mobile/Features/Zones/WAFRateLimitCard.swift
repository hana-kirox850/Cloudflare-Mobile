//
//  WAFRateLimitCard.swift
//  Cloudflare Mobile
//
//  Rate limiting rules (phase http_ratelimit) inside the Security screen.
//

import SwiftUI

struct WAFRateLimitEditorTarget: Identifiable {
    let id = UUID()
    var draft: WAFRateLimitDraft
}

struct WAFRateLimitCard: View {
    let zone: CFZone
    var refreshToken: Int = 0

    @State private var rulesetID: String?
    @State private var rules: [CFRule] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var isWorking = false
    @State private var editorTarget: WAFRateLimitEditorTarget?
    @State private var pendingDelete: CFRule?
    @State private var errorMessage: String?

    private var service: WAFService { WAFService(zoneID: zone.id) }

    var body: some View {
        SectionCard(title: "Rate limiting rules", subtitle: subtitle) {
            VStack(alignment: .leading, spacing: 12) {
                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Reading rate limits…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else if let loadError {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(loadError)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Try again") {
                            Task { await load() }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                } else if rules.isEmpty {
                    Text("No rate limiting rules yet. The first rule you add creates this zone's rate limiting ruleset.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(rules.enumerated()), id: \.element.id) { item in
                            ruleRow(item.element, index: item.offset)
                            if item.offset < rules.count - 1 {
                                Divider()
                            }
                        }
                    }
                    .opacity(isWorking ? 0.6 : 1)
                }

                Button {
                    editorTarget = WAFRateLimitEditorTarget(draft: WAFRateLimitDraft())
                } label: {
                    Label("New rate limiting rule", systemImage: "plus.circle")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.cfOrange)
                .disabled(isWorking || isLoading)
            }
        }
        .task(id: refreshToken) { await load() }
        .sheet(item: $editorTarget) { target in
            WAFRateLimitEditorView(zone: zone, rulesetID: rulesetID, draft: target.draft) {
                Task { await load() }
            }
        }
        .confirmationDialog(
            "Delete this rate limiting rule?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { rule in
            Button("Delete \(rule.description ?? "rule")", role: .destructive) {
                Task { await delete(rule) }
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { rule in
            Text((rule.expression ?? "") + "\n\nRequests stop being counted against this limit immediately.")
        }
        .errorAlert($errorMessage)
    }

    private var subtitle: String {
        if isLoading || rules.isEmpty { return "Count requests over a period and act when they pass it" }
        return "\(rules.count) rule\(rules.count == 1 ? "" : "s") · evaluated in the order shown"
    }

    private func ruleRow(_ rule: CFRule, index: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                editorTarget = WAFRateLimitEditorTarget(draft: WAFRateLimitDraft(rule: rule))
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        WAFActionBadge(action: rule.action)
                        Text(rule.description?.isEmpty == false ? rule.description! : "Untitled rule")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Text(WAFRateLimitDraft(rule: rule).summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(rule.expression ?? "—")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(spacing: 6) {
                Toggle("", isOn: Binding(
                    get: { rule.enabled ?? true },
                    set: { value in Task { await setEnabled(rule, enabled: value) } }
                ))
                .labelsHidden()
                .disabled(isWorking)

                Menu {
                    Button {
                        editorTarget = WAFRateLimitEditorTarget(draft: WAFRateLimitDraft(rule: rule))
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    Divider()
                    Button {
                        Task { await move(index: index, by: -1) }
                    } label: {
                        Label("Move up", systemImage: "arrow.up")
                    }
                    .disabled(index == 0 || isWorking)
                    Button {
                        Task { await move(index: index, by: 1) }
                    } label: {
                        Label("Move down", systemImage: "arrow.down")
                    }
                    .disabled(index >= rules.count - 1 || isWorking)
                    Divider()
                    Button(role: .destructive) {
                        pendingDelete = rule
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 24)
                }
            }
        }
    }

    // MARK: - Actions

    private func load() async {
        do {
            let snapshot = try await service.loadRateLimitRules()
            rulesetID = snapshot.rulesetID
            rules = snapshot.rules
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func setEnabled(_ rule: CFRule, enabled: Bool) async {
        guard let rulesetID else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.setEnabled(rulesetID: rulesetID, ruleID: rule.id, enabled: enabled)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func move(index: Int, by offset: Int) async {
        guard let rulesetID else { return }
        let target = index + offset
        guard rules.indices.contains(index), rules.indices.contains(target) else { return }

        var updated = rules
        updated.swapAt(index, target)

        isWorking = true
        defer { isWorking = false }
        do {
            try await service.replaceRules(rulesetID: rulesetID, rules: updated)
            rules = updated
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ rule: CFRule) async {
        pendingDelete = nil
        guard let rulesetID else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.deleteRule(rulesetID: rulesetID, ruleID: rule.id)
            rules.removeAll { $0.id == rule.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Editor

struct WAFRateLimitEditorView: View {
    let zone: CFZone
    let rulesetID: String?
    @State var draft: WAFRateLimitDraft
    var onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                    Picker("Action", selection: $draft.action) {
                        ForEach(WAFRateLimitCatalog.actions) { option in
                            Text(option.title).tag(option.id)
                        }
                    }
                } footer: {
                    Text(WAFActionCatalog.detail(for: draft.action))
                }

                Section {
                    HStack {
                        TextField("Requests", text: $draft.requestsPerPeriod)
                            .keyboardType(.numberPad)
                        Picker("Per", selection: $draft.period) {
                            ForEach(WAFRateLimitCatalog.periods, id: \.self) { seconds in
                                Text(WAFDuration.short(seconds)).tag(seconds)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    Picker("Mitigation timeout", selection: $draft.mitigationTimeout) {
                        ForEach(WAFRateLimitCatalog.timeouts, id: \.self) { seconds in
                            Text(seconds == 0 ? "No timeout" : WAFDuration.short(seconds)).tag(seconds)
                        }
                    }
                } header: {
                    Text("Limit")
                } footer: {
                    Text("Visitors who send more than this many matching requests in the period get the action above, for the length of the timeout.")
                }

                Section {
                    ForEach(WAFRateLimitCatalog.characteristics) { option in
                        Toggle(isOn: characteristicBinding(option.id)) {
                            Text(option.title)
                        }
                    }
                } header: {
                    Text("Count by")
                } footer: {
                    Text("Requests are counted per combination of the fields you pick. Cloudflare always adds the data centre to the key.")
                }

                Section {
                    TextField("Counting expression (optional)", text: $draft.countingExpression)
                        .font(.callout.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .lineLimit(1...3)
                } footer: {
                    Text("Only requests matching this expression count toward the limit. Leave it empty to count every request the rule matches.")
                }

                Section {
                    TextEditor(text: $draft.expression)
                        .font(.callout.monospaced())
                        .frame(minHeight: 110)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Expression")
                } footer: {
                    Text("Example: (http.request.uri.path contains \"/api/login\")")
                }

                Section {
                    Toggle("Enabled", isOn: $draft.enabled)
                } footer: {
                    Text("Disabled rules stay in the list and count nothing.")
                }
            }
            .navigationTitle(draft.isEditing ? "Edit Rate Limit" : "New Rate Limit")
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
                    .disabled(!draft.isValid || isSaving)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private func characteristicBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { draft.characteristics.contains(id) },
            set: { isOn in
                if isOn {
                    draft.characteristics.insert(id)
                } else {
                    draft.characteristics.remove(id)
                }
            }
        )
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await WAFService(zoneID: zone.id).saveRateLimitRule(rulesetID: rulesetID, draft: draft)
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
