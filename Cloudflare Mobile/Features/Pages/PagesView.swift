//
//  PagesView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct PagesView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Loadable {
            let loaded: [CFPagesProject] = try await CFClient.shared.list(
                "accounts/\(app.accountID ?? "")/pages/projects",
                perPage: 50,
                maxPages: 4
            )
            return loaded
        } content: { projects in
            if projects.isEmpty {
                EmptyStateView(title: "No Pages projects", message: "Projects appear here after your first deploy.", systemImage: "doc.on.doc")
            } else {
                List {
                    Section {
                        ForEach(projects) { project in
                            NavigationLink {
                                PagesProjectView(project: project)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(project.name)
                                        .font(.body.weight(.medium))
                                    if let deployment = project.latestDeployment {
                                        Text(deployment.stageLabel)
                                            .font(.caption)
                                            .foregroundStyle(deployment.isFailure ? .red : .secondary)
                                    } else {
                                        Text("No deployments yet")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } footer: {
                        Text("\(projects.count) project\(projects.count == 1 ? "" : "s")")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Pages")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PagesProjectView: View {
    let project: CFPagesProject

    @Environment(AppState.self) private var app
    @State private var deployments: [CFPagesDeployment] = []
    @State private var isLoading = true
    @State private var notice: String?
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        List {
            Section("Project") {
                KeyValueRow(label: "Subdomain", value: project.subdomain ?? "—", monospaced: true)
                KeyValueRow(label: "Production branch", value: project.productionBranch ?? "—")
                KeyValueRow(label: "Created", value: CFDate.relative(project.createdOn))
                if let domains = project.domains, !domains.isEmpty {
                    KeyValueRow(label: "Domains", value: domains.joined(separator: ", "))
                }
            }

            if let latest = project.latestDeployment {
                Section("Latest deployment") {
                    KeyValueRow(label: "Stage", value: latest.stageLabel)
                    KeyValueRow(label: "Environment", value: latest.environment ?? "—")
                    KeyValueRow(label: "Created", value: CFDate.relative(latest.createdOn))
                    if let url = latest.url, let destination = URL(string: url) {
                        Link(destination: destination) {
                            Label("Open deployment", systemImage: "safari")
                        }
                    }
                    Button {
                        Task { await retry(latest) }
                    } label: {
                        Label("Retry this deployment", systemImage: "arrow.clockwise")
                    }
                }
            }

            Section("Recent deployments") {
                if isLoading {
                    ProgressView()
                } else if deployments.isEmpty {
                    Text("No deployment history returned.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(deployments.prefix(15)) { deployment in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(deployment.environment?.capitalized ?? "Preview")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text(deployment.latestStage?.status?.capitalized ?? "—")
                                    .font(.caption)
                                    .foregroundStyle(deployment.isFailure ? .red : .secondary)
                            }
                            Text(CFDate.relative(deployment.createdOn))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(deployment.id.prefix(12))
                                .font(.caption2.monospaced())
                                .foregroundStyle(.tertiary)
                        }
                        .swipeActions {
                            Button {
                                Task { await retry(deployment) }
                            } label: {
                                Label("Retry", systemImage: "arrow.clockwise")
                            }
                            .tint(.cfOrange)
                        }
                    }
                }
            }

            Section {
                if let notice {
                    Label(notice, systemImage: "checkmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
                DashboardLinkRow(
                    title: "Build settings and environment variables",
                    url: DashboardLink.account(accountID, path: "/pages/view/\(project.name)")
                )
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .errorAlert($errorMessage)
    }

    private func load() async {
        if let loaded: [CFPagesDeployment] = try? await CFClient.shared.list(
            "accounts/\(accountID)/pages/projects/\(project.name)/deployments",
            perPage: 25,
            maxPages: 2
        ) {
            deployments = loaded
        }
        isLoading = false
    }

    private func retry(_ deployment: CFPagesDeployment) async {
        do {
            let _: CFPagesDeployment = try await CFClient.shared.post(
                "accounts/\(accountID)/pages/projects/\(project.name)/deployments/\(deployment.id)/retry",
                json: [:]
            )
            notice = "Retry requested for \(deployment.id.prefix(8))."
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
