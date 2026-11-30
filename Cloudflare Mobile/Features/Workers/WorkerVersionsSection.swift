//
//  WorkerVersionsSection.swift
//  Cloudflare Mobile
//
//  The script's versions. Traffic is split between them in the deployments section.
//

import SwiftUI

struct WorkerVersionsSection: View {
    let scriptName: String
    /// Bumped by the screen's pull to refresh and after a deployment.
    let revision: Int

    @Environment(AppState.self) private var app

    @State private var versions: [CFWorkerVersion] = []
    @State private var isLoading = true
    @State private var loadError: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        Group {
            if isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Reading versions…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if let loadError {
                VStack(alignment: .leading, spacing: 6) {
                    Text(loadError)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Try again") {
                        Task { await load() }
                    }
                    .font(.footnote.weight(.semibold))
                }
            } else if versions.isEmpty {
                Text("No versions returned. This script may not use versions yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(versions.prefix(12)) { version in
                    row(version)
                }
            }
        }
        .task { await load() }
        .onChange(of: revision) { _, _ in
            Task { await load() }
        }
    }

    private func row(_ version: CFWorkerVersion) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("Version \(version.number.map(String.init) ?? "—")")
                    .font(.subheadline.weight(.medium))
                if version.id == versions.first?.id {
                    Text("newest")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.cfOrange.opacity(0.15), in: Capsule())
                        .foregroundStyle(Color.cfOrange)
                }
            }
            Text(version.message ?? version.id)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(CFDate.relative(version.createdOn))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        do {
            let list: CFWorkerVersionList = try await CFClient.shared.get(
                "accounts/\(accountID)/workers/scripts/\(scriptName)/versions"
            )
            versions = list.items
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }
}
