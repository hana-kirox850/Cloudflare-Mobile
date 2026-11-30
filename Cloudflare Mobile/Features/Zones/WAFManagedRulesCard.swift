//
//  WAFManagedRulesCard.swift
//  Cloudflare Mobile
//
//  Managed rulesets deployed to a zone (phase http_request_firewall_managed).
//

import SwiftUI

struct WAFManagedRulesCard: View {
    let zone: CFZone
    var refreshToken: Int = 0

    @State private var rulesetID: String?
    @State private var deployments: [WAFService.ManagedDeployment] = []
    @State private var names: [String: String] = [:]
    @State private var ruleCounts: [String: Int] = [:]
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var isWorking = false
    @State private var pendingRemove: WAFService.ManagedDeployment?
    @State private var showsDeploy = false
    @State private var errorMessage: String?

    private var service: WAFService { WAFService(zoneID: zone.id) }
    private var accountID: String { zone.account?.id ?? "" }

    var body: some View {
        SectionCard(title: "Managed rules", subtitle: subtitle) {
            VStack(alignment: .leading, spacing: 12) {
                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Reading managed rulesets…")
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
                } else if deployments.isEmpty {
                    Text("No managed ruleset is deployed to this zone. Deploy one to run Cloudflare's own rule sets.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(deployments) { deployment in
                            deploymentRow(deployment)
                            if deployment.id != deployments.last?.id {
                                Divider()
                            }
                        }
                    }
                    .opacity(isWorking ? 0.6 : 1)
                }

                Button {
                    showsDeploy = true
                } label: {
                    Label("Deploy managed ruleset", systemImage: "plus.circle")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.cfOrange)
                .disabled(isWorking || isLoading || accountID.isEmpty)

                if accountID.isEmpty {
                    Text("This zone's account could not be identified, so the account's managed rulesets cannot be listed.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task(id: refreshToken) { await load() }
        .sheet(isPresented: $showsDeploy) {
            WAFManagedDeployView(
                zone: zone,
                accountID: accountID,
                deployedIDs: Set(deployments.compactMap { $0.managedRulesetID })
            ) { option in
                Task { await deploy(option) }
            }
        }
        .confirmationDialog(
            "Remove this managed ruleset?",
            isPresented: Binding(get: { pendingRemove != nil }, set: { if !$0 { pendingRemove = nil } }),
            presenting: pendingRemove
        ) { deployment in
            Button("Remove deployment", role: .destructive) {
                Task { await remove(deployment) }
            }
            Button("Cancel", role: .cancel) { pendingRemove = nil }
        } message: { deployment in
            Text("\(displayName(deployment)) stops inspecting traffic for \(zone.name). You can deploy it again later.")
        }
        .errorAlert($errorMessage)
    }

    private var subtitle: String {
        if isLoading || deployments.isEmpty { return "Cloudflare and OWASP rule sets that run before custom rules act" }
        return "\(deployments.count) ruleset\(deployments.count == 1 ? "" : "s") deployed"
    }

    private func deploymentRow(_ deployment: WAFService.ManagedDeployment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(displayName(deployment))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(actionLabel(deployment))
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(actionTint(deployment).opacity(0.15), in: Capsule())
                        .foregroundStyle(actionTint(deployment))
                    if let count = ruleCount(deployment) {
                        Text("\(count) rules")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 6) {
                Toggle("", isOn: Binding(
                    get: { deployment.isEnabled },
                    set: { value in Task { await setEnabled(deployment, enabled: value) } }
                ))
                .labelsHidden()
                .disabled(isWorking)

                Menu {
                    Menu("Override action") {
                        Button {
                            Task { await setAction(deployment, action: nil) }
                        } label: {
                            if deployment.overrideAction == nil {
                                Label("Default", systemImage: "checkmark")
                            } else {
                                Text("Default")
                            }
                        }
                        ForEach(WAFManagedActionCatalog.options) { option in
                            Button {
                                Task { await setAction(deployment, action: option.id) }
                            } label: {
                                if deployment.overrideAction == option.id {
                                    Label(option.title, systemImage: "checkmark")
                                } else {
                                    Text(option.title)
                                }
                            }
                        }
                    }
                    Divider()
                    Button(role: .destructive) {
                        pendingRemove = deployment
                    } label: {
                        Label("Remove deployment", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 24)
                }
            }
        }
    }

    private func displayName(_ deployment: WAFService.ManagedDeployment) -> String {
        if let id = deployment.managedRulesetID, let name = names[id], !name.isEmpty {
            return name
        }
        return deployment.fallbackName
    }

    private func actionLabel(_ deployment: WAFService.ManagedDeployment) -> String {
        guard let action = deployment.overrideAction, !action.isEmpty else { return "Default action" }
        return WAFActionCatalog.title(for: action)
    }

    private func actionTint(_ deployment: WAFService.ManagedDeployment) -> Color {
        switch (deployment.overrideAction ?? "").lowercased() {
        case "block": return .red
        case "managed_challenge", "js_challenge", "challenge": return .orange
        case "log": return .blue
        default: return .gray
        }
    }

    private func ruleCount(_ deployment: WAFService.ManagedDeployment) -> Int? {
        guard let id = deployment.managedRulesetID else { return nil }
        return ruleCounts[id]
    }

    // MARK: - Actions

    private func load() async {
        do {
            let snapshot = try await service.managedDeployments()
            rulesetID = snapshot.rulesetID
            deployments = snapshot.deployments
            loadError = nil
            await loadNames()
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    /// Managed rulesets live on the account, so their names come from there.
    private func loadNames() async {
        guard !accountID.isEmpty else { return }
        guard let options = try? await service.accountManagedRulesets(accountID: accountID) else { return }
        var nameMap: [String: String] = [:]
        var countMap: [String: Int] = [:]
        for option in options {
            nameMap[option.id] = option.name
            if let count = option.ruleCount { countMap[option.id] = count }
        }
        names = nameMap
        ruleCounts = countMap
    }

    private func setEnabled(_ deployment: WAFService.ManagedDeployment, enabled: Bool) async {
        guard let rulesetID else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.setEnabled(rulesetID: rulesetID, ruleID: deployment.id, enabled: enabled)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func setAction(_ deployment: WAFService.ManagedDeployment, action: String?) async {
        guard let rulesetID else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.setManagedAction(rulesetID: rulesetID, deployment: deployment, action: action)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func remove(_ deployment: WAFService.ManagedDeployment) async {
        pendingRemove = nil
        guard let rulesetID else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.deleteRule(rulesetID: rulesetID, ruleID: deployment.id)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deploy(_ option: CFManagedRulesetOption) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.deployManaged(rulesetID: rulesetID, managed: option)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Deploy picker

struct WAFManagedDeployView: View {
    let zone: CFZone
    let accountID: String
    let deployedIDs: Set<String>
    var onPick: (CFManagedRulesetOption) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var options: [CFManagedRulesetOption] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Reading account rulesets…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else if let errorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Try again") {
                            Task { await load() }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                } else if available.isEmpty {
                    Text("Every managed ruleset on this account is already deployed to \(zone.name).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(available) { option in
                        Button {
                            onPick(option)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(option.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                if let detail = option.detail, !detail.isEmpty {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                if let count = option.ruleCount {
                                    Text("\(count) rules")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Deploy Managed Ruleset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    private var available: [CFManagedRulesetOption] {
        options.filter { !deployedIDs.contains($0.id) }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            options = try await WAFService(zoneID: zone.id).accountManagedRulesets(accountID: accountID)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
