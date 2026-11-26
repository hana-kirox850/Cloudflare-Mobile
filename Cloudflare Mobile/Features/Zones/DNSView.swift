//
//  DNSView.swift
//  Cloudflare Mobile
//

import SwiftUI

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
        .navigationTitle("DNS")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search records")
        .toolbar {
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
                Button {
                    editorDraft = DNSRecordDraft(zoneName: zone.name)
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $editorDraft) { draft in
            DNSRecordEditorView(zone: zone, draft: draft) {
                Task { await load() }
            }
        }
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
        .errorAlert($actionError)
    }

    private var list: some View {
        List {
            Section {
                ForEach(filtered) { record in
                    Button {
                        editorDraft = DNSRecordDraft(record: record, zoneName: zone.name)
                    } label: {
                        DNSRecordRow(record: record)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            pendingDelete = record
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            } footer: {
                Text("\(filtered.count) of \(records.count) records")
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if filtered.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
    }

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
