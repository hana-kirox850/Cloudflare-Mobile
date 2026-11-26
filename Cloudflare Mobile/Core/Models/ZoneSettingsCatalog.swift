//
//  ZoneSettingsCatalog.swift
//  Cloudflare Mobile
//
//  The zone settings the app exposes, plus the loader/saver in front of them.
//

import Foundation

struct ZoneSettingSpec: Identifiable {
    enum Control {
        case toggle
        case choice([Choice])
    }

    struct Choice: Identifiable, Hashable {
        let value: String
        let label: String
        var id: String { value }
    }

    let id: String
    let title: String
    let detail: String
    let control: Control
    var numeric: Bool = false
}

enum ZoneSettingsCatalog {
    static let all: [ZoneSettingSpec] = [
        // Encryption
        ZoneSettingSpec(id: "ssl", title: "SSL mode", detail: "How Cloudflare connects to your origin", control: .choice([
            .init(value: "off", label: "Off"),
            .init(value: "flexible", label: "Flexible"),
            .init(value: "full", label: "Full"),
            .init(value: "strict", label: "Full (strict)")
        ])),
        ZoneSettingSpec(id: "min_tls_version", title: "Minimum TLS version", detail: "Oldest TLS version accepted at the edge", control: .choice([
            .init(value: "1.0", label: "TLS 1.0"),
            .init(value: "1.1", label: "TLS 1.1"),
            .init(value: "1.2", label: "TLS 1.2"),
            .init(value: "1.3", label: "TLS 1.3")
        ])),
        ZoneSettingSpec(id: "tls_1_3", title: "TLS 1.3", detail: "Accept TLS 1.3 connections", control: .toggle),
        ZoneSettingSpec(id: "always_use_https", title: "Always Use HTTPS", detail: "Redirect http:// requests to https://", control: .toggle),
        ZoneSettingSpec(id: "automatic_https_rewrites", title: "Automatic HTTPS Rewrites", detail: "Fix mixed content on your pages", control: .toggle),
        ZoneSettingSpec(id: "opportunistic_encryption", title: "Opportunistic Encryption", detail: "Serve HTTP/2 over plaintext connections", control: .toggle),

        // Caching
        ZoneSettingSpec(id: "cache_level", title: "Caching level", detail: "How much Cloudflare caches by default", control: .choice([
            .init(value: "bypass", label: "No query string"),
            .init(value: "basic", label: "Standard"),
            .init(value: "simplified", label: "Ignore query string"),
            .init(value: "aggressive", label: "Cache everything")
        ])),
        ZoneSettingSpec(id: "browser_cache_ttl", title: "Browser cache TTL", detail: "How long browsers keep assets", control: .choice([
            .init(value: "0", label: "Respect existing headers"),
            .init(value: "60", label: "1 minute"),
            .init(value: "300", label: "5 minutes"),
            .init(value: "1800", label: "30 minutes"),
            .init(value: "3600", label: "1 hour"),
            .init(value: "14400", label: "4 hours"),
            .init(value: "86400", label: "1 day"),
            .init(value: "604800", label: "1 week")
        ]), numeric: true),
        ZoneSettingSpec(id: "edge_cache_ttl", title: "Edge cache TTL", detail: "How long the edge keeps objects", control: .choice([
            .init(value: "60", label: "1 minute"),
            .init(value: "300", label: "5 minutes"),
            .init(value: "1800", label: "30 minutes"),
            .init(value: "3600", label: "1 hour"),
            .init(value: "86400", label: "1 day"),
            .init(value: "2592000", label: "1 month")
        ]), numeric: true),
        ZoneSettingSpec(id: "development_mode", title: "Development mode", detail: "Bypass the cache while you work on origin", control: .toggle),

        // Speed
        ZoneSettingSpec(id: "rocket_loader", title: "Rocket Loader", detail: "Defer JavaScript execution", control: .toggle),
        ZoneSettingSpec(id: "brotli", title: "Brotli", detail: "Serve Brotli-compressed responses", control: .toggle),
        ZoneSettingSpec(id: "early_hints", title: "Early Hints", detail: "Send 103 responses before the main document", control: .toggle),
        ZoneSettingSpec(id: "http3", title: "HTTP/3", detail: "QUIC-based transport at the edge", control: .toggle),
        ZoneSettingSpec(id: "0rtt", title: "0-RTT connection resumption", detail: "Faster reconnects for returning visitors", control: .toggle),
        ZoneSettingSpec(id: "mirage", title: "Mirage", detail: "Optimise images for mobile visitors", control: .toggle),

        // Security & access
        ZoneSettingSpec(id: "security_level", title: "Security level", detail: "How aggressively to challenge visitors", control: .choice([
            .init(value: "off", label: "Essentially off"),
            .init(value: "essentially_off", label: "Essentially off"),
            .init(value: "low", label: "Low"),
            .init(value: "medium", label: "Medium"),
            .init(value: "high", label: "High"),
            .init(value: "under_attack", label: "I'm under attack!")
        ])),
        ZoneSettingSpec(id: "pseudo_ipv4", title: "Pseudo IPv4", detail: "Give IPv6 visitors an IPv4-compatible header", control: .choice([
            .init(value: "off", label: "Off"),
            .init(value: "overwrite", label: "Overwrite headers"),
            .init(value: "add_header", label: "Add header")
        ])),
        ZoneSettingSpec(id: "websockets", title: "WebSockets", detail: "Allow WebSocket connections", control: .toggle),
        ZoneSettingSpec(id: "ip_geolocation", title: "IP Geolocation", detail: "Add visitor country to requests", control: .toggle),
        ZoneSettingSpec(id: "hotlink_protection", title: "Hotlink protection", detail: "Block third sites from embedding your assets", control: .toggle),
        ZoneSettingSpec(id: "email_obfuscation", title: "Email obfuscation", detail: "Hide email addresses from scrapers", control: .toggle),
        ZoneSettingSpec(id: "server_side_exclude", title: "Server-side excludes", detail: "Drop requests for nonexistent files early", control: .toggle)
    ]
}

enum ZoneSettingsBroker {
    static func load(zoneID: String, ids: [String]) async -> [String: CFZoneSetting] {
        await withTaskGroup(of: (String, CFZoneSetting?).self) { group in
            for id in ids {
                group.addTask {
                    let setting: CFZoneSetting? = try? await CFClient.shared.get("zones/\(zoneID)/settings/\(id)")
                    return (id, setting)
                }
            }
            var collected: [String: CFZoneSetting] = [:]
            for await (id, setting) in group {
                if let setting { collected[id] = setting }
            }
            return collected
        }
    }

    static func save(zoneID: String, settingID: String, value: Any) async throws -> CFZoneSetting {
        try await CFClient.shared.patch("zones/\(zoneID)/settings/\(settingID)", json: ["value": value])
    }

    static func encode(spec: ZoneSettingSpec, raw: String) -> Any {
        switch spec.control {
        case .toggle:
            return raw
        case .choice:
            if spec.numeric, let int = Int(raw) { return int }
            return raw
        }
    }
}
