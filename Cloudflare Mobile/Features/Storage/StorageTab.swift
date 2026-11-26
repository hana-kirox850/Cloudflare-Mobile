//
//  StorageTab.swift
//  Cloudflare Mobile
//

import SwiftUI

struct StorageTab: View {
    @Environment(AppState.self) private var app

    var body: some View {
        NavigationStack {
            Group {
                if app.accountID != nil {
                    List {
                        Section("Storage") {
                            NavigationLink {
                                KVView()
                            } label: {
                                DisclosureRow(title: "KV", subtitle: "Namespaces, keys and values", systemImage: "key.horizontal")
                            }
                            NavigationLink {
                                R2View()
                            } label: {
                                DisclosureRow(title: "R2", subtitle: "Object storage buckets", systemImage: "shippingbox")
                            }
                            NavigationLink {
                                D1View()
                            } label: {
                                DisclosureRow(title: "D1", subtitle: "SQLite databases and queries", systemImage: "cylinder.split.1x2")
                            }
                            NavigationLink {
                                QueuesView()
                            } label: {
                                DisclosureRow(title: "Queues", subtitle: "Queue backlog and consumers", systemImage: "tray.2")
                            }
                        }

                        Section {
                            DashboardLinkRow(
                                title: "R2 object browser, Images and Stream",
                                url: DashboardLink.account(app.accountID, path: "/r2")
                            )
                            Text("Object uploads need S3 request signing, which the iOS client does not implement; bucket management works here.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listStyle(.insetGrouped)
                } else {
                    NoAccountStateView()
                }
            }
            .navigationTitle("Storage")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    AccountMenu()
                }
            }
        }
    }
}

// MARK: - KV

struct KVView: View {
    @Environment(AppState.self) private var app

    @State private var namespaces: [CFKVNamespace] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var newTitle = ""
    @State private var showsCreate = false
    @State private var pendingDelete: CFKVNamespace?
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

struct KVNamespaceView: View {
    let namespace: CFKVNamespace

    @Environment(AppState.self) private var app
    @State private var keys: [CFKVKey] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var search = ""
    @State private var showsCreate = false
    @State private var newKey = ""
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
                            NavigationLink {
                                KVKeyView(namespace: namespace, keyName: key.name)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(key.name)
                                        .font(.subheadline.monospaced())
                                        .lineLimit(2)
                                    if let expiration = key.expiration {
                                        Text("expires \(Date(timeIntervalSince1970: TimeInterval(expiration)).formatted(date: .abbreviated, time: .shortened))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .onDelete { indexSet in
                            Task { await deleteKeys(at: indexSet) }
                        }
                    } footer: {
                        Text("\(filtered.count) of \(keys.count) keys")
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
                Button {
                    newKey = ""
                    showsCreate = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .alert("New key", isPresented: $showsCreate) {
            TextField("Key name", text: $newKey)
            Button("Create") { Task { await createKey() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The value is set on the key's screen.")
        }
        .errorAlert($actionError)
    }

    private var filtered: [CFKVKey] {
        search.isEmpty ? keys : keys.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private func load() async {
        if keys.isEmpty { isLoading = true }
        do {
            let loaded: [CFKVKey] = try await CFClient.shared.get("accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)/keys", query: [
                URLQueryItem(name: "limit", value: "1000")
            ])
            keys = loaded.sorted { $0.name < $1.name }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func createKey() async {
        let name = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do {
            _ = try await CFClient.shared.raw(
                .put,
                "accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)/values/\(name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name)",
                body: Data("".utf8)
            )
            await load()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func deleteKeys(at offsets: IndexSet) async {
        for index in offsets {
            let key = filtered[index]
            do {
                _ = try await CFClient.shared.raw(
                    .delete,
                    "accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)/values/\(key.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key.name)"
                )
            } catch {
                actionError = error.localizedDescription
            }
        }
        await load()
    }
}

struct KVKeyView: View {
    let namespace: CFKVNamespace
    let keyName: String

    @Environment(AppState.self) private var app
    @State private var value = ""
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var notice: String?
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }
    private var path: String {
        let encoded = keyName.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? keyName
        return "accounts/\(accountID)/storage/kv/namespaces/\(namespace.id)/values/\(encoded)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isLoading {
                LoadingStateView(label: "Reading value…")
            } else {
                TextEditor(text: $value)
                    .font(.callout.monospaced())
                    .padding(8)
                    .scrollContentBackground(.hidden)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 16)
                HStack {
                    if let notice {
                        Label(notice, systemImage: "checkmark.circle")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Save").fontWeight(.semibold) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cfOrange)
                    .disabled(isSaving)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(keyName)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .errorAlert($errorMessage)
    }

    private func load() async {
        do {
            let data = try await CFClient.shared.raw(.get, path)
            value = String(data: data, encoding: .utf8) ?? "\(data.count) bytes of binary data"
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await CFClient.shared.raw(.put, path, body: Data(value.utf8), contentType: "text/plain")
            notice = "Saved."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
