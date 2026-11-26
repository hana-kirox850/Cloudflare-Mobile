//
//  CacheView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct CacheView: View {
    let zone: CFZone

    enum Mode: String, CaseIterable, Identifiable {
        case everything, files, tags, prefixes, hosts
        var id: String { rawValue }

        var title: String {
            switch self {
            case .everything: return "Everything"
            case .files: return "URLs"
            case .tags: return "Cache tags"
            case .prefixes: return "Prefixes"
            case .hosts: return "Hostnames"
            }
        }

        var prompt: String {
            switch self {
            case .everything: return ""
            case .files: return "https://example.com/style.css\nhttps://example.com/app.js"
            case .tags: return "product-42\nhomepage"
            case .prefixes: return "https://example.com/assets/"
            case .hosts: return "www.example.com"
            }
        }
    }

    @State private var mode: Mode = .everything
    @State private var input = ""
    @State private var isPurging = false
    @State private var confirmsPurgeAll = false
    @State private var resultMessage: String?
    @State private var errorMessage: String?
    @State private var history: [String] = UserDefaults.standard.stringArray(forKey: "cfm.purgeHistory") ?? []

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                SectionCard(title: "Purge cache", subtitle: "Removes content from every edge location") {
                    Picker("Mode", selection: $mode) {
                        ForEach(Mode.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)

                    if mode == .everything {
                        Text("Purges the entire cache for \(zone.name). Visitors will be served fresh from your origin until the cache warms again.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        TextEditor(text: $input)
                            .font(.callout.monospaced())
                            .frame(minHeight: 96)
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(alignment: .topLeading) {
                                if input.isEmpty {
                                    Text(mode.prompt)
                                        .font(.callout.monospaced())
                                        .foregroundStyle(.tertiary)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 14)
                                        .allowsHitTesting(false)
                                }
                            }
                        Text("One entry per line.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        if mode == .everything {
                            confirmsPurgeAll = true
                        } else {
                            Task { await purge() }
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if isPurging {
                                ProgressView().tint(.white)
                            } else {
                                Text(mode == .everything ? "Purge Everything" : "Purge \(mode.title)")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(mode == .everything ? .red : .cfOrange)
                    .disabled(isPurging || (mode != .everything && input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))

                    if let resultMessage {
                        Label(resultMessage, systemImage: "checkmark.circle")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }

                CacheRulesCard(zone: zone)

                if !history.isEmpty {
                    SectionCard(title: "Recent purges") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(history.prefix(12), id: \.self) { entry in
                                Text(entry)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                SectionCard {
                    Text("Cloudflare allows up to 30 URLs per purge request; longer lists are sent in batches automatically.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    DashboardLinkRow(
                        title: "Cache reserve and Tiered Cache live in the dashboard",
                        url: DashboardLink.zone(zone, path: "/caching")
                    )
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Cache")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Purge the entire cache?", isPresented: $confirmsPurgeAll) {
            Button("Purge everything", role: .destructive) {
                Task { await purge() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every cached object for \(zone.name) will be dropped. This cannot be undone.")
        }
        .errorAlert($errorMessage)
    }

    private func purge() async {
        isPurging = true
        resultMessage = nil
        defer { isPurging = false }
        let entries = input
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        do {
            switch mode {
            case .everything:
                try await send(["purge_everything": true])
                record("Purged everything")
            case .files:
                for batch in stride(from: 0, to: entries.count, by: 30).map({ Array(entries[$0..<min($0 + 30, entries.count)]) }) {
                    try await send(["files": batch])
                }
                record("Purged \(entries.count) URL\(entries.count == 1 ? "" : "s")")
            case .tags:
                try await send(["tags": entries])
                record("Purged \(entries.count) tag\(entries.count == 1 ? "" : "s")")
            case .prefixes:
                try await send(["prefixes": entries])
                record("Purged \(entries.count) prefix\(entries.count == 1 ? "" : "es")")
            case .hosts:
                try await send(["hosts": entries])
                record("Purged \(entries.count) host\(entries.count == 1 ? "" : "s")")
            }
            input = ""
            resultMessage = "Purge request accepted."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func send(_ payload: [String: Any]) async throws {
        let _: CFIdentifier = try await CFClient.shared.post("zones/\(zone.id)/purge_cache", json: payload)
    }

    private func record(_ entry: String) {
        let stamp = Date.now.formatted(date: .omitted, time: .shortened)
        history.insert("\(stamp) · \(entry)", at: 0)
        if history.count > 25 { history = Array(history.prefix(25)) }
        UserDefaults.standard.set(history, forKey: "cfm.purgeHistory")
        HomeActivityLog.record(zone: zone.name, title: "Purge cache")
    }
}
