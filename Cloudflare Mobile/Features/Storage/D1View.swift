//
//  D1View.swift
//  Cloudflare Mobile
//

import SwiftUI

struct D1View: View {
    @Environment(AppState.self) private var app

    @State private var databases: [CFD1Database] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var newName = ""
    @State private var showsCreate = false
    @State private var pendingDelete: CFD1Database?
    @State private var actionError: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Loading databases…")
            } else if let loadError {
                ErrorStateView(message: loadError) { Task { await load() } }
            } else if databases.isEmpty {
                EmptyStateView(title: "No D1 databases", message: "Create one to run SQL from your phone.", systemImage: "cylinder.split.1x2")
            } else {
                List {
                    Section {
                        ForEach(databases) { database in
                            NavigationLink {
                                D1QueryView(database: database)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(database.name)
                                        .font(.body.weight(.medium))
                                    HStack(spacing: 8) {
                                        Text("\(database.numTables ?? 0) tables")
                                        Text("·")
                                        Text(CFFormat.bytes(Double(database.fileSize ?? 0)))
                                        Text("·")
                                        Text(CFDate.relative(database.createdAt))
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    pendingDelete = database
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } footer: {
                        Text("\(databases.count) database\(databases.count == 1 ? "" : "s")")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("D1")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newName = ""
                    showsCreate = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .alert("New database", isPresented: $showsCreate) {
            TextField("Name", text: $newName)
            Button("Create") { Task { await create() } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete database?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { database in
            Button("Delete \(database.name)", role: .destructive) {
                Task { await delete(database) }
            }
        } message: { _ in
            Text("All tables and rows are destroyed. This cannot be undone.")
        }
        .errorAlert($actionError)
    }

    private func load() async {
        if databases.isEmpty { isLoading = true }
        do {
            databases = try await CFClient.shared.list("accounts/\(accountID)/d1/database", perPage: 50, maxPages: 4)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func create() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do {
            let _: CFD1Database = try await CFClient.shared.post("accounts/\(accountID)/d1/database", json: ["name": name])
            await load()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func delete(_ database: CFD1Database) async {
        pendingDelete = nil
        do {
            let _: CFIdentifier = try await CFClient.shared.delete("accounts/\(accountID)/d1/database/\(database.uuid)")
            databases.removeAll { $0.uuid == database.uuid }
        } catch {
            actionError = error.localizedDescription
        }
    }
}

struct D1QueryView: View {
    let database: CFD1Database

    @Environment(AppState.self) private var app
    @State private var sql = "SELECT name FROM sqlite_master WHERE type = 'table';"
    @State private var rows: [CFJSONValue] = []
    @State private var meta: CFD1QueryResponse.Meta?
    @State private var isRunning = false
    @State private var errorMessage: String?
    @State private var hasRun = false

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        List {
            Section {
                TextEditor(text: $sql)
                    .font(.callout.monospaced())
                    .frame(minHeight: 100)
                Button {
                    Task { await run() }
                } label: {
                    HStack {
                        Label("Run query", systemImage: "play.fill")
                        Spacer()
                        if isRunning { ProgressView() }
                    }
                }
                .disabled(isRunning || sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("SQL")
            } footer: {
                if let meta {
                    Text("\(rows.count) row\(rows.count == 1 ? "" : "s") · \(String(format: "%.1f", meta.duration ?? 0)) ms")
                        .font(.caption2)
                }
            }

            if !rows.isEmpty {
                Section("Results") {
                    ForEach(Array(rows.enumerated()), id: \.offset) { item in
                        rowView(item.element)
                    }
                }
            } else if hasRun {
                Section {
                    EmptyStateView(title: "No rows returned", systemImage: "tablecells")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(database.name)
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($errorMessage)
    }

    @ViewBuilder
    private func rowView(_ value: CFJSONValue) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if case let .object(fields) = value {
                ForEach(fields.keys.sorted(), id: \.self) { key in
                    HStack(alignment: .firstTextBaseline) {
                        Text(key)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text(fields[key]?.displayText ?? "—")
                            .font(.caption.monospaced())
                            .multilineTextAlignment(.trailing)
                    }
                }
            } else {
                Text(value.displayText)
                    .font(.caption.monospaced())
            }
        }
        .padding(.vertical, 2)
    }

    private func run() async {
        isRunning = true
        defer { isRunning = false }
        do {
            let response: [CFD1QueryResponse] = try await CFClient.shared.post(
                "accounts/\(accountID)/d1/database/\(database.uuid)/query",
                json: ["sql": sql]
            )
            rows = response.first?.results ?? []
            meta = response.first?.meta
            hasRun = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
