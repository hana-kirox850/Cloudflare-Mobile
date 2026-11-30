//
//  KVViews.swift
//  Cloudflare Mobile
//
//  KV namespaces, keys and values, with metadata, expiration and bulk writes.
//

import SwiftUI

// MARK: - Namespaces

struct KVView: View {
    @Environment(AppState.self) private var app

    @State private var namespaces: [CFKVNamespace] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var newTitle = ""
    @State private var showsCreate = false
    @State private var pendingDelete: CFKVNamespace?
    @State private var renaming: CFKVNamespace?
    @State private var renameTitle = ""
    @State private var actionError: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Loading namespaces…")
            } else if let loadError {
                ErrorStateView(message: loadError) { Task { await load() } }
            } else if namespaces.isEmpty {
                EmptyStateView(title: "No KV namespaces", message: "Create one to read and write keys.", systemImage: "key.horizontal")
            } else {
                List {
                    Section {
                        ForEach(namespaces) { namespace in
                            NavigationLink {
                                KVNamespaceView(namespace: namespace)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(namespace.title ?? "Untitled")
                                        .font(.body.weight(.medium))
                                    Text(namespace.id)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    pendingDelete = namespace
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    renaming = namespace
                                    renameTitle = namespace.title ?? ""
                                } label: {
                                    Label("Rename", systemImage: "pencil")
                                }
                                .tint(.cfOrange)
                            }
                        }
                    } footer: {
                        Text("\(namespaces.count) namespace\(namespaces.count == 1 ? "" : "s")")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("KV")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newTitle = ""
                    showsCreate = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .alert("New namespace", isPresented: $showsCreate) {
            TextField("Title", text: $newTitle)
            Button("Create") { Task { await create() } }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Rename namespace",
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
        ) {
            TextField("Title", text: $renameTitle)
            Button("Save") { Task { await rename() } }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("The namespace id and its keys do not change.")
        }
        .confirmationDialog(
            "Delete namespace?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { namespace in
            Button("Delete \(namespace.title ?? namespace.id)", role: .destructive) {
                Task { await delete(namespace) }
            }
        } message: { _ in
            Text("Every key in this namespace is removed. This cannot be undone.")
        }
        .errorAlert($actionError)
    }

    private func load() async {
        if namespaces.isEmpty { isLoading = true }
        do {
            namespaces = try await CFClient.shared.list("accounts/\(accountID)/storage/kv/namespaces", perPage: 50, maxPages: 4)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func create() async {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        do {
            let _: CFKVNamespace = try await CFClient.shared.post("accounts/\(accountID)/storage/kv/namespaces", json: ["title": title])
            await load()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func rename() async {
        guard let namespace = renaming else { return }
        let title = renameTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        renaming = nil
        guard !title.isEmpty else { return }
        do {
            let _: CFKVNamespace = try await CFClient.shared.put(
                "accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)",
                json: ["title": title]
            )
            await load()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func delete(_ namespace: CFKVNamespace) async {
        pendingDelete = nil
        do {
            let _: CFIdentifier = try await CFClient.shared.delete("accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)")
            namespaces.removeAll { $0.id == namespace.id }
        } catch {
            actionError = error.localizedDescription
        }
    }
}

// MARK: - Keys

struct KVKeyEditorTarget: Identifiable {
    let id = UUID()
    let key: CFKVKey?
}

struct KVNamespaceView: View {
    let namespace: CFKVNamespace

    @Environment(AppState.self) private var app
    @State private var keys: [CFKVKey] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var search = ""
    @State private var editorTarget: KVKeyEditorTarget?
    @State private var bulkMode: KVBulkWriteView.Mode?
    @State private var actionError: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Loading keys…")
            } else if let loadError {
                ErrorStateView(message: loadError) { Task { await load() } }
            } else if keys.isEmpty {
                EmptyStateView(title: "No keys", message: "Add a key to this namespace.", systemImage: "key")
            } else {
                List {
                    Section {
                        ForEach(filtered) { key in
                            Button {
                                editorTarget = KVKeyEditorTarget(key: key)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(key.name)
                                        .font(.subheadline.monospaced())
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                    HStack(spacing: 6) {
                                        if let expiration = key.expiration {
                                            Text("expires \(Date(timeIntervalSince1970: TimeInterval(expiration)).formatted(date: .abbreviated, time: .shortened))")
                                        } else {
                                            Text("no expiry")
                                        }
                                        if key.metadata != nil {
                                            Text("· metadata")
                                        }
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) {
                                    Task { await delete(key) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } footer: {
                        Text(keys.count >= 1000
                             ? "\(filtered.count) of \(keys.count) keys · the list caps at 1,000, so narrow the search"
                             : "\(filtered.count) of \(keys.count) keys")
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $search, prompt: "Filter keys")
            }
        }
        .navigationTitle(namespace.title ?? "Namespace")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        editorTarget = KVKeyEditorTarget(key: nil)
                    } label: {
                        Label("New key", systemImage: "plus")
                    }
                    Button {
                        bulkMode = .upload
                    } label: {
                        Label("Bulk upload…", systemImage: "arrow.up.doc")
                    }
                    Button {
                        bulkMode = .delete
                    } label: {
                        Label("Bulk delete…", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $editorTarget) { target in
            KVKeyEditorView(namespace: namespace, existing: target.key) {
                Task { await load() }
            }
        }
        .sheet(item: $bulkMode) { mode in
            KVBulkWriteView(namespace: namespace, mode: mode, suggestedKeys: filtered.map(\.name)) {
                Task { await load() }
            }
        }
        .errorAlert($actionError)
    }

    private var filtered: [CFKVKey] {
        search.isEmpty ? keys : keys.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private func load() async {
        if keys.isEmpty { isLoading = true }
        do {
            let loaded: [CFKVKey] = try await CFClient.shared.get(
                "accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)/keys",
                query: [URLQueryItem(name: "limit", value: "1000")]
            )
            keys = loaded.sorted { $0.name < $1.name }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func delete(_ key: CFKVKey) async {
        do {
            _ = try await CFClient.shared.raw(
                .delete,
                "accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)/values/\(KVPath.encode(key.name))"
            )
            keys.removeAll { $0.name == key.name }
        } catch {
            actionError = error.localizedDescription
        }
    }
}

enum KVPath {
    static func encode(_ key: String) -> String {
        key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
    }
}

// MARK: - Key editor

struct KVKeyEditorView: View {
    let namespace: CFKVNamespace
    let existing: CFKVKey?

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    enum Expiration: String, CaseIterable, Identifiable {
        case never, ttl, at
        var id: String { rawValue }
        var title: String {
            switch self {
            case .never: return "Never"
            case .ttl: return "In a while"
            case .at: return "On a date"
            }
        }
    }

    @State private var keyName = ""
    @State private var value = ""
    @State private var expiration: Expiration = .never
    @State private var ttlText = "86400"
    @State private var expiresAt = Date().addingTimeInterval(86_400)
    @State private var metadataText = ""
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    var onSaved: () -> Void = {}

    private var accountID: String { app.accountID ?? "" }
    private var isNew: Bool { existing == nil }

    private let ttlPresets = [3_600, 86_400, 604_800, 2_592_000]

    var body: some View {
        NavigationStack {
            Form {
                if isNew {
                    Section {
                        TextField("Key", text: $keyName)
                            .font(.callout.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    } footer: {
                        Text("Key names are case-sensitive and appear as written here.")
                    }
                }

                Section {
                    TextEditor(text: $value)
                        .font(.callout.monospaced())
                        .frame(minHeight: 160)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Value")
                } footer: {
                    Text("Stored as UTF-8 text. Binary values set elsewhere are shown as their byte count.")
                }

                Section {
                    Picker("Expires", selection: $expiration) {
                        ForEach(Expiration.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    if expiration == .ttl {
                        TextField("Seconds", text: $ttlText)
                            .keyboardType(.numberPad)
                        HStack(spacing: 8) {
                            ForEach(ttlPresets, id: \.self) { seconds in
                                Button(KVDuration.short(seconds)) {
                                    ttlText = String(seconds)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                    if expiration == .at {
                        DatePicker("Date", selection: $expiresAt, in: Date()...)
                    }
                } header: {
                    Text("Expiration")
                } footer: {
                    Text(expiration == .never
                         ? "The key stays until you delete it."
                         : "Cloudflare deletes the key once it expires.")
                }

                Section {
                    TextEditor(text: $metadataText)
                        .font(.callout.monospaced())
                        .frame(minHeight: 90)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Metadata")
                } footer: {
                    Text("A JSON object stored next to the value, up to 1024 bytes. Leave it empty for none.")
                }

                if let existing, let currentExpiry = existing.expiration {
                    Section {
                        Text("This key currently expires \(Date(timeIntervalSince1970: TimeInterval(currentExpiry)).formatted(date: .abbreviated, time: .shortened)).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(isNew ? "New Key" : (existing?.name ?? "Key"))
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
                    .disabled(isSaving || isLoading || !isValid)
                }
            }
            .task { await load() }
            .errorAlert($errorMessage)
        }
    }

    private var trimmedKeyName: String {
        (existing?.name ?? keyName).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isValid: Bool {
        guard !trimmedKeyName.isEmpty else { return false }
        if expiration == .ttl {
            guard let seconds = Int(ttlText.trimmingCharacters(in: .whitespaces)), seconds > 0 else { return false }
        }
        if !metadataText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let data = metadataText.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data),
                  object is [String: Any] else { return false }
        }
        return true
    }

    private func load() async {
        guard let existing else {
            isLoading = false
            return
        }
        do {
            let data = try await CFClient.shared.raw(
                .get,
                "accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)/values/\(KVPath.encode(existing.name))"
            )
            value = String(data: data, encoding: .utf8) ?? "\(data.count) bytes of binary data"
        } catch {
            errorMessage = error.localizedDescription
        }
        metadataText = Self.jsonText(existing.metadata)
        if let stamp = existing.expiration {
            expiration = .at
            expiresAt = Date(timeIntervalSince1970: TimeInterval(stamp))
        }
        isLoading = false
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }

        var query: [String] = []
        switch expiration {
        case .never:
            break
        case .ttl:
            guard let seconds = Int(ttlText.trimmingCharacters(in: .whitespaces)), seconds > 0 else {
                errorMessage = "Enter a whole number of seconds."
                return
            }
            query.append("expiration_ttl=\(seconds)")
        case .at:
            query.append("expiration=\(Int(expiresAt.timeIntervalSince1970))")
        }

        let base = "accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)/values/\(KVPath.encode(trimmedKeyName))"
        let path = query.isEmpty ? base : base + "?" + query.joined(separator: "&")
        let metadata = metadataText.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            if metadata.isEmpty {
                _ = try await CFClient.shared.raw(.put, path, body: Data(value.utf8), contentType: "text/plain")
            } else {
                guard let metadataData = metadata.data(using: .utf8) else {
                    errorMessage = "The metadata could not be encoded."
                    return
                }
                var body = MultipartBody()
                body.addPart(name: "value", filename: nil, contentType: "text/plain", content: Data(value.utf8))
                body.addPart(name: "metadata", filename: nil, contentType: "application/json", content: metadataData)
                _ = try await CFClient.shared.raw(
                    .put,
                    path,
                    body: body.finalized(),
                    contentType: "multipart/form-data; boundary=\(body.boundary)"
                )
            }
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func jsonText(_ value: CFJSONValue?) -> String {
        guard let value,
              let data = try? JSONSerialization.data(withJSONObject: value.anyValue, options: [.prettyPrinted, .sortedKeys]) else {
            return ""
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

enum KVDuration {
    static func short(_ seconds: Int) -> String {
        if seconds % 86_400 == 0 { return "\(seconds / 86_400)d" }
        if seconds % 3_600 == 0 { return "\(seconds / 3_600)h" }
        if seconds % 60 == 0 { return "\(seconds / 60)m" }
        return "\(seconds)s"
    }
}

// MARK: - Bulk writes

struct KVBulkWriteView: View {
    enum Mode: String, Identifiable {
        case upload, delete
        var id: String { rawValue }

        var title: String {
            switch self {
            case .upload: return "Bulk Upload"
            case .delete: return "Bulk Delete"
            }
        }

        var prompt: String {
            switch self {
            case .upload:
                return """
                [
                  { "key": "greeting", "value": "hello", "expiration_ttl": 3600 },
                  { "key": "config", "value": "{\\"a\\":1}", "metadata": { "owner": "ops" } }
                ]
                """
            case .delete:
                return """
                ["greeting", "config"]
                """
            }
        }
    }

    let namespace: CFKVNamespace
    let mode: Mode
    let suggestedKeys: [String]
    var onDone: () -> Void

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
                        .frame(minHeight: 220)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("JSON")
                } footer: {
                    Text(mode == .upload
                         ? "An array of records with a key and a value. Optional fields: expiration, expiration_ttl and metadata. Cloudflare accepts up to 10,000 records per request."
                         : "An array of key names to remove from this namespace.")
                }

                if mode == .delete, !suggestedKeys.isEmpty {
                    Section {
                        Button("Use the \(suggestedKeys.count) key\(suggestedKeys.count == 1 ? "" : "s") shown in the list") {
                            text = Self.arrayText(suggestedKeys)
                        }
                    } footer: {
                        Text("That includes every key matching your current filter.")
                    }
                }
            }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await run() }
                    } label: {
                        if isSaving { ProgressView() } else { Text(mode == .upload ? "Upload" : "Delete").fontWeight(.semibold) }
                    }
                    .disabled(isSaving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private func run() async {
        guard let data = text.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else {
            errorMessage = "That is not valid JSON."
            return
        }

        isSaving = true
        defer { isSaving = false }

        do {
            switch mode {
            case .upload:
                guard let records = parsed as? [[String: Any]], !records.isEmpty else {
                    errorMessage = "Expected a non-empty array of records."
                    return
                }
                guard records.allSatisfy({ $0["key"] is String && $0["value"] is String }) else {
                    errorMessage = "Every record needs a string key and a string value."
                    return
                }
                let body = try JSONSerialization.data(withJSONObject: records)
                _ = try await CFClient.shared.raw(
                    .put,
                    "accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)/bulk",
                    body: body,
                    contentType: "application/json"
                )
            case .delete:
                guard let keys = parsed as? [String], !keys.isEmpty else {
                    errorMessage = "Expected a non-empty array of key names."
                    return
                }
                let body = try JSONSerialization.data(withJSONObject: keys)
                _ = try await CFClient.shared.raw(
                    .post,
                    "accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)/bulk/delete",
                    body: body,
                    contentType: "application/json"
                )
            }
            onDone()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func arrayText(_ keys: [String]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(keys) else { return "[]" }
        return String(data: data, encoding: .utf8) ?? "[]"
    }
}
