//
//  SecurityView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct SecurityView: View {
    let zone: CFZone

    enum Segment: String, CaseIterable, Identifiable {
        case events, rules
        var id: String { rawValue }
        var title: String { self == .events ? "Events" : "WAF rules" }
    }

    @State private var segment: Segment = .events
    @State private var range: GQLRange = .day
    @State private var snapshot: SecuritySnapshot?
    @State private var analyticsError: String?

    @State private var rulesetID: String?
    @State private var rules: [CFRule] = []
    @State private var rulesLoading = true
    @State private var rulesError: String?
    @State private var showsRuleEditor = false
    @State private var actionError: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $segment) {
                ForEach(Segment.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            switch segment {
            case .events:
                eventsView
            case .rules:
                rulesView
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Security")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if segment == .events {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(GQLRange.allCases) { option in
                            Button {
                                range = option
                                Task { await loadAnalytics() }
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
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsRuleEditor = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(rulesetID == nil)
                }
            }
        }
        .task {
            await loadAnalytics()
            await loadRules()
        }
        .sheet(isPresented: $showsRuleEditor) {
            if let rulesetID {
                WARRuleEditorView(zone: zone, rulesetID: rulesetID) {
                    Task { await loadRules() }
                }
            }
        }
        .errorAlert($actionError)
    }

    // MARK: - Events

    @ViewBuilder
    private var eventsView: some View {
        if let analyticsError, snapshot == nil {
            ErrorStateView(message: analyticsError) {
                Task { await loadAnalytics() }
            }
        } else if let snapshot {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 10) {
                        StatTile(title: "Events", value: CFFormat.compact(snapshot.total), caption: "last \(range.title)")
                        StatTile(
                            title: "Mitigated",
                            value: CFFormat.compact(snapshot.blocked),
                            caption: snapshot.total > 0 ? CFFormat.percent(snapshot.blocked / snapshot.total) : "—",
                            tint: .red
                        )
                    }
                    SectionCard(title: "Events over time") {
                        if snapshot.series.isEmpty {
                            EmptyStateView(title: "No security events", message: "Nothing triggered a rule in this window.")
                        } else {
                            Sparkline(points: snapshot.series.map(\.value), tint: .red)
                        }
                    }
                    if !snapshot.byAction.isEmpty {
                        SectionCard(title: "By action") {
                            BarBreakdown(buckets: snapshot.byAction, tint: .red)
                        }
                    }
                    if !snapshot.topRules.isEmpty {
                        SectionCard(title: "Top rules") {
                            BarBreakdown(buckets: snapshot.topRules, tint: .orange, limit: 8)
                        }
                    }
                    SectionCard {
                        Text("Firewall events come from Cloudflare's adaptive event dataset; sampling may apply on high-traffic zones.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        DashboardLinkRow(title: "Full event log in the dashboard", url: DashboardLink.zone(zone, path: "/security/events"))
                    }
                }
                .padding(16)
            }
        } else {
            LoadingStateView(label: "Querying firewall events…")
        }
    }

    // MARK: - Rules

    @ViewBuilder
    private var rulesView: some View {
        if rulesLoading {
            LoadingStateView(label: "Reading WAF rulesets…")
        } else if let rulesError {
            ErrorStateView(message: rulesError) {
                Task { await loadRules() }
            }
        } else if rulesetID == nil {
            EmptyStateView(
                title: "No custom WAF ruleset",
                message: "This zone has no custom firewall rules entry point yet. Create one in the dashboard, then refresh.",
                systemImage: "shield"
            )
        } else {
            List {
                Section {
                    if rules.isEmpty {
                        Text("No custom rules yet.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(rules) { rule in
                            ruleRow(rule)
                        }
                        .onDelete { indexSet in
                            Task { await deleteRules(at: indexSet) }
                        }
                    }
                } header: {
                    Text("Custom rules")
                } footer: {
                    Text("Rules are evaluated in order. Toggling writes straight to the zone.")
                }

                Section {
                    DashboardLinkRow(title: "Managed rulesets and rate limiting", url: DashboardLink.zone(zone, path: "/security/waf"))
                }
            }
            .listStyle(.insetGrouped)
            .refreshable { await loadRules() }
        }
    }

    private func ruleRow(_ rule: CFRule) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text((rule.action ?? "block").replacingOccurrences(of: "_", with: " ").capitalized)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.cfOrange.opacity(0.15), in: Capsule())
                Text(rule.description?.isEmpty == false ? rule.description! : "Untitled rule")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { rule.enabled ?? false },
                    set: { newValue in Task { await toggle(rule, enabled: newValue) } }
                ))
                .labelsHidden()
            }
            Text(rule.expression ?? "—")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Actions

    private func loadAnalytics() async {
        do {
            snapshot = try await CFAnalytics.security(zoneID: zone.id, range: range)
            analyticsError = nil
        } catch {
            analyticsError = error.localizedDescription
        }
    }

    private func loadRules() async {
        rulesLoading = rules.isEmpty
        do {
            let rulesets: [CFRuleset] = try await CFClient.shared.get("zones/\(zone.id)/rulesets")
            if let entry = rulesets.first(where: { $0.phase == "http_request_firewall_custom" }) {
                rulesetID = entry.id
                let detail: CFRuleset = try await CFClient.shared.get("zones/\(zone.id)/rulesets/\(entry.id)")
                rules = detail.rules ?? []
            } else {
                rulesetID = nil
                rules = []
            }
            rulesError = nil
        } catch {
            rulesError = error.localizedDescription
        }
        rulesLoading = false
    }

    private func toggle(_ rule: CFRule, enabled: Bool) async {
        guard let rulesetID else { return }
        do {
            let _: CFRuleset = try await CFClient.shared.patch(
                "zones/\(zone.id)/rulesets/\(rulesetID)/rules/\(rule.id)",
                json: ["enabled": enabled]
            )
            await loadRules()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func deleteRules(at offsets: IndexSet) async {
        guard let rulesetID else { return }
        for index in offsets {
            let rule = rules[index]
            do {
                let _: CFIdentifier = try await CFClient.shared.delete("zones/\(zone.id)/rulesets/\(rulesetID)/rules/\(rule.id)")
            } catch {
                actionError = error.localizedDescription
            }
        }
        await loadRules()
    }
}

struct WARRuleEditorView: View {
    let zone: CFZone
    let rulesetID: String
    var onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var description = ""
    @State private var expression = ""
    @State private var action = "block"
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let actions = ["block", "managed_challenge", "js_challenge", "challenge", "log", "allow"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Rule") {
                    TextField("Description", text: $description)
                    Picker("Action", selection: $action) {
                        ForEach(actions, id: \.self) { name in
                            Text(name.replacingOccurrences(of: "_", with: " ").capitalized).tag(name)
                        }
                    }
                }
                Section {
                    TextEditor(text: $expression)
                        .font(.callout.monospaced())
                        .frame(minHeight: 110)
                } header: {
                    Text("Expression")
                } footer: {
                    Text("Example: (http.request.uri.path contains \"/wp-login\") or ip.src in {203.0.113.0/24}")
                }
            }
            .navigationTitle("New WAF Rule")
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
                    .disabled(expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let payload: [String: Any] = [
            "action": action,
            "expression": expression.trimmingCharacters(in: .whitespacesAndNewlines),
            "description": description,
            "enabled": true
        ]
        do {
            let _: CFRule = try await CFClient.shared.post("zones/\(zone.id)/rulesets/\(rulesetID)/rules", json: payload)
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
