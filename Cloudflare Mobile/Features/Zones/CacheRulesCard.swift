//
//  CacheRulesCard.swift
//  Cloudflare Mobile
//
//  Cache rules inside the zone's Cache screen.
//

import SwiftUI

struct CacheRuleEditorTarget: Identifiable {
    let id = UUID()
    var draft: CacheRuleDraft
}

struct CacheRulesCard: View {
    let zone: CFZone

    @State private var rules: [CFRule] = []
    @State private var rulesetID: String?
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var isWorking = false
    @State private var editorTarget: CacheRuleEditorTarget?
    @State private var pendingDelete: CFRule?
    @State private var errorMessage: String?

    private var service: CacheRulesService { CacheRulesService(zoneID: zone.id) }

    var body: some View {
        SectionCard(title: "Cache rules", subtitle: "Evaluated in order before a request reaches the cache") {
            VStack(alignment: .leading, spacing: 12) {
                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Reading rules…")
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
                         ? "No cache rules yet. The first rule you add creates this zone's cache ruleset."
                         : "This zone's cache ruleset has no rules yet.")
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
                    editorTarget = CacheRuleEditorTarget(draft: CacheRuleDraft(zoneName: zone.name))
                } label: {
                    Label("New rule", systemImage: "plus.circle")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.cfOrange)
                .disabled(isWorking || isLoading)
            }
        }
        .task { await load() }
        .sheet(item: $editorTarget) { target in
            CacheRuleEditorView(zone: zone, rulesetID: rulesetID, draft: target.draft) {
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

    private func ruleRow(_ rule: CFRule, index: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                editorTarget = CacheRuleEditorTarget(draft: CacheRuleDraft(rule: rule))
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(rule.description?.isEmpty == false ? rule.description! : "Untitled rule")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(CacheRuleDraft(rule: rule).summary)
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
                        editorTarget = CacheRuleEditorTarget(draft: CacheRuleDraft(rule: rule))
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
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
            let snapshot = try await service.load()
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

struct CacheRuleEditorView: View {
    let zone: CFZone
    let rulesetID: String?
    @State var draft: CacheRuleDraft
    var onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                    Picker("Cache setting", selection: $draft.setting) {
                        ForEach(CacheRuleSetting.allCases) { setting in
                            Text(setting.title).tag(setting)
                        }
                    }
                    if draft.setting != .bypass {
                        TextField("Edge TTL in seconds", text: $draft.edgeTTL)
                            .keyboardType(.numberPad)
                    }
                } footer: {
                    Text(footerText)
                }

                Section {
                    TextEditor(text: $draft.expression)
                        .font(.callout.monospaced())
                        .frame(minHeight: 110)
                } header: {
                    Text("Expression")
                } footer: {
                    Text("Example: (starts_with(http.request.uri.path, \"/assets/\")) or (http.request.uri.path.extension in {\"css\" \"js\"})")
                }

                Section {
                    Toggle("Enabled", isOn: $draft.enabled)
                } footer: {
                    Text("Disabled rules stay in the list and are skipped during evaluation.")
                }
            }
            .navigationTitle(draft.isEditing ? "Edit Cache Rule" : "New Cache Rule")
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

    private var footerText: String {
        switch draft.setting {
        case .bypass:
            return "Matching requests never touch the cache."
        case .origin:
            return draft.edgeTTL.trimmingCharacters(in: .whitespaces).isEmpty
                ? "Responses are cached using the origin's own TTL headers."
                : "A TTL here overrides the origin's cache headers at the edge. Leave it empty to respect them."
        case .everything:
            return draft.edgeTTL.trimmingCharacters(in: .whitespaces).isEmpty
                ? "Everything matching is cache eligible; the origin TTL still applies."
                : "Responses are cached at the edge for this many seconds, whatever the origin says."
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let service = CacheRulesService(zoneID: zone.id)

        do {
            if let ruleID = draft.ruleID {
                guard let rulesetID else {
                    throw CFError.decoding("This rule's ruleset could not be identified. Pull to refresh and try again.")
                }
                let _: CFRule = try await service.updateRule(rulesetID: rulesetID, ruleID: ruleID, draft: draft)
            } else if let rulesetID {
                let _: CFRule = try await service.createRule(rulesetID: rulesetID, draft: draft)
            } else {
                let _: CFRuleset = try await service.createRuleset(draft: draft)
            }
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
