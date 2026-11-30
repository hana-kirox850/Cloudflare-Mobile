//
//  StorageTab.swift
//  Cloudflare Mobile
//

import SwiftUI

struct StorageTab: View {
    @Environment(AppState.self) private var app

    var body: some View {
        NavigationStack {
            Group {
                if app.accountID != nil {
                    List {
                        Section("Storage") {
                            NavigationLink {
                                KVView()
                            } label: {
                                DisclosureRow(title: "KV", subtitle: "Namespaces, keys, metadata and expiration", systemImage: "key.horizontal")
                            }
                            NavigationLink {
                                R2View()
                            } label: {
                                DisclosureRow(title: "R2", subtitle: "Object storage buckets", systemImage: "shippingbox")
                            }
                            NavigationLink {
                                D1View()
                            } label: {
                                DisclosureRow(title: "D1", subtitle: "Databases, SQL, exports and time travel", systemImage: "cylinder.split.1x2")
                            }
                            NavigationLink {
                                QueuesView()
                            } label: {
                                DisclosureRow(title: "Queues", subtitle: "Queue backlog and consumers", systemImage: "tray.2")
                            }
                        }

                        Section {
                            DashboardLinkRow(
                                title: "R2 metrics, Images and Stream",
                                url: DashboardLink.account(app.accountID, path: "/r2")
                            )
                            Text("Objects are browsed, uploaded and downloaded per bucket. R2 metrics, Images and Stream stay on the web.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listStyle(.insetGrouped)
                } else {
                    NoAccountStateView()
                }
            }
            .navigationTitle("Storage")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    AccountMenu()
                }
            }
        }
    }
}
