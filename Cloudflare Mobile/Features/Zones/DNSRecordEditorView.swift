//
//  DNSRecordEditorView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct DNSRecordDraft: Identifiable {
    var recordID: String?
    var type: String
    var name: String
    var content: String
    var ttl: Int
    var proxied: Bool
    var priority: String
    var comment: String
    var zoneName: String

    var id: String { recordID ?? "new" }
    var isEditing: Bool { recordID != nil }

    init(zoneName: String) {
        recordID = nil
        type = "A"
        name = zoneName
        content = ""
        ttl = 1
        proxied = true
        priority = "10"
        comment = ""
        self.zoneName = zoneName
    }

    init(record: CFDNSRecord, zoneName: String) {
        recordID = record.id
        type = record.type
        name = record.name
        content = record.content
        ttl = record.ttl ?? 1
        proxied = record.proxied ?? false
        priority = record.priority.map(String.init) ?? "10"
        comment = record.comment ?? ""
        self.zoneName = zoneName
    }

    var supportsProxy: Bool {
        ["A", "AAAA", "CNAME"].contains(type)
    }

    var supportsPriority: Bool {
        ["MX", "SRV", "URI"].contains(type)
    }
}

struct DNSRecordEditorView: View {
    let zone: CFZone
    @State var draft: DNSRecordDraft
    var onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let types = ["A", "AAAA", "CNAME", "MX", "TXT", "NS", "SRV", "CAA", "PTR"]
    private let ttls: [(Int, String)] = [(1, "Auto"), (60, "1 min"), (120, "2 min"), (300, "5 min"), (600, "10 min"), (1800, "30 min"), (3600, "1 hour"), (86400, "1 day")]

    var body: some View {
        NavigationStack {
            Form {
                Section("Record") {
                    Picker("Type", selection: $draft.type) {
                        ForEach(types, id: \.self) { type in
                            Text(type).tag(type)
                        }
                    }
                    TextField("Name", text: $draft.name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.callout.monospaced())
                    TextField(contentLabel, text: $draft.content)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.callout.monospaced())
                    if draft.supportsPriority {
                        TextField("Priority", text: $draft.priority)
                            .keyboardType(.numberPad)
                    }
                }

                Section {
                    if draft.supportsProxy {
                        Toggle("Proxy through Cloudflare", isOn: $draft.proxied)
                    }
                    Picker("TTL", selection: $draft.ttl) {
                        ForEach(ttls, id: \.0) { ttl in
                            Text(ttl.1).tag(ttl.0)
                        }
                    }
                } footer: {
                    if draft.supportsProxy {
                        Text("Proxied records are served through Cloudflare's edge; DNS-only records return the origin address.")
                    } else {
                        Text("\(draft.type) records cannot be proxied.")
                    }
                }

                Section("Comment") {
                    TextField("Optional note", text: $draft.comment, axis: .vertical)
                        .lineLimit(1...3)
                }

                Section {
                    Text("Name is relative to \(draft.zoneName) unless you type a full hostname.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(draft.isEditing ? "Edit \(draft.type) Record" : "New DNS Record")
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
                    .disabled(draft.content.isEmpty || isSaving)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private var contentLabel: String {
        switch draft.type {
        case "A", "AAAA": return "IPv4 or IPv6 address"
        case "CNAME": return "Target hostname"
        case "MX": return "Mail server hostname"
        case "TXT": return "Text value"
        case "NS": return "Nameserver"
        case "SRV": return "SRV target"
        case "CAA": return "CAA value"
        default: return "Content"
        }
    }

    private var payload: [String: Any] {
        var body: [String: Any] = [
            "type": draft.type,
            "name": draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
            "content": draft.content.trimmingCharacters(in: .whitespacesAndNewlines),
            "ttl": draft.ttl
        ]
        if draft.supportsProxy { body["proxied"] = draft.proxied }
        if draft.supportsPriority, let priority = Int(draft.priority) { body["priority"] = priority }
        let comment = draft.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        if !comment.isEmpty { body["comment"] = comment }
        return body
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            if let recordID = draft.recordID {
                let _: CFDNSRecord = try await CFClient.shared.patch("zones/\(zone.id)/dns_records/\(recordID)", json: payload)
            } else {
                let _: CFDNSRecord = try await CFClient.shared.post("zones/\(zone.id)/dns_records", json: payload)
            }
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
