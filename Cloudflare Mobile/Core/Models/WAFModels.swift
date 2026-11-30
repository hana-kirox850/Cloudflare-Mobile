//
//  WAFModels.swift
//  Cloudflare Mobile
//
//  Custom WAF rules, managed ruleset deployments and rate limiting rules.
//

import Foundation

// MARK: - Custom rule actions

struct WAFActionOption: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
}

enum WAFActionCatalog {
    /// The actions the dashboard offers when creating a custom rule.
    static let options: [WAFActionOption] = [
        WAFActionOption(
            id: "block",
            title: "Block",
            detail: "Stop the request at the edge. It never reaches the origin."
        ),
        WAFActionOption(
            id: "managed_challenge",
            title: "Managed Challenge",
            detail: "Cloudflare decides per request whether a challenge is needed; most people never see one."
        ),
        WAFActionOption(
            id: "js_challenge",
            title: "JS Challenge",
            detail: "Run a short non-interactive JavaScript check before serving the request."
        ),
        WAFActionOption(
            id: "challenge",
            title: "Interactive Challenge",
            detail: "Ask the visitor to solve a challenge page."
        ),
        WAFActionOption(
            id: "log",
            title: "Log",
            detail: "Record the match in firewall events and let the request through."
        ),
        WAFActionOption(
            id: "skip",
            title: "Skip",
            detail: "Stop evaluating the WAF products you choose for matching requests."
        )
    ]

    /// `allow` is legacy: older rules still carry it, but new rules use Skip.
    static let legacy: [WAFActionOption] = [
        WAFActionOption(
            id: "allow",
            title: "Allow (legacy)",
            detail: "Older rules let matching requests past the remaining custom rules."
        )
    ]

    static func title(for action: String?) -> String {
        guard let action, !action.isEmpty else { return "Block" }
        if let match = (options + legacy).first(where: { $0.id == action }) { return match.title }
        return action.replacingOccurrences(of: "_", with: " ").capitalized
    }

    static func detail(for action: String?) -> String {
        guard let action, !action.isEmpty else { return options[0].detail }
        return (options + legacy).first(where: { $0.id == action })?.detail ?? "This action was set outside the app."
    }

    static func isLegacy(_ action: String?) -> Bool {
        action == "allow"
    }
}

struct WAFSkipPhaseOption: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
}

enum WAFSkipPhaseCatalog {
    static let options: [WAFSkipPhaseOption] = [
        WAFSkipPhaseOption(
            id: "http_request_firewall_managed",
            title: "Managed rules",
            detail: "Cloudflare and OWASP managed rulesets."
        ),
        WAFSkipPhaseOption(
            id: "http_ratelimit",
            title: "Rate limiting",
            detail: "This zone's rate limiting rules."
        ),
        WAFSkipPhaseOption(
            id: "http_request_sbfm",
            title: "Super Bot Fight Mode",
            detail: "Bot Fight Mode rules."
        )
    ]

    static func title(for phase: String) -> String {
        options.first(where: { $0.id == phase })?.title
            ?? phase.replacingOccurrences(of: "_", with: " ")
    }
}

enum WAFDuration {
    static func short(_ seconds: Int) -> String {
        if seconds <= 0 { return "0s" }
        if seconds % 3_600 == 0 { return "\(seconds / 3_600)h" }
        if seconds % 60 == 0 { return "\(seconds / 60)m" }
        return "\(seconds)s"
    }
}

// MARK: - Custom rule draft

struct WAFCustomRuleDraft {
    var ruleID: String?
    var ref: String?
    var name: String
    var expression: String
    var action: String
    var enabled: Bool

    /// Block with a response of our own instead of Cloudflare's block page.
    var sendsResponse: Bool
    var responseStatus: String
    var responseContentType: String
    var responseBody: String

    /// Skip targets.
    var skipsRemainingCustomRules: Bool
    var skipPhases: Set<String>

    /// Parameters set on the dashboard that this screen does not model, kept so
    /// that editing a rule on the phone cannot quietly strip them.
    private var existingParameters: CFJSONValue?
    private var existingLogging: CFJSONValue?
    private var originalAction: String

    init() {
        ruleID = nil
        ref = nil
        name = ""
        expression = ""
        action = "block"
        enabled = true
        sendsResponse = false
        responseStatus = "403"
        responseContentType = "text/html"
        responseBody = ""
        skipsRemainingCustomRules = false
        skipPhases = []
        existingParameters = nil
        existingLogging = nil
        originalAction = "block"
    }

    init(rule: CFRule) {
        ruleID = rule.id
        ref = rule.ref
        name = rule.description ?? ""
        expression = rule.expression ?? ""
        action = rule.action ?? "block"
        enabled = rule.enabled ?? true
        sendsResponse = false
        responseStatus = "403"
        responseContentType = "text/html"
        responseBody = ""
        skipsRemainingCustomRules = false
        skipPhases = []
        existingParameters = rule.actionParameters
        existingLogging = rule.logging
        originalAction = rule.action ?? "block"

        if case let .object(values)? = rule.actionParameters {
            if case let .object(response)? = values["response"] {
                sendsResponse = true
                if let code = response["status_code"]?.intValue { responseStatus = String(code) }
                if let type = response["content_type"]?.stringValue, !type.isEmpty { responseContentType = type }
                if let body = response["content"]?.stringValue { responseBody = body }
            }
            if values["ruleset"]?.stringValue == "current" { skipsRemainingCustomRules = true }
            if case let .array(phases)? = values["phases"] {
                skipPhases = Set(phases.compactMap { $0.stringValue })
            }
        }
    }

    var isEditing: Bool { ruleID != nil }

    var isValid: Bool {
        guard !trimmedName.isEmpty, !trimmedExpression.isEmpty else { return false }
        if action == "block", sendsResponse {
            guard let code = Int(responseStatus.trimmingCharacters(in: .whitespaces)),
                  (100...599).contains(code) else { return false }
        }
        if action == "skip" {
            return skipsRemainingCustomRules || !skipPhases.isEmpty
        }
        return true
    }

    var summary: String {
        if action == "skip" {
            var targets: [String] = []
            if skipsRemainingCustomRules { targets.append("remaining custom rules") }
            targets.append(contentsOf: skipPhases.sorted().map { WAFSkipPhaseCatalog.title(for: $0) })
            return targets.isEmpty ? "Skip" : "Skips " + targets.joined(separator: ", ")
        }
        if action == "block", sendsResponse {
            return "Block · \(responseStatus) response"
        }
        return WAFActionCatalog.title(for: action)
    }

    /// True when the rule also carries skip targets the editor does not show.
    var carriesHiddenSkipTargets: Bool {
        guard case let .object(values)? = existingParameters else { return false }
        return values["rulesets"] != nil || values["products"] != nil
    }

    func payload(includeID: Bool) -> [String: Any] {
        var body: [String: Any] = [
            "action": action,
            "expression": trimmedExpression,
            "description": trimmedName,
            "enabled": enabled
        ]
        if let ref, !ref.isEmpty { body["ref"] = ref }
        if let parameters = actionParameters() { body["action_parameters"] = parameters }
        if let existingLogging { body["logging"] = existingLogging.anyValue }
        if includeID, let ruleID { body["id"] = ruleID }
        return body
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedExpression: String { expression.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func actionParameters() -> [String: Any]? {
        var parameters: [String: Any] = [:]

        // Skip targets chosen on the dashboard that this screen has no control for.
        if case let .object(values)? = existingParameters, action == originalAction, action == "skip" {
            for key in ["rulesets", "products"] {
                if let value = values[key] { parameters[key] = value.anyValue }
            }
        }

        if action == "block", sendsResponse {
            var response: [String: Any] = [:]
            if let code = Int(responseStatus.trimmingCharacters(in: .whitespaces)) { response["status_code"] = code }
            let type = responseContentType.trimmingCharacters(in: .whitespaces)
            if !type.isEmpty { response["content_type"] = type }
            if !responseBody.isEmpty { response["content"] = responseBody }
            parameters["response"] = response
        }

        if action == "skip" {
            if skipsRemainingCustomRules { parameters["ruleset"] = "current" }
            if !skipPhases.isEmpty { parameters["phases"] = skipPhases.sorted() }
        }

        return parameters.isEmpty ? nil : parameters
    }
}

// MARK: - Rate limiting

struct WAFCharacteristicOption: Identifiable, Hashable {
    let id: String
    let title: String
}

enum WAFRateLimitCatalog {
    static let actions: [WAFActionOption] = [
        WAFActionOption(id: "block", title: "Block", detail: "Answer with 429 Too Many Requests while the limit is exceeded."),
        WAFActionOption(id: "managed_challenge", title: "Managed Challenge", detail: "Challenge visitors once they go over the limit."),
        WAFActionOption(id: "js_challenge", title: "JS Challenge", detail: "Run a JavaScript check once the limit is exceeded."),
        WAFActionOption(id: "challenge", title: "Interactive Challenge", detail: "Ask for a challenge page once the limit is exceeded."),
        WAFActionOption(id: "log", title: "Log", detail: "Record matches in firewall events without blocking.")
    ]

    static let characteristics: [WAFCharacteristicOption] = [
        WAFCharacteristicOption(id: "ip.src", title: "Client IP"),
        WAFCharacteristicOption(id: "http.host", title: "Hostname"),
        WAFCharacteristicOption(id: "http.request.uri.path", title: "Path"),
        WAFCharacteristicOption(id: "http.request.method", title: "Method"),
        WAFCharacteristicOption(id: "ip.src.country", title: "Country")
    ]

    static let periods = [10, 60, 120, 300, 600]
    static let timeouts = [0, 60, 120, 300, 600, 3_600]
}

struct WAFRateLimitDraft {
    var ruleID: String?
    var name: String
    var expression: String
    var action: String
    var period: Int
    var requestsPerPeriod: String
    var mitigationTimeout: Int
    var characteristics: Set<String>
    var countingExpression: String
    var enabled: Bool

    private var existingLimit: [String: CFJSONValue]
    private var existingResponse: CFJSONValue?
    private var existingLogging: CFJSONValue?

    init() {
        ruleID = nil
        name = ""
        expression = ""
        action = "block"
        period = 60
        requestsPerPeriod = "100"
        mitigationTimeout = 60
        characteristics = ["ip.src"]
        countingExpression = ""
        enabled = true
        existingLimit = [:]
        existingResponse = nil
        existingLogging = nil
    }

    init(rule: CFRule) {
        ruleID = rule.id
        name = rule.description ?? ""
        expression = rule.expression ?? ""
        action = rule.action ?? "block"
        period = 60
        requestsPerPeriod = "100"
        mitigationTimeout = 60
        characteristics = ["ip.src"]
        countingExpression = ""
        enabled = rule.enabled ?? true
        existingLimit = [:]
        existingResponse = nil
        existingLogging = rule.logging

        if case let .object(values)? = rule.actionParameters {
            if case let .object(limit)? = values["ratelimit"] {
                existingLimit = limit
                if let value = limit["period"]?.intValue { period = value }
                if let value = limit["requests_per_period"]?.intValue { requestsPerPeriod = String(value) }
                if let value = limit["mitigation_timeout"]?.intValue { mitigationTimeout = value }
                if case let .array(chars)? = limit["characteristics"] {
                    let selected = Set(chars.compactMap { $0.stringValue }.filter { $0 != "cf.colo.id" })
                    if !selected.isEmpty { characteristics = selected }
                }
                if let value = limit["counting_expression"]?.stringValue { countingExpression = value }
            }
            if let response = values["response"] { existingResponse = response }
        }
    }

    var isEditing: Bool { ruleID != nil }

    var isValid: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard !expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard let count = Int(requestsPerPeriod.trimmingCharacters(in: .whitespaces)), count > 0 else { return false }
        return !characteristics.isEmpty
    }

    var summary: String {
        let timeout = mitigationTimeout == 0 ? "no timeout" : "\(WAFDuration.short(mitigationTimeout)) timeout"
        return "\(requestsPerPeriod) requests / \(WAFDuration.short(period)) · \(timeout)"
    }

    func payload(includeID: Bool) -> [String: Any] {
        var limit: [String: Any] = [:]
        let managedKeys = ["characteristics", "period", "requests_per_period", "mitigation_timeout", "counting_expression"]
        for (key, value) in existingLimit where !managedKeys.contains(key) {
            limit[key] = value.anyValue
        }
        limit["characteristics"] = ["cf.colo.id"] + characteristics.sorted()
        limit["period"] = period
        limit["requests_per_period"] = Int(requestsPerPeriod.trimmingCharacters(in: .whitespaces)) ?? 0
        limit["mitigation_timeout"] = mitigationTimeout
        let counting = countingExpression.trimmingCharacters(in: .whitespacesAndNewlines)
        if !counting.isEmpty { limit["counting_expression"] = counting }

        var body: [String: Any] = [
            "action": action,
            "ratelimit": limit,
            "expression": expression.trimmingCharacters(in: .whitespacesAndNewlines),
            "description": name.trimmingCharacters(in: .whitespacesAndNewlines),
            "enabled": enabled
        ]
        if let existingResponse {
            body["action_parameters"] = ["response": existingResponse.anyValue]
        }
        if let existingLogging { body["logging"] = existingLogging.anyValue }
        if includeID, let ruleID { body["id"] = ruleID }
        return body
    }
}

// MARK: - Managed rulesets

struct CFManagedRulesetOption: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String?
    let ruleCount: Int?
}

enum WAFManagedActionCatalog {
    /// Overrides that replace whatever action the managed ruleset itself uses.
    static let options: [WAFActionOption] = [
        WAFActionOption(id: "log", title: "Log", detail: "Record matches without blocking anything."),
        WAFActionOption(id: "block", title: "Block", detail: "Block every rule that matches."),
        WAFActionOption(id: "managed_challenge", title: "Managed Challenge", detail: "Challenge matching requests instead of blocking them."),
        WAFActionOption(id: "js_challenge", title: "JS Challenge", detail: "Run a JavaScript check instead of blocking.")
    ]
}

// MARK: - Service

struct WAFService {
    let zoneID: String

    struct Snapshot {
        var rulesetID: String?
        var rules: [CFRule] = []
    }

    struct ManagedDeployment: Identifiable {
        let rule: CFRule

        var id: String { rule.id }
        var isEnabled: Bool { rule.enabled ?? true }

        var managedRulesetID: String? {
            guard case let .object(values)? = rule.actionParameters else { return nil }
            return values["id"]?.stringValue
        }

        var overrideAction: String? {
            guard case let .object(values)? = rule.actionParameters,
                  case let .object(overrides)? = values["overrides"] else { return nil }
            return overrides["action"]?.stringValue
        }

        /// The description Cloudflare writes when a managed ruleset is deployed.
        var fallbackName: String {
            let raw = (rule.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let stripped = raw.hasPrefix("Execute ") ? String(raw.dropFirst("Execute ".count)) : raw
            return stripped.isEmpty ? "Managed ruleset" : stripped
        }
    }

    // MARK: Rulesets

    private func ruleset(phase: String) async throws -> Snapshot {
        let rulesets: [CFRuleset] = try await CFClient.shared.get("zones/\(zoneID)/rulesets")
        guard let entry = rulesets.first(where: { $0.phase == phase && ($0.kind ?? "zone") == "zone" }) else {
            return Snapshot()
        }
        let detail: CFRuleset = try await CFClient.shared.get("zones/\(zoneID)/rulesets/\(entry.id)")
        return Snapshot(rulesetID: entry.id, rules: detail.rules ?? [])
    }

    @discardableResult
    private func createRuleset(phase: String, name: String, firstRule: [String: Any]) async throws -> String {
        let body: [String: Any] = [
            "name": name,
            "kind": "zone",
            "phase": phase,
            "rules": [firstRule]
        ]
        let created: CFRuleset = try await CFClient.shared.post("zones/\(zoneID)/rulesets", json: body)
        return created.id
    }

    // MARK: Custom rules

    func loadCustomRules() async throws -> Snapshot {
        try await ruleset(phase: "http_request_firewall_custom")
    }

    func saveCustomRule(rulesetID: String?, draft: WAFCustomRuleDraft) async throws {
        if let ruleID = draft.ruleID {
            guard let rulesetID else {
                throw CFError.decoding("This rule's ruleset could not be identified. Reload and try again.")
            }
            let _: CFRule = try await CFClient.shared.patch(
                "zones/\(zoneID)/rulesets/\(rulesetID)/rules/\(ruleID)",
                json: draft.payload(includeID: false)
            )
        } else if let rulesetID {
            let _: CFRule = try await CFClient.shared.post(
                "zones/\(zoneID)/rulesets/\(rulesetID)/rules",
                json: draft.payload(includeID: false)
            )
        } else {
            try await createRuleset(
                phase: "http_request_firewall_custom",
                name: "Custom rules",
                firstRule: draft.payload(includeID: false)
            )
        }
    }

    // MARK: Rate limiting

    func loadRateLimitRules() async throws -> Snapshot {
        try await ruleset(phase: "http_ratelimit")
    }

    func saveRateLimitRule(rulesetID: String?, draft: WAFRateLimitDraft) async throws {
        if let ruleID = draft.ruleID {
            guard let rulesetID else {
                throw CFError.decoding("This rule's ruleset could not be identified. Reload and try again.")
            }
            let _: CFRule = try await CFClient.shared.patch(
                "zones/\(zoneID)/rulesets/\(rulesetID)/rules/\(ruleID)",
                json: draft.payload(includeID: false)
            )
        } else if let rulesetID {
            let _: CFRule = try await CFClient.shared.post(
                "zones/\(zoneID)/rulesets/\(rulesetID)/rules",
                json: draft.payload(includeID: false)
            )
        } else {
            try await createRuleset(
                phase: "http_ratelimit",
                name: "Rate limiting rules",
                firstRule: draft.payload(includeID: false)
            )
        }
    }

    // MARK: Managed rulesets

    func loadManagedRules() async throws -> Snapshot {
        try await ruleset(phase: "http_request_firewall_managed")
    }

    func managedDeployments() async throws -> (rulesetID: String?, deployments: [ManagedDeployment]) {
        let snapshot = try await loadManagedRules()
        let deployments = snapshot.rules
            .filter { ($0.action ?? "") == "execute" }
            .map { ManagedDeployment(rule: $0) }
        return (snapshot.rulesetID, deployments)
    }

    func setManagedAction(rulesetID: String, deployment: ManagedDeployment, action: String?) async throws {
        var parameters: [String: Any] = [:]
        if case let .object(values)? = deployment.rule.actionParameters {
            parameters = values.mapValues { $0.anyValue }
        }
        var overrides: [String: Any] = [:]
        if let existing = parameters["overrides"] as? [String: Any] {
            overrides = existing
        }
        if let action, !action.isEmpty {
            overrides["action"] = action
        } else {
            overrides.removeValue(forKey: "action")
        }
        if overrides.isEmpty {
            parameters.removeValue(forKey: "overrides")
        } else {
            parameters["overrides"] = overrides
        }

        let _: CFRule = try await CFClient.shared.patch(
            "zones/\(zoneID)/rulesets/\(rulesetID)/rules/\(deployment.id)",
            json: ["action_parameters": parameters]
        )
    }

    func deployManaged(rulesetID: String?, managed: CFManagedRulesetOption) async throws {
        let rule: [String: Any] = [
            "action": "execute",
            "expression": "true",
            "description": "Execute \(managed.name)",
            "enabled": true,
            "action_parameters": ["id": managed.id]
        ]
        if let rulesetID {
            let _: CFRule = try await CFClient.shared.post(
                "zones/\(zoneID)/rulesets/\(rulesetID)/rules",
                json: rule
            )
        } else {
            try await createRuleset(
                phase: "http_request_firewall_managed",
                name: "Zone-level phase entry point",
                firstRule: rule
            )
        }
    }

    func accountManagedRulesets(accountID: String) async throws -> [CFManagedRulesetOption] {
        let rulesets: [CFRuleset] = try await CFClient.shared.list(
            "accounts/\(accountID)/rulesets",
            perPage: 50,
            maxPages: 4
        )
        return rulesets
            .filter { ($0.phase ?? "") == "http_request_firewall_managed" && ($0.kind ?? "") == "managed" }
            .map {
                CFManagedRulesetOption(
                    id: $0.id,
                    name: $0.name ?? "Managed ruleset",
                    detail: $0.description,
                    ruleCount: $0.rules?.count
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Shared writes

    func setEnabled(rulesetID: String, ruleID: String, enabled: Bool) async throws {
        let _: CFRule = try await CFClient.shared.patch(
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
        let payload: [String: Any] = ["rules": rules.map { Self.payload(for: $0) }]
        let _: CFRuleset = try await CFClient.shared.put("zones/\(zoneID)/rulesets/\(rulesetID)", json: payload)
    }

    static func payload(for rule: CFRule) -> [String: Any] {
        var body: [String: Any] = [
            "id": rule.id,
            "action": rule.action ?? "block",
            "enabled": rule.enabled ?? true
        ]
        if let expression = rule.expression { body["expression"] = expression }
        if let description = rule.description { body["description"] = description }
        if let ref = rule.ref { body["ref"] = ref }
        if let parameters = rule.actionParameters { body["action_parameters"] = parameters.anyValue }
        if let logging = rule.logging { body["logging"] = logging.anyValue }
        return body
    }
}
