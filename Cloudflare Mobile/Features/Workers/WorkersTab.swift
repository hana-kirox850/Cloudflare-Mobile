//
//  WorkersTab.swift
//  Cloudflare Mobile
//

import SwiftUI

struct WorkersTab: View {
    @Environment(AppState.self) private var app

    var body: some View {
        NavigationStack {
            Group {
                if app.accountID != nil {
                    List {
                        Section("Compute") {
                            NavigationLink {
                                WorkersListView()
                            } label: {
                                DisclosureRow(title: "Workers", subtitle: "Scripts, routes, deployments, live logs", systemImage: "chevron.left.forwardslash.chevron.right")
                            }
                            NavigationLink {
                                PagesView()
                            } label: {
                                DisclosureRow(title: "Pages", subtitle: "Projects and deployments", systemImage: "doc.on.doc")
                            }
                        }

                        Section {
                            DashboardLinkRow(
                                title: "Worker builds, versions and settings live in the dashboard",
                                url: DashboardLink.account(app.accountID, path: "/workers-and-pages")
                            )
                        }
                    }
                    .listStyle(.insetGrouped)
                } else {
                    NoAccountStateView()
                }
            }
            .navigationTitle("Workers & Pages")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    AccountMenu()
                }
            }
        }
    }
}

struct NoAccountStateView: View {
    var body: some View {
        ContentUnavailableView(
            "No account selected",
            systemImage: "person.crop.circle.badge.questionmark",
            description: Text("The token must be scoped to an account with Account: Read for this screen.")
        )
    }
}

struct WorkersListView: View {
    @Environment(AppState.self) private var app

    @State private var showsCreate = false
    /// Bumped after a Worker is created so the list reloads with it.
    @State private var revision = 0
    @State private var pendingCreated: CFWorkerScript?
    @State private var showsCreatedDetail = false
    @State private var creationWarning: String?

    var body: some View {
        Loadable {
            let loaded: [CFWorkerScript] = try await CFClient.shared.list(
                "accounts/\(app.accountID ?? "")/workers/scripts",
                perPage: 50,
                maxPages: 4
            )
            return loaded
        } content: { scripts in
            if scripts.isEmpty {
                EmptyStateView(title: "No Workers", message: "Tap + to create one from a code file.", systemImage: "chevron.left.forwardslash.chevron.right")
            } else {
                List {
                    Section {
                        ForEach(scripts) { script in
                            NavigationLink {
                                WorkerDetailView(script: script)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(script.id)
                                        .font(.body.weight(.medium))
                                        .lineLimit(1)
                                    Text("modified \(CFDate.relative(script.modifiedOn))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    } footer: {
                        Text("\(scripts.count) script\(scripts.count == 1 ? "" : "s")")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .id(revision)
        .navigationTitle("Workers")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showsCreate = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showsCreate, onDismiss: openCreatedWorker) {
            NewWorkerView { script, warning in
                pendingCreated = script
                creationWarning = warning
            }
        }
        .navigationDestination(isPresented: $showsCreatedDetail) {
            if let pendingCreated {
                WorkerDetailView(script: pendingCreated)
            }
        }
        .onChange(of: showsCreatedDetail) { _, isShowing in
            if !isShowing { pendingCreated = nil }
        }
        .onChange(of: creationWarning) { _, warning in
            // With a warning, the detail screen waits for the alert to be read.
            if warning == nil, pendingCreated != nil, !showsCreatedDetail {
                showsCreatedDetail = true
            }
        }
        .errorAlert($creationWarning)
    }

    /// Pushes the new Worker's screen once the sheet has finished closing.
    private func openCreatedWorker() {
        guard pendingCreated != nil else { return }
        revision += 1
        if creationWarning == nil {
            showsCreatedDetail = true
        }
    }
}

