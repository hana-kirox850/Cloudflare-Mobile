//
//  R2View.swift
//  Cloudflare Mobile
//

import SwiftUI

struct R2View: View {
    @Environment(AppState.self) private var app

    @State private var buckets: [CFR2Bucket] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var newName = ""
    @State private var showsCreate = false
    @State private var pendingDelete: CFR2Bucket?
    @State private var actionError: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Loading buckets…")
            } else if let loadError {
                ErrorStateView(message: loadError) { Task { await load() } }
            } else if buckets.isEmpty {
                EmptyStateView(title: "No R2 buckets", message: "Create a bucket, or open the dashboard for objects.", systemImage: "shippingbox")
            } else {
                List {
                    Section {
                        ForEach(buckets) { bucket in
                            NavigationLink {
                                R2BucketView(bucket: bucket)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(bucket.name)
                                        .font(.body.monospaced())
                                    HStack(spacing: 8) {
                                        Text(bucket.location ?? "automatic")
                                        Text("·")
                                        Text("created \(CFDate.relative(bucket.creationDate))")
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    pendingDelete = bucket
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } footer: {
                        Text("\(buckets.count) bucket\(buckets.count == 1 ? "" : "s")")
                    }

                    Section {
                        DashboardLinkRow(title: "Browse objects in the dashboard", url: DashboardLink.account(accountID, path: "/r2"))
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("R2")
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
        .alert("New bucket", isPresented: $showsCreate) {
            TextField("Bucket name", text: $newName)
                .textInputAutocapitalization(.never)
            Button("Create") { Task { await create() } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete bucket?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { bucket in
            Button("Delete \(bucket.name)", role: .destructive) {
                Task { await delete(bucket) }
            }
        } message: { bucket in
            Text("The bucket and its objects are removed permanently.")
        }
        .errorAlert($actionError)
    }

    private func load() async {
        if buckets.isEmpty { isLoading = true }
        do {
            let loaded: [CFR2Bucket] = try await CFClient.shared.get("accounts/\(accountID)/r2/buckets")
            buckets = loaded.sorted { $0.name < $1.name }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func create() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return }
        do {
            let _: CFR2Bucket = try await CFClient.shared.post("accounts/\(accountID)/r2/buckets", json: ["name": name])
            await load()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func delete(_ bucket: CFR2Bucket) async {
        pendingDelete = nil
        do {
            let _: CFIdentifier = try await CFClient.shared.delete("accounts/\(accountID)/r2/buckets/\(bucket.name)")
            buckets.removeAll { $0.name == bucket.name }
        } catch {
            actionError = error.localizedDescription
        }
    }
}
