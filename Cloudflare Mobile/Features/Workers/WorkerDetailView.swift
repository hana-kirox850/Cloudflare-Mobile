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
    @State private var settings: CFWorkerScriptSettings?
    @State private var scriptSettings: CFWorkerSettings?
    @State private var isImporting = false
    @State private var isUploading = false
    @State private var isPatchingSettings = false
    @State private var notice: String?
    @State private var errorMessage: String?
    @State private var confirmsDeleteScript = false
    @State private var sectionRevision = 0
    @State private var versionsRevision = 0
    @State private var showsCronEditor = false

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        List {
            Section {
                KeyValueRow(label: "Modified", value: CFDate.relative(script.modifiedOn))
                KeyValueRow(label: "Created", value: CFDate.relative(script.createdOn))
                if let usage = script.usageModel {
                    KeyValueRow(label: "Usage model", value: usage)
                }
                KeyValueRow(label: "Compatibility date", value: scriptSettings?.compatibilityDate ?? "—")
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
                    WorkerAnalyticsView(scriptName: script.id)
                } label: {
                    Label("Analytics", systemImage: "chart.bar.xaxis")
                }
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

            Section {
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
                Button {
                    showsCronEditor = true
                } label: {
                    Label("Edit cron triggers", systemImage: "clock.badge.checkmark")
                }
            } header: {
                Text("Cron triggers")
            } footer: {
                Text("Cloudflare invokes the script on these schedules, in UTC.")
            }

            Section {
                WorkerVersionsSection(scriptName: script.id, revision: versionsRevision)
            } header: {
                Text("Versions")
            } footer: {
                Text("Uploads from this screen create a new version. Traffic is split in Deployments below.")
            }

            Section {
                WorkerDeploymentsSection(scriptName: script.id, revision: sectionRevision) {
                    versionsRevision += 1
                }
            } header: {
                Text("Deployments")
            } footer: {
                Text("A deployment sends a share of requests to each version. Rolling back re-applies the previous split.")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { settings?.logpush ?? false },
                    set: { value in Task { await setLogpush(value) } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Logpush")
                        Text("Forward this script's logs to the account's Logpush jobs.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(settings == nil || isPatchingSettings)
                NavigationLink {
                    LogpushView()
                } label: {
                    Label("Logpush jobs", systemImage: "arrow.up.forward.app")
                }
            } header: {
                Text("Logs")
            } footer: {
                Text(settings == nil
                     ? "Cloudflare did not return this script's settings."
                     : "Logpush needs at least one Workers dataset job on the account to deliver anything.")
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
            versionsRevision += 1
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
        .sheet(isPresented: $showsCronEditor) {
            WorkerCronEditorView(
                scriptName: script.id,
                existing: schedules.map(\.cron).compactMap { $0 }
            ) {
                Task { await load() }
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
        settings = try? await CFClient.shared.get("accounts/\(accountID)/workers/scripts/\(script.id)/script-settings")
        scriptSettings = try? await CFClient.shared.get("accounts/\(accountID)/workers/scripts/\(script.id)/settings")
    }

    private func setLogpush(_ enabled: Bool) async {
        isPatchingSettings = true
        defer { isPatchingSettings = false }
        do {
            let _: CFJSONValue = try await CFClient.shared.patch(
                "accounts/\(accountID)/workers/scripts/\(script.id)/script-settings",
                json: ["logpush": enabled]
            )
            await load()
        } catch {
            errorMessage = error.localizedDescription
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
            // Keep the script's compatibility date: uploading with a different one
            // silently changes how the Worker's runtime behaves.
            let metadata: [String: Any] = [
                "main_module": filename,
                "compatibility_date": scriptSettings?.compatibilityDate ?? "2024-11-01"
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
            sectionRevision += 1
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

// MARK: - Cron editor

struct WorkerCronEditorView: View {
    let scriptName: String
    let existing: [String]
    var onSaved: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .font(.callout.monospaced())
                        .frame(minHeight: 160)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Cron expressions")
                } footer: {
                    Text("One expression per line, in UTC. For example, */5 * * * * runs every five minutes. Leaving it empty removes every trigger on this script.")
                }

                Section {
                    ForEach(Self.examples, id: \.self) { example in
                        Button(example) {
                            append(example)
                        }
                        .font(.callout.monospaced())
                    }
                } header: {
                    Text("Add an example")
                }
            }
            .navigationTitle("Cron Triggers")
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
                    .disabled(isSaving)
                }
            }
            .task {
                if text.isEmpty { text = existing.joined(separator: "\n") }
            }
            .errorAlert($errorMessage)
        }
    }

    private static let examples = [
        "*/5 * * * *",
        "0 * * * *",
        "0 3 * * *"
    ]

    private func append(_ expression: String) {
        text = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? expression
            : text + "\n" + expression
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }

        let crons = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var seen = Set<String>()
        for cron in crons where seen.insert(cron).inserted == false {
            errorMessage = "\(cron) is listed twice."
            return
        }

        do {
            let _: CFJSONValue = try await CFClient.shared.put(
                "accounts/\(accountID)/workers/scripts/\(scriptName)/schedules",
                json: ["crons": crons.map { ["cron": $0] }]
            )
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
