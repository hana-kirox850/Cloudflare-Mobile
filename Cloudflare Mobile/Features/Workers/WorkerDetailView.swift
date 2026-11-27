//
//  WorkerDetailView.swift
//  Cloudflare Mobile
//

import SwiftUI
import UniformTypeIdentifiers

struct WorkerDetailView: View {
    let script: CFWorkerScript

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var schedules: [CFWorkerSchedules.Schedule] = []
    @State private var deployments: [CFWorkerDeployments.Deployment] = []
    @State private var isImporting = false
    @State private var isUploading = false
    @State private var notice: String?
    @State private var errorMessage: String?
    @State private var confirmsDeleteScript = false
    @State private var sectionRevision = 0

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        List {
            Section {
                KeyValueRow(label: "Modified", value: CFDate.relative(script.modifiedOn))
                KeyValueRow(label: "Created", value: CFDate.relative(script.createdOn))
                if let usage = script.usageModel {
                    KeyValueRow(label: "Usage model", value: usage)
                }
            } header: {
                Text("Script")
            }

            Section {
                Button {
                    isImporting = true
                } label: {
                    HStack {
                        Label("Upload code…", systemImage: "arrow.up.doc")
                        Spacer()
                        if isUploading { ProgressView() }
                    }
                }
                .disabled(isUploading)
                NavigationLink {
                    WorkerTailView(scriptName: script.id)
                } label: {
                    Label("Live logs (tail)", systemImage: "text.alignleft")
                }
            } header: {
                Text("Deploy")
            } footer: {
                Text("Upload a JavaScript or ES module file. Bindings and routes are managed below.")
            }

            Section {
                WorkerBindingsSection(scriptName: script.id, revision: sectionRevision)
            } header: {
                Text("Bindings")
            } footer: {
                Text("Environments, plain-text variables and secrets are shown together. Secret values are write-only.")
            }

            WorkerRoutesSections(scriptName: script.id, revision: sectionRevision)

            Section("Cron triggers") {
                if schedules.isEmpty {
                    Text("No scheduled triggers.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(schedules.map(\.cron).compactMap { $0 }, id: \.self) { cron in
                        Text(cron)
                            .font(.subheadline.monospaced())
                    }
                }
            }

            Section("Deployments") {
                if deployments.isEmpty {
                    Text("No deployment history returned for this script.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(deployments.prefix(8)) { deployment in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(deployment.source ?? "deployment")
                                .font(.subheadline.weight(.medium))
                            Text(CFDate.relative(deployment.createdOn))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let versions = deployment.versions, !versions.isEmpty {
                                Text(versions.compactMap { version in
                                    guard let percentage = version.percentage else { return nil }
                                    return "\(Int(percentage))% \(version.versionId?.prefix(8) ?? "")"
                                }.joined(separator: " · "))
                                .font(.caption2.monospaced())
                                .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            }

            Section {
                if let notice {
                    Label(notice, systemImage: "checkmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
                Button("Delete Worker", role: .destructive) {
                    confirmsDeleteScript = true
                }
                DashboardLinkRow(
                    title: "Open this Worker in the dashboard",
                    url: DashboardLink.account(accountID, path: "/workers/services/view/\(script.id)/production")
                )
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(script.id)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable {
            sectionRevision += 1
            await load()
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.plainText, .sourceCode, .data], allowsMultipleSelection: false) { result in
            switch result {
            case let .success(urls):
                if let url = urls.first { Task { await upload(from: url) } }
            case let .failure(error):
                errorMessage = error.localizedDescription
            }
        }
        .confirmationDialog("Delete this Worker?", isPresented: $confirmsDeleteScript) {
            Button("Delete \(script.id)", role: .destructive) {
                Task { await deleteScript() }
            }
        } message: {
            Text("Routes bound to this script stop running. This cannot be undone.")
        }
        .errorAlert($errorMessage)
    }

    private func load() async {
        if let schedule: CFWorkerSchedules = try? await CFClient.shared.get("accounts/\(accountID)/workers/scripts/\(script.id)/schedules") {
            schedules = schedule.schedules ?? []
        }
        if let deploymentList: CFWorkerDeployments = try? await CFClient.shared.get("accounts/\(accountID)/workers/scripts/\(script.id)/deployments") {
            deployments = deploymentList.deployments ?? []
        }
    }

    private func upload(from url: URL) async {
        isUploading = true
        defer { isUploading = false }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        do {
            let content = try Data(contentsOf: url)
            let filename = url.lastPathComponent
            let metadata: [String: Any] = [
                "main_module": filename,
                "compatibility_date": "2024-11-01"
            ]
            let metadataData = try JSONSerialization.data(withJSONObject: metadata)

            var body = MultipartBody()
            body.addPart(name: "metadata", filename: nil, contentType: "application/json", content: metadataData)
            body.addPart(name: filename, filename: filename, contentType: "application/javascript+module", content: content)

            let _: CFIdentifier = try await CFClient.shared.upload(
                .put,
                "accounts/\(accountID)/workers/scripts/\(script.id)",
                body: body.finalized(),
                boundary: body.boundary
            )
            notice = "Uploaded \(filename)."
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteScript() async {
        do {
            let _: CFIdentifier = try await CFClient.shared.delete("accounts/\(accountID)/workers/scripts/\(script.id)")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
