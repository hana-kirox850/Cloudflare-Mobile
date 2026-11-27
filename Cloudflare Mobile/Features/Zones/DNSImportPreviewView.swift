//
//  DNSImportPreviewView.swift
//  Cloudflare Mobile
//
//  Shows what a zone file would change before anything is written.
//

import SwiftUI

struct DNSImportPreviewView: View {
    let zone: CFZone
    let plan: DNSImportPlan
    var onFinished: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isApplying = false
    @State private var errorMessage: String?

    private var additions: [DNSImportRow] { plan.rows.filter { $0.kind == .add } }
    private var replacements: [DNSImportRow] { plan.rows.filter { $0.kind == .replace } }
    private var skips: [DNSImportRow] { plan.rows.filter { $0.kind == .skip } }
    private var changeCount: Int { additions.count + replacements.count }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        StatTile(title: "Add", value: "\(additions.count)", tint: .green)
                        StatTile(title: "Replace", value: "\(replacements.count)", tint: .cfOrange)
                        StatTile(title: "Skip", value: "\(skips.count)")
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                } footer: {
                    Text("\(plan.fileName). Nothing is written until you tap Import. Records missing from the file are never removed. New records are DNS only; replaced records keep their proxy setting.")
                }

                if !additions.isEmpty {
                    Section("Will be added") {
                        ForEach(additions) { row in
                            rowView(row)
                        }
                    }
                }

                if !replacements.isEmpty {
                    Section("Will be replaced") {
                        ForEach(replacements) { row in
                            rowView(row)
                        }
                    }
                }

                if !skips.isEmpty {
                    Section("Will be skipped") {
                        ForEach(skips) { row in
                            rowView(row)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Import Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await apply() }
                    } label: {
                        if isApplying {
                            ProgressView()
                        } else {
                            Text("Import \(changeCount)")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(changeCount == 0 || isApplying)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private func rowView(_ row: DNSImportRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(row.type)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.cfOrange.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(row.name.isEmpty ? "Line \(row.line)" : row.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Text(row.content)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Text("Line \(row.line) · \(row.note)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }

    private func apply() async {
        isApplying = true
        defer { isApplying = false }
        do {
            let counts = try await DNSBatch.applyImport(zoneID: zone.id, rows: plan.rows)
            var parts: [String] = []
            if counts.added > 0 { parts.append("added \(counts.added)") }
            if counts.replaced > 0 { parts.append("replaced \(counts.replaced)") }
            let summary = parts.isEmpty ? "nothing changed" : parts.joined(separator: ", ")
            onFinished("Import complete: \(summary).")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
