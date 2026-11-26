//
//  SecurityModels.swift
//  Cloudflare Mobile
//
//  Zero Trust (Access, Gateway, devices) and load balancing.
//

import Foundation

// MARK: - Zero Trust

struct CFAccessApp: Decodable, Identifiable {
    let id: String
    let name: String
    let domain: String
    let type: String?
    let aud: String?
    let createdAt: String?
    let sessionDuration: String?
    let policies: [CFAccessPolicy]?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case domain
        case type
        case aud
        case createdAt = "created_at"
        case sessionDuration = "session_duration"
        case policies
    }

    var typeLabel: String {
        switch (type ?? "self_hosted").lowercased() {
        case "self_hosted": return "Self-hosted"
        case "saas": return "SaaS"
        case "ssh": return "SSH"
        case "vnc": return "VNC"
        case "app_launcher": return "App Launcher"
        case "warp": return "WARP"
        case "dash_sso": return "Dashboard SSO"
        default: return type ?? "—"
        }
    }
}

struct CFAccessPolicy: Decodable, Identifiable {
    let id: String
    let name: String
    let decision: String
    let precedence: Int?
    let include: [CFJSONValue]?
    let exclude: [CFJSONValue]?
    let require: [CFJSONValue]?

    var decisionLabel: String {
        switch decision.lowercased() {
        case "allow": return "Allow"
        case "deny": return "Deny"
        case "block": return "Block"
        case "bypass": return "Bypass"
        case "non_identity": return "Service Auth"
        default: return decision
        }
    }

    var includeSummary: String {
        guard let include, !include.isEmpty else { return "No rules" }
        return include.map(\.displayText).joined(separator: ", ")
    }
}

struct CFGatewayRule: Decodable, Identifiable {
    let id: String
    let name: String
    let action: String?
    let enabled: Bool?
    let traffic: String?
    let description: String?
    let precedence: Int?
    let filters: [String]?

    var actionLabel: String {
        switch (action ?? "").lowercased() {
        case "block": return "Block"
        case "allow": return "Allow"
        case "isolate": return "Isolate"
        case "off": return "Off"
        case "on": return "On"
        case "scan": return "Scan"
        default: return action ?? "—"
        }
    }
}

struct CFDevice: Decodable, Identifiable {
    let id: String
    let name: String?
    let deviceType: String?
    let lastSeen: String?
    let osVersion: String?
    let ip: String?
    let user: User?

    struct User: Decodable {
        let email: String?
        let name: String?
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case ip
        case user
        case deviceType = "device_type"
        case lastSeen = "last_seen"
        case osVersion = "os_version"
    }

    var title: String { name?.isEmpty == false ? name! : (user?.email ?? id) }
}

// MARK: - Load balancing

struct CFLoadBalancer: Decodable, Identifiable {
    let id: String
    let name: String
    let enabled: Bool?
    let proxied: Bool?
    let ttl: Int?
    let fallbackPool: String?
    let defaultPools: [String]?
    let steeringPolicy: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case enabled
        case proxied
        case ttl
        case steeringPolicy = "steering_policy"
        case fallbackPool = "fallback_pool"
        case defaultPools = "default_pools"
    }
}

struct CFPool: Decodable, Identifiable {
    let id: String
    let name: String
    let enabled: Bool?
    let healthy: Bool?
    let notificationEmail: String?
    let origins: [Origin]?

    struct Origin: Decodable, Hashable {
        let name: String?
        let address: String?
        let enabled: Bool?
        let healthy: Bool?
        let weight: Double?
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case enabled
        case healthy
        case origins
        case notificationEmail = "notification_email"
    }
}

struct CFMonitor: Decodable, Identifiable {
    let id: String
    let type: String?
    let method: String?
    let path: String?
    let port: Int?
    let expectedCodes: String?
    let interval: Int?
    let timeout: Int?
    let retries: Int?
    let description: String?
    let notificationEmail: String?

    enum CodingKeys: String, CodingKey {
        case id
        case type
        case method
        case path
        case port
        case interval
        case timeout
        case retries
        case description
        case expectedCodes = "expected_codes"
        case notificationEmail = "notification_email"
    }

    var probeLabel: String {
        let scheme = (type ?? "https").lowercased()
        let methodName = (method ?? "GET").uppercased()
        let portText = port.map { ":\($0)" } ?? ""
        return "\(methodName) \(scheme)\(portText)\(path ?? "")"
    }
}

struct CFPoolHealth: Decodable {
    let poolId: String?
    let healthy: Bool?
    let origins: [OriginHealth]?

    enum CodingKeys: String, CodingKey {
        case healthy
        case origins
        case poolId = "pool_id"
    }

    struct OriginHealth: Decodable {
        let name: String?
        let address: String?
        let healthy: Bool?
        let failureReason: String?
        let rtt: RTT?

        enum CodingKeys: String, CodingKey {
            case name
            case address
            case healthy
            case rtt
            case failureReason = "failure_reason"
        }

        struct RTT: Decodable {
            let latest: Double?
            let average: Double?
        }
    }
}
