//
//  DNSBulk.swift
//  Cloudflare Mobile
//
//  Planning and applying bulk changes to a zone's DNS records.
//

import Foundation

enum DNSImportKind: String, Hashable {
    case add
    case replace
    case skip
}

enum DNSImportAction {
    case add
    case replace(existingID: String, existingProxied: Bool?)
    case skip
}

struct DNSImportRow: Identifiable {
    let id = UUID()
    let line: Int
    let type: String
    let name: String
    let content: String
    let ttl: Int?
    let priority: Int?
    let flags: Int?
    let tag: String?
    let action: DNSImportAction
    let note: String

    var kind: DNSImportKind {
        switch action {
        case .add: return .add
        case .replace: return .replace
        case .skip: return .skip
        }
    }
}

struct DNSImportPlan: Identifiable {
    let id = UUID()
    let fileName: String
    let rows: [DNSImportRow]
}

enum DNSImportPlanner {
    /// Compares a parsed zone file with the zone's current records. Nothing is written here.
    static func plan(parsed: BindParseResult, existing: [CFDNSRecord], zoneName: String) -> [DNSImportRow] {
        let zone = BindZoneParser.normalizeName(zoneName)
        var rows: [DNSImportRow] = []
        var seen = Set<String>()

        for skipped in parsed.skipped {
            rows.append(DNSImportRow(
                line: skipped.line,
                type: "—",
                name: "",
                content: skipped.text,
                ttl: nil,
                priority: nil,
                flags: nil,
                tag: nil,
                action: .skip,
                note: skipped.reason
            ))
        }

        for record in parsed.records {
            let inZone = record.name == zone || record.name.hasSuffix("." + zone)
            guard inZone else {
                rows.append(row(record, action: .skip, note: "Outside \(zone)"))
                continue
            }

            let key = identity(of: record)
            guard !seen.contains(key) else {
                rows.append(row(record, action: .skip, note: "Repeated in the file"))
                continue
            }
            seen.insert(key)

            let sameName = existing.filter {
                BindZoneParser.normalizeName($0.name) == record.name && $0.type == record.type
            }

            // The same record already exists: keep it, or update its TTL in place.
            if let match = sameName.first(where: { identity(of: $0) == key }) {
                if let wanted = record.ttl, let current = match.ttl, wanted != current {
                    rows.append(row(
                        record,
                        action: .replace(existingID: match.id, existingProxied: match.proxied),
                        note: "TTL changes from \(ttlText(current)) to \(ttlText(wanted))"
                    ))
                } else {
                    rows.append(row(record, action: .skip, note: "Already in the zone"))
                }
                continue
            }

            // A name can only have one CNAME, so a new target replaces the old one.
            if record.type == "CNAME", let current = sameName.first {
                rows.append(row(
                    record,
                    action: .replace(existingID: current.id, existingProxied: current.proxied),
                    note: "Target changes from \(current.content)"
                ))
                continue
            }

            rows.append(row(record, action: .add, note: "New record"))
        }

        return rows.sorted { $0.line < $1.line }
    }

    // MARK: - Identity

    static func identity(of record: BindRecord) -> String {
        let content = record.type == "CAA"
            ? "\(record.flags ?? 0) \(record.tag ?? "") \(record.content)"
            : record.content
        return key(type: record.type, name: record.name, content: content, priority: record.priority)
    }

    static func identity(of existing: CFDNSRecord) -> String {
        key(type: existing.type, name: existing.name, content: existing.content, priority: existing.priority)
    }

    private static func key(type: String, name: String, content: String, priority: Int?) -> String {
        var value = type + "|" + BindZoneParser.normalizeName(name) + "|" + normalizeText(content)
        if type == "MX", let priority {
            value += "|\(priority)"
        }
        return value
    }

    private static func normalizeText(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "")
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    private static func ttlText(_ seconds: Int) -> String {
        seconds == 1 ? "auto" : "\(seconds)s"
    }

    private static func row(_ record: BindRecord, action: DNSImportAction, note: String) -> DNSImportRow {
        DNSImportRow(
            line: record.line,
            type: record.type,
            name: record.name,
            content: record.content,
            ttl: record.ttl,
            priority: record.priority,
            flags: record.flags,
            tag: record.tag,
            action: action,
            note: note
        )
    }
}

enum DNSBatch {
    private static let chunkSize = 50

    static func isProxyable(_ record: CFDNSRecord) -> Bool {
        ["A", "AAAA", "CNAME"].contains(record.type) && record.proxiable != false
    }

    /// Writes the additions and replacements from a plan with the zone's batch endpoint.
    static func applyImport(zoneID: String, rows: [DNSImportRow]) async throws -> (added: Int, replaced: Int) {
        var posts: [[String: Any]] = []
        var patches: [[String: Any]] = []

        for row in rows {
            switch row.action {
            case .add:
                posts.append(payload(row, existingID: nil, proxied: nil))
            case let .replace(existingID, existingProxied):
                patches.append(payload(row, existingID: existingID, proxied: existingProxied))
            case .skip:
                continue
            }
        }

        try await send(zoneID: zoneID, key: "posts", operations: posts)
        try await send(zoneID: zoneID, key: "patches", operations: patches)
        return (posts.count, patches.count)
    }

    /// Switches proxy status on the records that can take it and aren't already in that state.
    static func setProxied(zoneID: String, records: [CFDNSRecord], proxied: Bool) async throws -> Int {
        let changing = records.filter { isProxyable($0) && ($0.proxied ?? false) != proxied }
        let operations = changing.map { record -> [String: Any] in
            ["id": record.id, "proxied": proxied]
        }
        try await send(zoneID: zoneID, key: "patches", operations: operations)
        return changing.count
    }

    static func delete(zoneID: String, records: [CFDNSRecord]) async throws {
        let operations = records.map { record -> [String: Any] in
            ["id": record.id]
        }
        try await send(zoneID: zoneID, key: "deletes", operations: operations)
    }

    private static func payload(_ row: DNSImportRow, existingID: String?, proxied: Bool?) -> [String: Any] {
        var body: [String: Any] = [
            "type": row.type,
            "name": row.name,
            "ttl": row.ttl ?? 1
        ]
        if let existingID {
            body["id"] = existingID
        }
        if ["A", "AAAA", "CNAME"].contains(row.type) {
            body["proxied"] = proxied ?? false
        }
        switch row.type {
        case "MX":
            body["content"] = row.content
            body["priority"] = row.priority ?? 10
        case "CAA":
            body["data"] = ["flags": row.flags ?? 0, "tag": row.tag ?? "issue", "value": row.content] as [String: Any]
        default:
            body["content"] = row.content
        }
        return body
    }

    private static func send(zoneID: String, key: String, operations: [[String: Any]]) async throws {
        var start = 0
        while start < operations.count {
            let end = min(start + chunkSize, operations.count)
            let body: [String: Any] = [key: Array(operations[start..<end])]
            let _: CFEmpty = try await CFClient.shared.post("zones/\(zoneID)/dns_records/batch", json: body)
            start = end
        }
    }
}
