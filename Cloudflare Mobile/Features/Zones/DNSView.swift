//
//  DNSView.swift
//  Cloudflare Mobile
//

import SwiftUI
import UniformTypeIdentifiers

struct DNSView: View {
    let zone: CFZone

    @State private var records: [CFDNSRecord] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var search = ""
    @State private var typeFilter: String?
    @State private var editorDraft: DNSRecordDraft?
    @State private var pendingDelete: CFDNSRecord?
    @State private var actionError: String?
    @State private var notice: String?

    @State private var isSelecting = false
    @State private var selectedIDs = Set<String>()
    @State private var confirmsBulkDelete = false
    @State private var isWorking = false

    @State private var isImporting = false
    @State private var importPlan: DNSImportPlan?
    @State private var isExporting = false
    @State private var shareItem: R2ShareItem?

    private var recordTypes: [String] {
        Array(Set(records.map(\.type))).sorted()
    }

    private var filtered: [CFDNSRecord] {
        records.filter { record in
            let matchesType = typeFilter == nil || record.type == typeFilter
            let matchesSearch = search.isEmpty
                || record.name.localizedCaseInsensitiveContains(search)
                || record.content.localizedCaseInsensitiveContains(search)
            return matchesType && matchesSearch
        }
    }

    private var selectedRecords: [CFDNSRecord] {
        records.filter { selectedIDs.contains($0.id) }
    }

    private var proxyableSelectionCount: Int {
        selectedRecords.filter(DNSBatch.isProxyable).count
    }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Loading DNS records…")
            } else if let loadError {
                ErrorStateView(message: loadError) {
                    Task { await load() }
                }
            } else if records.isEmpty {
                EmptyStateView(title: "No DNS records", message: "Add an A, CNAME or MX record to get started.", systemImage: "network")
            } else {
                list
            }
        }
        .navigationTitle(isSelecting ? "\(selectedIDs.count) Selected" : "DNS")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search records")
        .toolbar {
            toolbarContent
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $editorDraft) { draft in
            DNSRecordEditorView(zone: zone, draft: draft) {
                Task { await load() }
            }
        }
        .sheet(item: $importPlan) { plan in
            DNSImportPreviewView(zone: zone, plan: plan) { message in
                notice = message
                Task { await load() }
            }
        }
        .sheet(item: $shareItem) { item in
            ActivityView(url: item.url)
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.plainText, .data],
            allowsMultipleSelection: false,
            onCompletion: { result in
                handleImport(result)
            }
        )
        .confirmationDialog(
            "Delete this record?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { record in
            Button("Delete \(record.type) \(record.name)", role: .destructive) {
                Task { await delete(record) }
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { record in
            Text("\(record.type) \(record.name) → \(record.content). This cannot be undone.")
        }
        .confirmationDialog("Delete \(selectedIDs.count) records?", isPresented: $confirmsBulkDelete) {
            Button("Delete \(selectedIDs.count) records", role: .destructive) {
                Task { await deleteSelected() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Deleted records stop resolving straight away. This cannot be undone.")
        }
        .errorAlert($actionError)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { endSelection() }
                    .fontWeight(.semibold)
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button {
                    Task { await setProxy(true) }
                } label: {
                    Label("Proxy On", systemImage: "cloud.fill")
                }
                .disabled(proxyableSelectionCount == 0 || isWorking)

                Button {
                    Task { await setProxy(false) }
                } label: {
                    Label("Proxy Off", systemImage: "cloud")
                }
                .disabled(proxyableSelectionCount == 0 || isWorking)

                Spacer()

                Button(role: .destructive) {
                    confirmsBulkDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .disabled(selectedIDs.isEmpty || isWorking)
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        typeFilter = nil
                    } label: {
                        if typeFilter == nil { Label("All types", systemImage: "checkmark") } else { Text("All types") }
                    }
                    ForEach(recordTypes, id: \.self) { type in
                        Button {
                            typeFilter = type
                        } label: {
                            if typeFilter == type { Label(type, systemImage: "checkmark") } else { Text(type) }
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        beginSelection()
                    } label: {
                        Label("Select Records", systemImage: "checkmark.circle")
                    }
                    Divider()
                    Button {
                        isImporting = true
                    } label: {
                        Label("Import Zone File…", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        Task { await exportZone() }
                    } label: {
                        Label("Export Zone File", systemImage: "square.and.arrow.up")
                    }
                    .disabled(isExporting || records.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorDraft = DNSRecordDraft(zoneName: zone.name)
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
    }

    // MARK: - List

    private var list: some View {
        List {
            if let notice {
                Section {
                    Label(notice, systemImage: "checkmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
            }

            Section {
                ForEach(filtered) { record in
                    recordButton(record)
                }
            } footer: {
                Text(isSelecting
                     ? "\(selectedIDs.count) selected. Proxy changes apply only to records Cloudflare can proxy."
                     : "\(filtered.count) of \(records.count) records")
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if filtered.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
    }

    private func recordButton(_ record: CFDNSRecord) -> some View {
        let isSelected = selectedIDs.contains(record.id)
        return Button {
            if isSelecting {
                toggle(record)
            } else {
                editorDraft = DNSRecordDraft(record: record, zoneName: zone.name)
            }
        } label: {
            HStack(spacing: 12) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.cfOrange : Color(.tertiaryLabel))
                }
                DNSRecordRow(record: record)
            }
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            if !isSelecting {
                Button(role: .destructive) {
                    pendingDelete = record
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    // MARK: - Selection

    private func beginSelection() {
        notice = nil
        selectedIDs.removeAll()
        isSelecting = true
    }

    private func endSelection() {
        isSelecting = false
        selectedIDs.removeAll()
    }

    private func toggle(_ record: CFDNSRecord) {
        if selectedIDs.contains(record.id) {
            selectedIDs.remove(record.id)
        } else {
            selectedIDs.insert(record.id)
        }
    }

    // MARK: - Data

    private func load() async {
        if records.isEmpty { isLoading = true }
        do {
            let loaded: [CFDNSRecord] = try await CFClient.shared.list("zones/\(zone.id)/dns_records", perPage: 100, maxPages: 10)
            records = loaded.sorted { lhs, rhs in
                if lhs.type != rhs.type { return lhs.type < rhs.type }
                return lhs.name < rhs.name
            }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func delete(_ record: CFDNSRecord) async {
        pendingDelete = nil
        do {
            let _: CFIdentifier = try await CFClient.shared.delete("zones/\(zone.id)/dns_records/\(record.id)")
            records.removeAll { $0.id == record.id }
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func deleteSelected() async {
        let targets = selectedRecords
        guard !targets.isEmpty else { return }
        notice = nil
        isWorking = true
        defer { isWorking = false }
        do {
            try await DNSBatch.delete(zoneID: zone.id, records: targets)
            endSelection()
            notice = "Deleted \(targets.count) record\(targets.count == 1 ? "" : "s")."
            await load()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func setProxy(_ proxied: Bool) async {
        let targets = selectedRecords
        notice = nil
        isWorking = true
        defer { isWorking = false }
        do {
            let changed = try await DNSBatch.setProxied(zoneID: zone.id, records: targets, proxied: proxied)
            endSelection()
            notice = changed == 0
                ? "Nothing to change."
                : "Proxy \(proxied ? "on" : "off") for \(changed) record\(changed == 1 ? "" : "s")."
            await load()
        } catch {
            actionError = error.localizedDescription
        }
    }

    // MARK: - Import

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case let .success(urls):
            guard let url = urls.first else { return }
            Task { await prepareImport(from: url) }
        case let .failure(error):
            actionError = error.localizedDescription
        }
    }

    /// Reads and compares the file. Nothing is written until the preview is confirmed.
    private func prepareImport(from url: URL) async {
        notice = nil
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        guard let source = (try? String(contentsOf: url, encoding: .utf8))
            ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else {
            actionError = "The file could not be read as text."
            return
        }

        do {
            let existing: [CFDNSRecord] = try await CFClient.shared.list("zones/\(zone.id)/dns_records", perPage: 100, maxPages: 10)
            let parsed = BindZoneParser.parse(source, origin: zone.name)
            let rows = DNSImportPlanner.plan(parsed: parsed, existing: existing, zoneName: zone.name)
            guard !rows.isEmpty else {
                actionError = "No records were found in this file."
                return
            }
            importPlan = DNSImportPlan(fileName: url.lastPathComponent, rows: rows)
        } catch {
            actionError = error.localizedDescription
        }
    }

    // MARK: - Export

    private func exportZone() async {
        isExporting = true
        defer { isExporting = false }
        do {
            let data = try await CFClient.shared.raw(.get, "zones/\(zone.id)/dns_records/export")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(zone.name).zone")
            try data.write(to: url, options: .atomic)
            shareItem = R2ShareItem(url: url)
        } catch {
            actionError = error.localizedDescription
        }
    }
}

struct DNSRecordRow: View {
    let record: CFDNSRecord

    var body: some View {
        HStack(spacing: 12) {
            Text(record.type)
                .font(.caption2.weight(.bold))
                .frame(width: 44)
                .padding(.vertical, 3)
                .background(Color.cfOrange.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(record.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    if record.proxied == true {
                        Image(systemName: "cloud.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.cfOrange)
                    }
                }
                Text(record.content)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(record.ttlLabel)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}
