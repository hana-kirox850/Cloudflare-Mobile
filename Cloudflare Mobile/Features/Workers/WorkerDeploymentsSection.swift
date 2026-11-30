//
//  WorkerDeploymentsSection.swift
//  Cloudflare Mobile
//
//  The current deployment, a two-version traffic split and a one-tap rollback.
//

import SwiftUI

struct WorkerDeploymentsSection: View {
    let scriptName: String
    /// Bumped by the screen's pull to refresh, so deployments reload with it.
    let revision: Int
    /// Called after a deployment changes, so the versions list can reload.
    var onChanged: () -> Void = {}

    @Environment(AppState.self) private var app

    @State private var deployments: [CFWorkerDeployments.Deployment] = []
    @State private var versions: [CFWorkerVersion] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var isWorking = false
    @State private var showsEditor = false
    @State private var editorSeed: [String: Double] = [:]
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }
    private var current: CFWorkerDeployments.Deployment? { deployments.first }
    private var previous: CFWorkerDeployments.Deployment? { deployments.dropFirst().first }

    var body: some View {
        Group {
            if isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Reading deployments…")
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
            } else {
                if let current {
                    currentSummary(current)

                    Button {
                        seedEditor(from: current)
                    } label: {
                        Label("Edit traffic split…", systemImage: "slider.horizontal.3")
                    }
                    .disabled(isWorking || versions.isEmpty)

                    if let previous {
                        Button {
                            Task { await rollBack(to: previous) }
                        } label: {
                            HStack {
                                Label("Roll back to the previous deployment", systemImage: "arrow.uturn.backward")
                                Spacer()
                                if isWorking { ProgressView() }
                            }
                        }
                        .disabled(isWorking)
                    }
                } else {
                    Text("Nothing is deployed yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Button {
                        seedEditor(from: nil)
                    } label: {
                        Label("Deploy a version…", systemImage: "arrow.up.circle")
                    }
                    .disabled(isWorking || versions.isEmpty)
                }

                if versions.isEmpty {
                    Text("Cloudflare returned no versions for this script, so a split cannot be set from here.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task { await load() }
        .onChange(of: revision) { _, _ in
            Task { await load() }
        }
        .sheet(isPresented: $showsEditor) {
            WorkerDeploymentEditorView(
                scriptName: scriptName,
                versions: versions,
                initialSplit: editorSeed
            ) {
                onChanged()
                Task { await load() }
            }
        }
        .errorAlert($errorMessage)
    }

    private func currentSummary(_ deployment: CFWorkerDeployments.Deployment) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(splitLabel(deployment))
                .font(.subheadline.weight(.medium))
            HStack(spacing: 6) {
                Text("deployed \(CFDate.relative(deployment.createdOn))")
                if let source = deployment.source, !source.isEmpty {
                    Text("· \(source)")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func splitLabel(_ deployment: CFWorkerDeployments.Deployment) -> String {
        let parts = (deployment.versions ?? []).compactMap { version -> String? in
            guard let id = version.versionId, let percentage = version.percentage else { return nil }
            return "Version \(versionNumber(for: id)) · \(Int(percentage.rounded()))%"
        }
        return parts.isEmpty ? "Current deployment" : parts.joined(separator: "  ·  ")
    }

    private func versionNumber(for id: String) -> String {
        if let match = versions.first(where: { $0.id == id }) {
            return match.number.map(String.init) ?? String(id.prefix(8))
        }
        return String(id.prefix(8))
    }

    private func seedEditor(from deployment: CFWorkerDeployments.Deployment?) {
        var seed: [String: Double] = [:]
        for version in deployment?.versions ?? [] {
            if let id = version.versionId, let percentage = version.percentage {
                seed[id] = percentage
            }
        }
        editorSeed = seed
        showsEditor = true
    }

    // MARK: - Actions

    private func load() async {
        do {
            let list: CFWorkerDeployments = try await CFClient.shared.get(
                "accounts/\(accountID)/workers/scripts/\(scriptName)/deployments"
            )
            deployments = (list.deployments ?? []).sorted { left, right in
                (CFDate.parse(left.createdOn) ?? .distantPast) > (CFDate.parse(right.createdOn) ?? .distantPast)
            }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }

        if let versionList: CFWorkerVersionList = try? await CFClient.shared.get(
            "accounts/\(accountID)/workers/scripts/\(scriptName)/versions"
        ) {
            versions = versionList.items
        }

        isLoading = false
    }

    private func rollBack(to deployment: CFWorkerDeployments.Deployment) async {
        let payload = (deployment.versions ?? []).compactMap { version -> [String: Any]? in
            guard let id = version.versionId, let percentage = version.percentage else { return nil }
            return ["version_id": id, "percentage": Int(percentage.rounded())]
        }
        guard !payload.isEmpty else {
            errorMessage = "That deployment carries no versions to restore."
            return
        }

        isWorking = true
        defer { isWorking = false }
        do {
            let _: CFJSONValue = try await CFClient.shared.post(
                "accounts/\(accountID)/workers/scripts/\(scriptName)/deployments",
                json: ["strategy": "percentage", "versions": payload]
            )
            await load()
            onChanged()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Editor

struct WorkerDeploymentEditorView: View {
    let scriptName: String
    let versions: [CFWorkerVersion]
    let initialSplit: [String: Double]
    var onSaved: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var primaryID = ""
    @State private var secondaryID = ""
    @State private var primaryShare = 100.0
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Version", selection: $primaryID) {
                        ForEach(versions) { version in
                            Text(label(for: version)).tag(version.id)
                        }
                    }
                    Picker("Second version", selection: $secondaryID) {
                        Text("None — send everything to the first").tag("")
                        ForEach(versions) { version in
                            Text(label(for: version)).tag(version.id)
                        }
                    }
                } header: {
                    Text("Versions")
                } footer: {
                    Text("Pick one version to serve every request, or two to split traffic between them.")
                }

                if hasSecondary {
                    Section {
                        HStack {
                            Text("Version \(number(for: primaryID)) · \(Int(primaryShare))%")
                            Spacer()
                            Text("Version \(number(for: secondaryID)) · \(Int(100 - primaryShare))%")
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption.monospacedDigit())

                        Slider(value: $primaryShare, in: 5...95, step: 5)

                        Text("Requests are routed by percentage as they arrive, so a visitor can reach either version.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } header: {
                        Text("Traffic split")
                    }
                } else if !primaryID.isEmpty {
                    Section {
                        Text("100% of traffic goes to version \(number(for: primaryID)).")
                            .font(.callout)
                    } header: {
                        Text("Traffic split")
                    }
                }

                if versions.isEmpty {
                    Section {
                        Text("This script returned no versions, so there is nothing to deploy.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if secondaryID == primaryID, hasSecondary {
                    Section {
                        Text("The two versions have to be different.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Traffic Split")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Deploy").fontWeight(.semibold) }
                    }
                    .disabled(!canSave || isSaving)
                }
            }
            .task { fill() }
            .errorAlert($errorMessage)
        }
    }

    private var hasSecondary: Bool {
        !secondaryID.isEmpty && secondaryID != primaryID
    }

    private var canSave: Bool {
        !primaryID.isEmpty && (secondaryID.isEmpty || secondaryID != primaryID)
    }

    private func label(for version: CFWorkerVersion) -> String {
        "Version \(version.number.map(String.init) ?? "—")"
    }

    private func number(for id: String) -> String {
        if let match = versions.first(where: { $0.id == id }) {
            return match.number.map(String.init) ?? String(id.prefix(8))
        }
        return String(id.prefix(8))
    }

    private func fill() {
        guard primaryID.isEmpty else { return }
        let ordered = initialSplit.sorted { $0.value > $1.value }
        if let first = ordered.first {
            primaryID = first.key
            primaryShare = min(95, max(5, first.value))
            if ordered.count > 1 {
                secondaryID = ordered[1].key
            }
        } else if let newest = versions.first {
            primaryID = newest.id
            primaryShare = 100
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }

        var payload: [[String: Any]] = []
        if hasSecondary {
            let share = Int(primaryShare.rounded())
            payload = [
                ["version_id": primaryID, "percentage": share],
                ["version_id": secondaryID, "percentage": 100 - share]
            ]
        } else {
            payload = [["version_id": primaryID, "percentage": 100]]
        }

        do {
            let _: CFJSONValue = try await CFClient.shared.post(
                "accounts/\(accountID)/workers/scripts/\(scriptName)/deployments",
                json: ["strategy": "percentage", "versions": payload]
            )
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
