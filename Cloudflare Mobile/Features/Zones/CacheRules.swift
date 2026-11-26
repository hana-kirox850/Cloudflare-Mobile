//
//  CacheRules.swift
//  Cloudflare Mobile
//
//  The cache rules stored in a zone's http_request_cache_settings ruleset.
//

import Foundation

enum CacheRuleSetting: String, CaseIterable, Identifiable {
    case everything
    case bypass
    case origin

    var id: String { rawValue }

    var title: String {
        switch self {
        case .everything: return "Cache everything"
        case .bypass: return "Bypass cache"
        case .origin: return "Honour origin TTLs"
        }
    }

    var detail: String {
        switch self {
        case .everything: return "Store responses at the edge, optionally overriding the origin TTL."
        case .bypass: return "Skip the cache for matching requests."
        case .origin: return "Cache normally and keep the origin's TTL headers."
        }
    }
}

struct CacheRuleDraft {
    var ruleID: String?
    var name: String
    var expression: String
    var setting: CacheRuleSetting
    var edgeTTL: String
    var enabled: Bool

    var isEditing: Bool { ruleID != nil }

    init(zoneName: String) {
        ruleID = nil
        name = ""
        expression = ""
        setting = .everything
        edgeTTL = "14400"
        enabled = true
    }

    init(rule: CFRule) {
        ruleID = rule.id
        name = rule.description ?? ""
        expression = rule.expression ?? ""
        enabled = rule.enabled ?? true
        setting = .origin
        edgeTTL = ""

        if case let .object(values)? = rule.actionParameters {
            if values["cache"]?.boolValue == false {
                setting = .bypass
            } else if case let .object(ttl)? = values["edge_ttl"], let seconds = ttl["default"]?.intValue {
                setting = .everything
                edgeTTL = String(seconds)
            } else {
                setting = .origin
            }
        }
    }

    var summary: String {
        switch setting {
        case .bypass:
            return CacheRuleSetting.bypass.title
        case .origin:
            if let seconds = parsedTTL { return "Honour origin TTLs · edge override \(Self.duration(seconds))" }
            return CacheRuleSetting.origin.title
        case .everything:
            if let seconds = parsedTTL { return "Cache everything · edge TTL \(Self.duration(seconds))" }
            return CacheRuleSetting.everything.title
        }
    }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var parsedTTL: Int? {
        let trimmed = edgeTTL.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let value = Int(trimmed), value > 0 else { return nil }
        return value
    }

    func payload(includeID: Bool) -> [String: Any] {
        var parameters: [String: Any] = [:]
        switch setting {
        case .bypass:
            parameters["cache"] = false
        case .origin:
            parameters["cache"] = true
        case .everything:
            parameters["cache"] = true
        }

        if setting != .bypass, let seconds = parsedTTL {
            parameters["edge_ttl"] = [
                "mode": "override_origin",
                "default": seconds
            ]
        }

        var body: [String: Any] = [
            "action": "set_cache_settings",
            "action_parameters": parameters,
            "expression": expression.trimmingCharacters(in: .whitespacesAndNewlines),
            "description": name.trimmingCharacters(in: .whitespacesAndNewlines),
            "enabled": enabled
        ]
        if includeID, let ruleID {
            body["id"] = ruleID
        }
        return body
    }

    static func duration(_ seconds: Int) -> String {
        if seconds % 86_400 == 0 { return "\(seconds / 86_400)d" }
        if seconds % 3_600 == 0 { return "\(seconds / 3_600)h" }
        if seconds % 60 == 0 { return "\(seconds / 60)m" }
        return "\(seconds)s"
    }
}

struct CacheRulesService {
    let zoneID: String

    struct Snapshot {
        var rulesetID: String?
        var rules: [CFRule] = []
    }

    func load() async throws -> Snapshot {
        let rulesets: [CFRuleset] = try await CFClient.shared.get("zones/\(zoneID)/rulesets")
        guard let entry = rulesets.first(where: { $0.phase == "http_request_cache_settings" }) else {
            return Snapshot(rulesetID: nil, rules: [])
        }
        let detail: CFRuleset = try await CFClient.shared.get("zones/\(zoneID)/rulesets/\(entry.id)")
        return Snapshot(rulesetID: entry.id, rules: detail.rules ?? [])
    }

    func createRule(rulesetID: String, draft: CacheRuleDraft) async throws -> CFRule {
        try await CFClient.shared.post(
            "zones/\(zoneID)/rulesets/\(rulesetID)/rules",
            json: draft.payload(includeID: false)
        )
    }

    /// Zones without a cache ruleset need one before the first rule can live there.
    func createRuleset(draft: CacheRuleDraft) async throws -> CFRuleset {
        let body: [String: Any] = [
            "name": "Cache rules",
            "kind": "zone",
            "phase": "http_request_cache_settings",
            "rules": [draft.payload(includeID: false)]
        ]
        return try await CFClient.shared.post("zones/\(zoneID)/rulesets", json: body)
    }

    func updateRule(rulesetID: String, ruleID: String, draft: CacheRuleDraft) async throws -> CFRule {
        try await CFClient.shared.patch(
            "zones/\(zoneID)/rulesets/\(rulesetID)/rules/\(ruleID)",
            json: draft.payload(includeID: false)
        )
    }

    func setEnabled(rulesetID: String, ruleID: String, enabled: Bool) async throws {
        let _: CFRuleset = try await CFClient.shared.patch(
            "zones/\(zoneID)/rulesets/\(rulesetID)/rules/\(ruleID)",
            json: ["enabled": enabled]
        )
    }

    func deleteRule(rulesetID: String, ruleID: String) async throws {
        let _: CFIdentifier = try await CFClient.shared.delete(
            "zones/\(zoneID)/rulesets/\(rulesetID)/rules/\(ruleID)"
        )
    }

    /// Order is the array order, so reordering rewrites the ruleset with the new sequence.
    func replaceRules(rulesetID: String, rules: [CFRule]) async throws {
        let payload: [String: Any] = ["rules": rules.map { rule in
            var body: [String: Any] = [
                "id": rule.id,
                "action": rule.action ?? "set_cache_settings",
                "enabled": rule.enabled ?? true
            ]
            if let expression = rule.expression { body["expression"] = expression }
            if let description = rule.description { body["description"] = description }
            if let parameters = rule.actionParameters { body["action_parameters"] = parameters.anyValue }
            return body
        }]
        let _: CFRuleset = try await CFClient.shared.put("zones/\(zoneID)/rulesets/\(rulesetID)", json: payload)
    }
}
