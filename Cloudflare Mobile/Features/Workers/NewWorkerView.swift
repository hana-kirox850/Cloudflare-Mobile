//
//  NewWorkerView.swift
//  Cloudflare Mobile
//
//  Creates a Worker from a code file picked in Files.
//

import SwiftUI
import UniformTypeIdentifiers

struct NewWorkerView: View {
    /// Called with the new script once it exists. The second value carries a
    /// non-fatal problem, such as a cron trigger that could not be added.
    var onCreated: (CFWorkerScript, String?) -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var compatibilityDate = Date()
    @State private var cron = ""
    @State private var fileName: String?
    @State private var fileData: Data?
    @State private var isImporting = false
    @State private var isCreating = false
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Script name", text: $name)
                        .font(.callout.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    DatePicker(
                        "Compatibility date",
                        selection: $compatibilityDate,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                } header: {
                    Text("Worker")
                } footer: {
                    Text("Lowercase letters, numbers, dashes and underscores, up to 63 characters. The name becomes the script's id and part of its workers.dev address.")
                }

                Section {
                    Button {
                        isImporting = true
                    } label: {
                        Label(fileName == nil ? "Choose code file…" : "Replace code file…", systemImage: "doc.badge.plus")
                    }
                    if let fileName {
                        HStack(spacing: 10) {
                            Image(systemName: "doc.text")
                                .foregroundStyle(.secondary)
                            Text(fileName)
                                .font(.callout.monospaced())
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            if let fileData {
                                Text(CFFormat.bytes(Double(fileData.count)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Code")
                } footer: {
                    Text("A JavaScript or ES module file. It becomes the script's main module, so it has to export a default fetch handler.")
                }

                Section {
                    TextField("Optional, for example */5 * * * *", text: $cron)
                        .font(.callout.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Cron trigger")
                } footer: {
                    Text("Cloudflare calls the script on this schedule, in UTC. Leave it empty to add triggers later.")
                }

                if !trimmedName.isEmpty, !nameIsValid {
                    Section {
                        Text("The name can only use lowercase letters, numbers, dashes and underscores.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("New Worker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await create() }
                    } label: {
                        if isCreating { ProgressView() } else { Text("Create").fontWeight(.semibold) }
                    }
                    .disabled(!canCreate || isCreating)
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.sourceCode, .plainText, .data],
                allowsMultipleSelection: false
            ) { result in
                handle(result)
            }
            .errorAlert($errorMessage)
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var nameIsValid: Bool {
        trimmedName.range(of: "^[a-z0-9_-]{1,63}$", options: .regularExpression) != nil
    }

    private var canCreate: Bool {
        nameIsValid && fileName != nil && fileData != nil
    }

    /// Cloudflare wants the date as yyyy-MM-dd, independent of the device locale.
    private var compatibilityDateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: compatibilityDate)
    }

    private func handle(_ result: Result<[URL], Error>) {
        switch result {
        case let .success(urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                fileName = url.lastPathComponent
                fileData = data
            } catch {
                errorMessage = error.localizedDescription
            }
        case let .failure(error):
            errorMessage = error.localizedDescription
        }
    }

    private func create() async {
        guard let fileName, let fileData else { return }
        isCreating = true
        defer { isCreating = false }

        let scriptName = trimmedName
        let trimmedCron = cron.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            let metadata: [String: Any] = [
                "main_module": fileName,
                "compatibility_date": compatibilityDateText
            ]
            let metadataData = try JSONSerialization.data(withJSONObject: metadata)

            var body = MultipartBody()
            body.addPart(name: "metadata", filename: nil, contentType: "application/json", content: metadataData)
            body.addPart(name: fileName, filename: fileName, contentType: "application/javascript+module", content: fileData)

            let _: CFIdentifier = try await CFClient.shared.upload(
                .put,
                "accounts/\(accountID)/workers/scripts/\(scriptName)",
                body: body.finalized(),
                boundary: body.boundary
            )
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        // The script exists from here on, so a failing trigger must not undo it.
        var warning: String?
        if !trimmedCron.isEmpty {
            do {
                let _: CFJSONValue = try await CFClient.shared.put(
                    "accounts/\(accountID)/workers/scripts/\(scriptName)/schedules",
                    json: ["crons": [["cron": trimmedCron]]]
                )
            } catch {
                warning = "The Worker was created, but the cron trigger was not added: \(error.localizedDescription)"
            }
        }

        let created = await fetch(scriptName)
        onCreated(created, warning)
        dismiss()
    }

    /// Reads the script back so the detail screen opens with real timestamps.
    private func fetch(_ scriptName: String) async -> CFWorkerScript {
        if let scripts: [CFWorkerScript] = try? await CFClient.shared.list(
            "accounts/\(accountID)/workers/scripts",
            perPage: 100,
            maxPages: 2
        ), let match = scripts.first(where: { $0.id == scriptName }) {
            return match
        }
        return CFWorkerScript(id: scriptName, etag: nil, createdOn: nil, modifiedOn: nil, usageModel: nil)
    }
}
