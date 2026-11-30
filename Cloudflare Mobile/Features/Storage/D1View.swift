//
//  D1View.swift
//  Cloudflare Mobile
//
//  D1 databases: SQL, table browsing, exports and time travel.
//

import SwiftUI
import UIKit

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
                                D1DatabaseView(database: database)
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

// MARK: - Database

struct D1DatabaseView: View {
    let database: CFD1Database

    @Environment(AppState.self) private var app
    @State private var sql = "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name;"
    @State private var rows: [CFJSONValue] = []
    @State private var meta: CFD1QueryResponse.Meta?
    @State private var tables: [String] = []
    @State private var isRunning = false
    @State private var isExporting = false
    @State private var exportFile: D1ExportFile?
    @State private var showsTimeTravel = false
    @State private var errorMessage: String?
    @State private var hasRun = false

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        List {
            Section {
                TextEditor(text: $sql)
                    .font(.callout.monospaced())
                    .frame(minHeight: 120)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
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
                    Text("\(rows.count) row\(rows.count == 1 ? "" : "s") · \(String(format: "%.1f", meta.duration ?? 0)) ms\(meta.changes.map { " · \($0) changed" } ?? "")")
                        .font(.caption2)
                } else {
                    Text("One statement per run.")
                        .font(.caption2)
                }
            }

            if !tables.isEmpty {
                Section {
                    ForEach(tables, id: \.self) { table in
                        Button {
                            sql = "SELECT * FROM \"\(table)\" LIMIT 50;"
                            Task { await run() }
                        } label: {
                            HStack {
                                Text(table)
                                    .font(.subheadline.monospaced())
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Tables")
                } footer: {
                    Text("Tapping a table loads its first 50 rows into the editor.")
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

            Section {
                Button {
                    Task { await exportDatabase() }
                } label: {
                    HStack {
                        Label("Export database…", systemImage: "square.and.arrow.up")
                        Spacer()
                        if isExporting { ProgressView() }
                    }
                }
                .disabled(isExporting)
                Button {
                    showsTimeTravel = true
                } label: {
                    Label("Time travel…", systemImage: "clock.arrow.circlepath")
                }
            } header: {
                Text("Database")
            } footer: {
                Text("The export is a SQL dump Cloudflare signs a link for. Time travel restores the database to an earlier bookmark.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(database.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        Task { await loadTables() }
                    } label: {
                        Label("Refresh tables", systemImage: "arrow.clockwise")
                    }
                    Button {
                        Task { await exportDatabase() }
                    } label: {
                        Label("Export database", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showsTimeTravel = true
                    } label: {
                        Label("Time travel", systemImage: "clock.arrow.circlepath")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task { await loadTables() }
        .sheet(item: $exportFile) { file in
            D1ExportSheet(file: file)
        }
        .sheet(isPresented: $showsTimeTravel) {
            D1TimeTravelView(database: database)
        }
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

    private func loadTables() async {
        let query = "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name;"
        guard let response: [CFD1QueryResponse] = try? await CFClient.shared.post(
            "accounts/\(accountID)/d1/database/\(database.uuid)/query",
            json: ["sql": query]
        ) else { return }
        tables = (response.first?.results ?? []).compactMap { value in
            guard case let .object(fields) = value else { return nil }
            return fields["name"]?.stringValue
        }
    }

    private func exportDatabase() async {
        isExporting = true
        defer { isExporting = false }

        do {
            var latest: CFD1Export = try await CFClient.shared.post(
                "accounts/\(accountID)/d1/database/\(database.uuid)/export",
                json: [
                    "output_format": "polling",
                    "dump_options": ["no_schema": false, "no_data": false]
                ]
            )
            guard let bookmark = latest.atBookmark, !bookmark.isEmpty else {
                errorMessage = "Cloudflare did not return a bookmark for this export."
                return
            }

            for _ in 0..<20 {
                if latest.isComplete, let url = latest.signedURL {
                    exportFile = D1ExportFile(url: url, filename: latest.result?.filename)
                    return
                }
                if latest.hasFailed {
                    errorMessage = "Cloudflare could not produce the export."
                    return
                }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                latest = try await CFClient.shared.get(
                    "accounts/\(accountID)/d1/database/\(database.uuid)/export/\(bookmark)"
                )
            }
            errorMessage = "The export is still running. Open this screen again in a minute."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Export

struct D1ExportFile: Identifiable {
    let id = UUID()
    let url: URL
    let filename: String?
}

struct D1ExportSheet: View {
    let file: D1ExportFile

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Cloudflare finished the dump and signed a download link for it.")
                    .font(.callout)
                if let filename = file.filename, !filename.isEmpty {
                    Text(filename)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                }
                ShareLink(item: file.url) {
                    Label("Share download link", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.cfOrange)
                Link(destination: file.url) {
                    Label("Open in Safari", systemImage: "safari")
                }
                .font(.footnote)
                Text("The link is time-limited, so download the dump somewhere durable rather than keeping the link.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(20)
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Time travel

struct D1TimeTravelView: View {
    let database: CFD1Database

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var current: CFD1Bookmark?
    @State private var bookmark = ""
    @State private var isLoading = true
    @State private var isRestoring = false
    @State private var confirmsRestore = false
    @State private var notice: String?
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isLoading {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Reading bookmark…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else if let current, let value = current.bookmark {
                        Text(value)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                        if let stamp = CFDate.parse(current.timestamp) {
                            Text("Taken \(stamp.formatted(date: .abbreviated, time: .standard))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            UIPasteboard.general.string = value
                            notice = "Bookmark copied."
                        } label: {
                            Label("Copy bookmark", systemImage: "doc.on.doc")
                        }
                    } else {
                        Text("This database did not return a current bookmark.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Current bookmark")
                } footer: {
                    Text("A bookmark names a moment in the database's history. Cloudflare keeps them for a limited window — 30 days on paid plans, 24 hours on the free plan.")
                }

                Section {
                    TextField("Bookmark", text: $bookmark)
                        .font(.callout.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .lineLimit(1...3)
                    Button("Restore to this bookmark", role: .destructive) {
                        confirmsRestore = true
                    }
                    .disabled(bookmark.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isRestoring)
                } header: {
                    Text("Restore")
                } footer: {
                    Text("Restoring rewinds the database and discards everything written after that bookmark.")
                }

                if let notice {
                    Section {
                        Label(notice, systemImage: "checkmark.circle")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }
            }
            .navigationTitle("Time Travel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
            .confirmationDialog("Restore this database?", isPresented: $confirmsRestore) {
                Button("Restore", role: .destructive) {
                    Task { await restore() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Writes made after this bookmark are lost.")
            }
            .errorAlert($errorMessage)
        }
    }

    private func load() async {
        defer { isLoading = false }
        current = try? await CFClient.shared.get(
            "accounts/\(accountID)/d1/database/\(database.uuid)/time_travel/bookmark"
        )
    }

    private func restore() async {
        isRestoring = true
        defer { isRestoring = false }
        let value = bookmark.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let response: CFD1Restore = try await CFClient.shared.post(
                "accounts/\(accountID)/d1/database/\(database.uuid)/time_travel/restore",
                json: ["bookmark": value]
            )
            notice = response.message ?? "Restore started."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
