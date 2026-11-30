//
//  WorkerAnalyticsView.swift
//  Cloudflare Mobile
//
//  Invocations, errors and CPU time for one Worker.
//

import SwiftUI

struct WorkerAnalyticsView: View {
    let scriptName: String

    @Environment(AppState.self) private var app
    @State private var range: GQLRange = .day
    @State private var snapshot: WorkerAnalytics?
    @State private var isLoading = true
    @State private var errorText: String?

    var body: some View {
        Group {
            if isLoading, snapshot == nil {
                LoadingStateView(label: "Querying Workers analytics…")
            } else if let errorText, snapshot == nil {
                ErrorStateView(message: errorText) {
                    Task { await load() }
                }
            } else if let snapshot {
                content(snapshot)
            } else {
                EmptyStateView(title: "No data", message: "Cloudflare returned nothing for this window.", systemImage: "chart.bar")
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Analytics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(GQLRange.allCases) { option in
                        Button {
                            range = option
                            Task { await load() }
                        } label: {
                            if option == range {
                                Label("Last \(option.title)", systemImage: "checkmark")
                            } else {
                                Text("Last \(option.title)")
                            }
                        }
                    }
                } label: {
                    Text("Last \(range.title)")
                        .font(.footnote.weight(.medium))
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func content(_ snapshot: WorkerAnalytics) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    StatTile(
                        title: "Requests",
                        value: CFFormat.compact(snapshot.requests),
                        caption: "last \(range.title)"
                    )
                    StatTile(
                        title: "Errors",
                        value: CFFormat.compact(snapshot.errors),
                        caption: snapshot.requests > 0 ? CFFormat.percent(snapshot.errorRate) : "—",
                        tint: snapshot.errors > 0 ? .red : .primary
                    )
                }
                HStack(spacing: 10) {
                    StatTile(
                        title: "Subrequests",
                        value: CFFormat.compact(snapshot.subrequests),
                        caption: "fetches and bindings"
                    )
                    StatTile(
                        title: "CPU p50",
                        value: cpu(snapshot.cpuP50),
                        caption: snapshot.cpuP99.map { "p99 \(cpu($0))" } ?? "not reported"
                    )
                }
                SectionCard {
                    Text("Workers analytics are sampled and may group several invocations together; the dashboard reads the same dataset.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
    }

    private func cpu(_ micros: Double?) -> String {
        guard let micros else { return "—" }
        if micros >= 1_000 { return String(format: "%.1f ms", micros / 1_000) }
        return String(format: "%.0f µs", micros)
    }

    private func load() async {
        if snapshot == nil { isLoading = true }
        do {
            snapshot = try await CFAnalytics.worker(
                accountID: app.accountID ?? "",
                scriptName: scriptName,
                range: range
            )
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}
