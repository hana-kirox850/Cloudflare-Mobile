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
                                title: "Worker bindings, builds and settings live in the dashboard",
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
                EmptyStateView(title: "No Workers", message: "Scripts you deploy appear here.", systemImage: "chevron.left.forwardslash.chevron.right")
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
        .navigationTitle("Workers")
        .navigationBarTitleDisplayMode(.inline)
    }
}
