//
//  QueuesView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct QueuesView: View {
    @Environment(AppState.self) private var app

    @State private var queues: [CFQueue] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var newName = ""
    @State private var showsCreate = false
    @State private var pendingDelete: CFQueue?
    @State private var actionError: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Loading queues…")
            } else if let loadError {
                ErrorStateView(message: loadError) { Task { await load() } }
            } else if queues.isEmpty {
                EmptyStateView(title: "No queues", message: "Create a queue to decouple your Workers.", systemImage: "tray.2")
            } else {
                List {
                    Section {
                        ForEach(queues) { queue in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(queue.queueName)
                                    .font(.body.monospaced())
                                HStack(spacing: 8) {
                                    Text("\(queue.consumersTotalCount ?? 0) consumers")
                                    Text("·")
                                    Text("\(queue.producersTotalCount ?? 0) producers")
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    pendingDelete = queue
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } footer: {
                        Text("\(queues.count) queue\(queues.count == 1 ? "" : "s")")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Queues")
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
        .alert("New queue", isPresented: $showsCreate) {
            TextField("Queue name", text: $newName)
                .textInputAutocapitalization(.never)
            Button("Create") { Task { await create() } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete queue?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { queue in
            Button("Delete \(queue.queueName)", role: .destructive) {
                Task { await delete(queue) }
            }
        } message: { _ in
            Text("Messages still in the queue are discarded.")
        }
        .errorAlert($actionError)
    }

    private func load() async {
        if queues.isEmpty { isLoading = true }
        do {
            queues = try await CFClient.shared.list("accounts/\(accountID)/queues", perPage: 50, maxPages: 4)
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
            let _: CFQueue = try await CFClient.shared.post("accounts/\(accountID)/queues", json: ["queue_name": name])
            await load()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func delete(_ queue: CFQueue) async {
        pendingDelete = nil
        do {
            let _: CFIdentifier = try await CFClient.shared.delete("accounts/\(accountID)/queues/\(queue.queueId)")
            queues.removeAll { $0.queueId == queue.queueId }
        } catch {
            actionError = error.localizedDescription
        }
    }
}
