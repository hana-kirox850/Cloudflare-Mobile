//
//  ZoneSettingsView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct ZoneSettingsView: View {
    let zone: CFZone

    @State private var settings: [String: CFZoneSetting] = [:]
    @State private var isLoading = true
    @State private var pending: Set<String> = []
    @State private var errorMessage: String?

    private let groups: [(String, [String])] = [
        ("Encryption", ["ssl", "min_tls_version", "tls_1_3", "always_use_https", "automatic_https_rewrites", "opportunistic_encryption"]),
        ("Caching", ["cache_level", "browser_cache_ttl", "edge_cache_ttl", "development_mode"]),
        ("Speed", ["rocket_loader", "brotli", "early_hints", "http3", "0rtt", "mirage"]),
        ("Security & access", ["security_level", "pseudo_ipv4", "websockets", "ip_geolocation", "hotlink_protection", "email_obfuscation", "server_side_exclude"])
    ]

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Reading zone settings…")
            } else {
                List {
                    ForEach(groups, id: \.0) { group in
                        Section(group.0) {
                            ForEach(specs(in: group.1)) { spec in
                                row(for: spec)
                            }
                        }
                    }
                    Section {
                        Text("Settings the API does not expose as a simple value (HSTS object, cipher selection) stay in the web dashboard.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        DashboardLinkRow(title: "Open zone settings in the dashboard", url: DashboardLink.zone(zone, path: "/security/settings"))
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Zone settings")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .errorAlert($errorMessage)
    }

    private func specs(in ids: [String]) -> [ZoneSettingSpec] {
        ids.compactMap { id in ZoneSettingsCatalog.all.first { $0.id == id } }
    }

    @ViewBuilder
    private func row(for spec: ZoneSettingSpec) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch spec.control {
            case .toggle:
                Toggle(isOn: Binding(
                    get: { settings[spec.id]?.value.boolValue ?? false },
                    set: { newValue in
                        Task { await update(spec, raw: newValue ? "on" : "off") }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(spec.title)
                            .font(.subheadline.weight(.medium))
                        Text(spec.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            case let .choice(choices):
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(spec.title)
                            .font(.subheadline.weight(.medium))
                        Text(spec.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Menu {
                        ForEach(choices) { choice in
                            Button {
                                Task { await update(spec, raw: choice.value) }
                            } label: {
                                if current(spec) == choice.value {
                                    Label(choice.label, systemImage: "checkmark")
                                } else {
                                    Text(choice.label)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(label(for: spec))
                                .font(.subheadline)
                                .foregroundStyle(Color.cfOrange)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .opacity(pending.contains(spec.id) ? 0.5 : 1)
    }

    private func current(_ spec: ZoneSettingSpec) -> String {
        guard let setting = settings[spec.id] else { return "" }
        switch spec.control {
        case .toggle:
            return setting.value.boolValue == true ? "on" : "off"
        case .choice:
            if spec.numeric, let int = setting.value.intValue { return String(int) }
            return setting.value.stringValue ?? setting.value.displayText
        }
    }

    private func label(for spec: ZoneSettingSpec) -> String {
        let value = current(spec)
        if case let .choice(choices) = spec.control, let match = choices.first(where: { $0.value == value }) {
            return match.label
        }
        return value.isEmpty ? "—" : value
    }

    private func load() async {
        let ids = groups.flatMap(\.1)
        let loaded = await ZoneSettingsBroker.load(zoneID: zone.id, ids: ids)
        settings = loaded
        isLoading = false
    }

    private func update(_ spec: ZoneSettingSpec, raw: String) async {
        let previous = settings[spec.id]
        pending.insert(spec.id)
        settings[spec.id] = CFZoneSetting(id: spec.id, value: .string(raw), editable: true, modifiedOn: nil)
        defer { pending.remove(spec.id) }
        do {
            let updated = try await ZoneSettingsBroker.save(
                zoneID: zone.id,
                settingID: spec.id,
                value: ZoneSettingsBroker.encode(spec: spec, raw: raw)
            )
            settings[spec.id] = updated
        } catch {
            settings[spec.id] = previous
            errorMessage = error.localizedDescription
        }
    }
}
