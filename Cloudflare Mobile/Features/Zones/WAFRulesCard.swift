//
//  WAFRulesCard.swift
//  Cloudflare Mobile
//
//  Custom WAF rules inside the zone's Security screen.
//

import SwiftUI

struct WAFRuleEditorTarget: Identifiable {
    let id = UUID()
    var draft: WAFCustomRuleDraft
}

struct WAFActionBadge: View {
    let action: String?

    private var tint: Color {
        switch (action ?? "").lowercased() {
        case "block": return .red
        case "managed_challenge", "js_challenge", "challenge": return .orange
        case "log": return .blue
        case "skip": return .gray
        case "allow": return .green
        default: return .gray
        }
    }

    var body: some View {
        Text(WAFActionCatalog.title(for: action))
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint)
    }
}

struct WAFRulesCard: View {
    let zone: CFZone
    var refreshToken: Int = 0

    @State private var rulesetID: String?
    @State private var rules: [CFRule] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var isWorking = false
    @State private var editorTarget: WAFRuleEditorTarget?
    @State private var pendingDelete: CFRule?
    @State private var errorMessage: String?

    private var service: WAFService { WAFService(zoneID: zone.id) }

    var body: some View {
        SectionCard(title: "Custom rules", subtitle: subtitle) {
            VStack(alignment: .leading, spacing: 12) {
                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Reading custom rules…")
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
                    Text(rulesetID == nil
                         ? "No custom rules yet. The first rule you add creates this zone's custom ruleset."
                         : "This zone's custom ruleset has no rules yet.")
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
                    editorTarget = WAFRuleEditorTarget(draft: WAFCustomRuleDraft())
                } label: {
                    Label("New custom rule", systemImage: "plus.circle")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.cfOrange)
                .disabled(isWorking || isLoading)
            }
        }
        .task(id: refreshToken) { await load() }
        .sheet(item: $editorTarget) { target in
            WAFRuleEditorView(zone: zone, rulesetID: rulesetID, draft: target.draft) {
                Task { await load() }
            }
        }
        .confirmationDialog(
            "Delete this rule?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { rule in
            Button("Delete \(rule.description ?? "rule")", role: .destructive) {
                Task { await delete(rule) }
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { rule in
            Text((rule.expression ?? "") + "\n\nRequests stop matching this rule immediately.")
        }
        .errorAlert($errorMessage)
    }

    private var subtitle: String {
        if isLoading || rules.isEmpty { return "Evaluated in order before the managed rules" }
        return "\(rules.count) rule\(rules.count == 1 ? "" : "s") · evaluated in the order shown"
    }

    private func ruleRow(_ rule: CFRule, index: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                editorTarget = WAFRuleEditorTarget(draft: WAFCustomRuleDraft(rule: rule))
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        WAFActionBadge(action: rule.action)
                        Text(rule.description?.isEmpty == false ? rule.description! : "Untitled rule")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Text(WAFCustomRuleDraft(rule: rule).summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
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
                        editorTarget = WAFRuleEditorTarget(draft: WAFCustomRuleDraft(rule: rule))
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    Button {
                        Task { await duplicate(rule) }
                    } label: {
                        Label("Duplicate", systemImage: "plus.square.on.square")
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
            let snapshot = try await service.loadCustomRules()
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

    private func duplicate(_ rule: CFRule) async {
        var draft = WAFCustomRuleDraft(rule: rule)
        draft.ruleID = nil
        draft.name = (draft.name.isEmpty ? "Rule" : draft.name) + " copy"
        draft.enabled = false

        isWorking = true
        defer { isWorking = false }
        do {
            try await service.saveCustomRule(rulesetID: rulesetID, draft: draft)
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

struct WAFRuleEditorView: View {
    let zone: CFZone
    let rulesetID: String?
    @State var draft: WAFCustomRuleDraft
    var onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let contentTypes = ["text/html", "application/json", "text/plain", "application/xml"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                    Picker("Action", selection: $draft.action) {
                        ForEach(actionOptions) { option in
                            Text(option.title).tag(option.id)
                        }
                    }
                } footer: {
                    Text(WAFActionCatalog.detail(for: draft.action))
                }

                if draft.action == "block" {
                    Section {
                        Toggle("Send a custom response", isOn: $draft.sendsResponse)
                        if draft.sendsResponse {
                            TextField("Status code", text: $draft.responseStatus)
                                .keyboardType(.numberPad)
                            Picker("Content type", selection: $draft.responseContentType) {
                                ForEach(contentTypes, id: \.self) { type in
                                    Text(type).tag(type)
                                }
                            }
                            TextEditor(text: $draft.responseBody)
                                .font(.callout.monospaced())
                                .frame(minHeight: 90)
                        }
                    } header: {
                        Text("Response")
                    } footer: {
                        Text(draft.sendsResponse
                             ? "The visitor gets this response instead of Cloudflare's block page."
                             : "Without a custom response the visitor gets Cloudflare's standard block page.")
                    }
                }

                if draft.action == "skip" {
                    Section {
                        Toggle("Skip the remaining custom rules", isOn: $draft.skipsRemainingCustomRules)
                        ForEach(WAFSkipPhaseCatalog.options) { phase in
                            Toggle(isOn: phaseBinding(phase.id)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(phase.title)
                                    Text(phase.detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        Text("Skip")
                    } footer: {
                        Text(draft.carriesHiddenSkipTargets
                             ? "This rule also skips targets chosen on the dashboard; those are kept as they are."
                             : "Pick at least one target, or the rule has nothing to skip.")
                    }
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
                    Text("Example: (http.request.uri.path contains \"/wp-login\") or ip.src in {203.0.113.0/24}")
                }

                Section {
                    Toggle("Enabled", isOn: $draft.enabled)
                } footer: {
                    Text("Disabled rules stay in the list and are skipped during evaluation.")
                }

                if WAFActionCatalog.isLegacy(draft.action) {
                    Section {
                        Text("Allow is a legacy action. Use Skip to stop evaluating specific WAF products for matching requests.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(draft.isEditing ? "Edit Custom Rule" : "New Custom Rule")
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

    private var actionOptions: [WAFActionOption] {
        if WAFActionCatalog.options.contains(where: { $0.id == draft.action }) {
            return WAFActionCatalog.options
        }
        if let match = WAFActionCatalog.legacy.first(where: { $0.id == draft.action }) {
            return [match] + WAFActionCatalog.options
        }
        return [
            WAFActionOption(id: draft.action, title: draft.action, detail: "This action was set outside the app.")
        ] + WAFActionCatalog.options
    }

    private func phaseBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { draft.skipPhases.contains(id) },
            set: { isOn in
                if isOn {
                    draft.skipPhases.insert(id)
                } else {
                    draft.skipPhases.remove(id)
                }
            }
        )
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await WAFService(zoneID: zone.id).saveCustomRule(rulesetID: rulesetID, draft: draft)
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
