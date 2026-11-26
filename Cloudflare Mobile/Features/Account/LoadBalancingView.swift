//
//  LoadBalancingView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct LoadBalancingView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case pools, monitors, balancers
        var id: String { rawValue }
        var title: String {
            switch self {
            case .pools: return "Pools"
            case .monitors: return "Monitors"
            case .balancers: return "Balancers"
            }
        }
    }

    @State private var segment: Segment = .pools

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $segment) {
                ForEach(Segment.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            switch segment {
            case .pools: PoolsView()
            case .monitors: MonitorsView()
            case .balancers: BalancersView()
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Load Balancing")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PoolsView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Loadable {
            let loaded: [CFPool] = try await CFClient.shared.list(
                "accounts/\(app.accountID ?? "")/load_balancers/pools",
                perPage: 50,
                maxPages: 3
            )
            return loaded
        } content: { pools in
            if pools.isEmpty {
                EmptyStateView(title: "No pools", message: "Origin pools appear here.", systemImage: "server.rack")
            } else {
                List {
                    Section {
                        ForEach(pools) { pool in
                            NavigationLink {
                                PoolHealthView(pool: pool)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 8) {
                                        StatusDot(color: pool.healthy == false ? .red : (pool.enabled == false ? .gray : .green))
                                        Text(pool.name)
                                            .font(.subheadline.weight(.medium))
                                    }
                                    Text("\(pool.origins?.count ?? 0) origin\(pool.origins?.count == 1 ? "" : "s") · \(pool.enabled == false ? "disabled" : "enabled")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    } footer: {
                        Text("Tap a pool to check origin health.")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }
}

struct PoolHealthView: View {
    let pool: CFPool

    @Environment(AppState.self) private var app
    @State private var health: CFPoolHealth?
    @State private var isLoading = true

    var body: some View {
        List {
            Section("Pool") {
                KeyValueRow(label: "State", value: pool.enabled == false ? "Disabled" : (pool.healthy == false ? "Unhealthy" : "Healthy"))
                KeyValueRow(label: "Origins", value: "\(pool.origins?.count ?? 0)")
                if let email = pool.notificationEmail {
                    KeyValueRow(label: "Notifications", value: email)
                }
            }

            Section("Origin health") {
                if isLoading {
                    ProgressView()
                } else if let origins = health?.origins, !origins.isEmpty {
                    ForEach(Array(origins.enumerated()), id: \.offset) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                StatusDot(color: item.element.healthy == false ? .red : .green)
                                Text(item.element.name ?? item.element.address ?? "origin")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                if let rtt = item.element.rtt?.latest {
                                    Text("\(Int(rtt)) ms")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if let address = item.element.address {
                                Text(address)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            if let reason = item.element.failureReason, !reason.isEmpty {
                                Text(reason)
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                } else if let origins = pool.origins, !origins.isEmpty {
                    ForEach(Array(origins.enumerated()), id: \.offset) { item in
                        HStack(spacing: 8) {
                            StatusDot(color: item.element.healthy == false ? .red : .green)
                            Text(item.element.address ?? item.element.name ?? "origin")
                                .font(.caption.monospaced())
                        }
                    }
                } else {
                    Text("No origin detail returned.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(pool.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            health = try? await CFClient.shared.get("accounts/\(app.accountID ?? "")/load_balancers/pools/\(pool.id)/health")
            isLoading = false
        }
    }
}

struct MonitorsView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Loadable {
            let loaded: [CFMonitor] = try await CFClient.shared.list(
                "accounts/\(app.accountID ?? "")/load_balancers/monitors",
                perPage: 50,
                maxPages: 3
            )
            return loaded
        } content: { monitors in
            if monitors.isEmpty {
                EmptyStateView(title: "No monitors", message: "Health monitors appear here.", systemImage: "waveform.path.ecg")
            } else {
                List {
                    Section {
                        ForEach(monitors) { monitor in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(monitor.description?.isEmpty == false ? monitor.description! : monitor.id)
                                    .font(.subheadline.weight(.medium))
                                Text(monitor.probeLabel)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 8) {
                                    Text("every \(monitor.interval ?? 60)s")
                                    Text("·")
                                    Text("expects \(monitor.expectedCodes ?? "200")")
                                    Text("·")
                                    Text("\(monitor.retries ?? 2) retries")
                                }
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 2)
                        }
                    } footer: {
                        Text("\(monitors.count) monitor\(monitors.count == 1 ? "" : "s")")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }
}

struct BalancersView: View {
    @Environment(AppState.self) private var app

    @State private var balancers: [CFLoadBalancer] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Loading balancers…")
            } else if let loadError {
                ErrorStateView(message: loadError) { Task { await load() } }
            } else if balancers.isEmpty {
                EmptyStateView(title: "No load balancers", message: "Traffic steering appears here.", systemImage: "arrow.triangle.swap")
            } else {
                List {
                    Section {
                        ForEach(balancers) { balancer in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(balancer.name)
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Toggle("", isOn: Binding(
                                        get: { balancer.enabled ?? false },
                                        set: { newValue in Task { await toggle(balancer, enabled: newValue) } }
                                    ))
                                    .labelsHidden()
                                }
                                HStack(spacing: 8) {
                                    Text(balancer.steeringPolicy?.replacingOccurrences(of: "_", with: " ") ?? "—")
                                    Text("·")
                                    Text("\(balancer.defaultPools?.count ?? 0) pools")
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    } footer: {
                        Text("Toggling a balancer takes it in or out of service immediately.")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .errorAlert($errorMessage)
    }

    private func load() async {
        if balancers.isEmpty { isLoading = true }
        do {
            balancers = try await CFClient.shared.list("accounts/\(accountID)/load_balancers", perPage: 50, maxPages: 3)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func toggle(_ balancer: CFLoadBalancer, enabled: Bool) async {
        do {
            let _: CFLoadBalancer = try await CFClient.shared.patch(
                "accounts/\(accountID)/load_balancers/\(balancer.id)",
                json: ["enabled": enabled]
            )
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
