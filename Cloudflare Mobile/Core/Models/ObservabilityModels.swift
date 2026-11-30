//
//  ObservabilityModels.swift
//  Cloudflare Mobile
//
//  Logpush jobs, audit logs and alerting policies.
//

import Foundation

struct CFLogpushJob: Decodable, Identifiable {
    let id: Int
    let name: String?
    let dataset: String?
    let enabled: Bool?
    let destinationConf: String?
    let filter: String?
    let lastComplete: String?
    let lastError: String?
    let errorMessage: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case dataset
        case enabled
        case filter
        case lastComplete = "last_complete"
        case lastError = "last_error"
        case errorMessage = "error_message"
        case destinationConf = "destination_conf"
    }

    var destinationSummary: String {
        guard let destinationConf, !destinationConf.isEmpty else { return "—" }
        // destination_conf looks like "s3://bucket/path?param=value"
        return destinationConf.components(separatedBy: "?").first ?? destinationConf
    }
}

struct CFAuditLog: Decodable, Identifiable {
    let id: String
    let when: String?
    let action: Action?
    let actor: Actor?
    let resource: Resource?

    struct Action: Decodable {
        let type: String?
        let result: String?
        let description: String?
    }

    struct Actor: Decodable {
        let email: String?
        let ip: String?
        let type: String?
    }

    struct Resource: Decodable {
        let type: String?
        let id: String?
    }

    var actionLabel: String {
        (action?.type ?? "unknown").replacingOccurrences(of: "_", with: " ").capitalized
    }

    var resultLabel: String {
        let result = action?.result ?? "unknown"
        return result.capitalized
    }

    var isSuccess: Bool {
        (action?.result ?? "").lowercased() == "success"
    }

    var actorLabel: String {
        if let email = actor?.email, !email.isEmpty { return email }
        return actor?.type ?? "—"
    }
}

struct CFAlertPolicy: Decodable, Identifiable {
    let id: String
    let name: String?
    let alertType: String?
    let enabled: Bool?
    let description: String?
    let created: String?
    let modified: String?
    let mechanisms: CFAlertMechanisms?
    let filters: CFJSONValue?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case enabled
        case description
        case created
        case modified
        case mechanisms
        case filters
        case alertType = "alert_type"
    }

    var typeLabel: String {
        (alertType ?? "unknown")
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }
}

struct CFAlertMechanisms: Decodable {
    let email: [Destination]?
    let webhooks: [Destination]?

    struct Destination: Decodable, Hashable {
        let id: String?
    }
}

struct CFAlertDestination: Decodable, Identifiable {
    let id: String
    let name: String?
    let type: String?
    let url: String?
    let email: String?

    var target: String {
        if let email, !email.isEmpty { return email }
        if let url, !url.isEmpty { return url }
        return "—"
    }

    var typeLabel: String {
        (type ?? "unknown").replacingOccurrences(of: "_", with: " ").capitalized
    }
}

struct CFAlertHistory: Decodable {
    let result: [HistoryItem]?

    struct HistoryItem: Decodable, Identifiable {
        let id: String
        let alertBody: String?
        let alertType: String?
        let sent: String?
        let name: String?

        enum CodingKeys: String, CodingKey {
            case id
            case sent
            case name
            case alertBody = "alert_body"
            case alertType = "alert_type"
        }
    }
}

struct CFAlertHistoryEnvelope: Decodable {
    let id: String?
    let name: String?
    let sent: String?
    let alertBody: String?
    let alertType: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case sent
        case alertBody = "alert_body"
        case alertType = "alert_type"
    }
}
