//
//  SSLView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct SSLView: View {
    let zone: CFZone

    @State private var universalEnabled = false
    @State private var hasUniversal = false
    @State private var encryptionMode = ""
    @State private var minTLS = ""
    @State private var hstsSummary = "—"
    @State private var certificatePacks: [CFCertificatePack] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var notice: String?

    private let encryptionChoices = [
        ("off", "Off"),
        ("flexible", "Flexible"),
        ("full", "Full"),
        ("strict", "Full (strict)")
    ]
    private let tlsChoices = [("1.0", "TLS 1.0"), ("1.1", "TLS 1.1"), ("1.2", "TLS 1.2"), ("1.3", "TLS 1.3")]

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView(label: "Reading SSL/TLS settings…")
            } else {
                List {
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Encryption mode")
                                    .font(.subheadline.weight(.medium))
                                Text("How Cloudflare talks to your origin")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Menu {
                                ForEach(encryptionChoices, id: \.0) { choice in
                                    Button {
                                        Task { await setSetting("ssl", value: choice.0, label: choice.1) }
                                    } label: {
                                        if encryptionMode == choice.0 {
                                            Label(choice.1, systemImage: "checkmark")
                                        } else {
                                            Text(choice.1)
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(encryptionChoices.first { $0.0 == encryptionMode }?.1 ?? encryptionMode)
                                        .font(.subheadline)
                                        .foregroundStyle(Color.cfOrange)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption2)
                                }
                            }
                        }

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Minimum TLS version")
                                    .font(.subheadline.weight(.medium))
                                Text("Oldest version accepted at the edge")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Menu {
                                ForEach(tlsChoices, id: \.0) { choice in
                                    Button {
                                        Task { await setSetting("min_tls_version", value: choice.0, label: choice.1) }
                                    } label: {
                                        if minTLS == choice.0 {
                                            Label(choice.1, systemImage: "checkmark")
                                        } else {
                                            Text(choice.1)
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(tlsChoices.first { $0.0 == minTLS }?.1 ?? minTLS)
                                        .font(.subheadline)
                                        .foregroundStyle(Color.cfOrange)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption2)
                                }
                            }
                        }
                    } header: {
                        Text("Encryption")
                    }

                    Section("Universal SSL") {
                        if hasUniversal {
                            Toggle("Universal SSL certificate", isOn: Binding(
                                get: { universalEnabled },
                                set: { newValue in Task { await setUniversalSSL(newValue) } }
                            ))
                        } else {
                            Text("Universal SSL state is not available with this token.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        KeyValueRow(label: "HSTS", value: hstsSummary)
                    }

                    Section("Certificates") {
                        if certificatePacks.isEmpty {
                            Text("No certificate packs returned.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(certificatePacks) { pack in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(pack.type?.replacingOccurrences(of: "_", with: " ").capitalized ?? "Certificate")
                                            .font(.subheadline.weight(.medium))
                                        Spacer()
                                        Text(pack.status?.capitalized ?? "—")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let hosts = pack.hosts, !hosts.isEmpty {
                                        Text(hosts.joined(separator: ", "))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let expires = pack.expiresOn {
                                        Text("expires \(CFDate.short(expires))")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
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
                        DashboardLinkRow(title: "Order and upload certificates in the dashboard", url: DashboardLink.zone(zone, path: "/ssl-tls"))
                        Text("Certificate ordering, custom certificates and mTLS need file uploads and stay on the web.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("SSL/TLS")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .errorAlert($errorMessage)
    }

    private func load() async {
        if let universal: CFUniversalSSL = try? await CFClient.shared.get("zones/\(zone.id)/ssl/universal/settings") {
            universalEnabled = universal.enabled ?? false
            hasUniversal = true
        } else {
            hasUniversal = false
        }

        if let ssl: CFZoneSetting = try? await CFClient.shared.get("zones/\(zone.id)/settings/ssl") {
            encryptionMode = ssl.value.stringValue ?? ""
        }
        if let tls: CFZoneSetting = try? await CFClient.shared.get("zones/\(zone.id)/settings/min_tls_version") {
            minTLS = tls.value.stringValue ?? ""
        }
        if let header: CFZoneSetting = try? await CFClient.shared.get("zones/\(zone.id)/settings/security_header") {
            hstsSummary = describeHSTS(header.value)
        }
        certificatePacks = (try? await CFClient.shared.list("zones/\(zone.id)/ssl/certificate_packs", perPage: 50, maxPages: 2)) ?? []
        isLoading = false
    }

    private func describeHSTS(_ value: CFJSONValue) -> String {
        guard case let .object(root) = value,
              case let .object(hsts)? = root["strict_transport_security"] else { return "Not configured" }
        let enabled = hsts["enabled"]?.boolValue ?? false
        guard enabled else { return "Off" }
        let maxAge = hsts["max_age"]?.intValue ?? 0
        let preload = hsts["preload"]?.boolValue ?? false
        return "On · \(maxAge)s\(preload ? " · preload" : "")"
    }

    private func setSetting(_ id: String, value: String, label: String) async {
        do {
            let updated = try await ZoneSettingsBroker.save(zoneID: zone.id, settingID: id, value: value)
            if id == "ssl" {
                encryptionMode = updated.value.stringValue ?? value
            } else if id == "min_tls_version" {
                minTLS = updated.value.stringValue ?? value
            }
            notice = "\(label) saved."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func setUniversalSSL(_ enabled: Bool) async {
        let previous = universalEnabled
        universalEnabled = enabled
        do {
            let _: CFUniversalSSL = try await CFClient.shared.patch("zones/\(zone.id)/ssl/universal/settings", json: ["enabled": enabled])
            notice = enabled ? "Universal SSL enabled." : "Universal SSL disabled."
        } catch {
            universalEnabled = previous
            errorMessage = error.localizedDescription
        }
    }
}
