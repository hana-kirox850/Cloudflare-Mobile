//
//  ZoneModels.swift
//  Cloudflare Mobile
//

import Foundation

struct CFZone: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let status: String?
    let type: String?
    let paused: Bool?
    let developmentMode: Int?
    let nameServers: [String]?
    let plan: Plan?
    let account: AccountRef?
    let activatedOn: String?
    let modifiedOn: String?

    struct Plan: Decodable, Hashable {
        let id: String?
        let name: String?
    }

    struct AccountRef: Decodable, Hashable {
        let id: String?
        let name: String?
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case status
        case type
        case paused
        case plan
        case account
        case developmentMode = "development_mode"
        case nameServers = "name_servers"
        case activatedOn = "activated_on"
        case modifiedOn = "modified_on"
    }

    var planName: String { plan?.name ?? "Free" }
    var isPaused: Bool { paused ?? false }
    var isActive: Bool { status == "active" }
    var isPending: Bool { status == "pending" }
    var developmentModeOn: Bool { (developmentMode ?? 0) != 0 }
}

struct CFDNSRecord: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let type: String
    let content: String
    let proxied: Bool?
    let proxiable: Bool?
    let ttl: Int?
    let priority: Int?
    let comment: String?
    let modifiedOn: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case type
        case content
        case proxied
        case proxiable
        case ttl
        case priority
        case comment
        case modifiedOn = "modified_on"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        type = try container.decode(String.self, forKey: .type)
        content = (try? container.decode(CFString.self, forKey: .content))?.value ?? ""
        proxied = try? container.decodeIfPresent(Bool.self, forKey: .proxied)
        proxiable = try? container.decodeIfPresent(Bool.self, forKey: .proxiable)
        ttl = try? container.decodeIfPresent(Int.self, forKey: .ttl)
        priority = try? container.decodeIfPresent(Int.self, forKey: .priority)
        comment = try? container.decodeIfPresent(String.self, forKey: .comment)
        modifiedOn = try? container.decodeIfPresent(String.self, forKey: .modifiedOn)
    }

    var ttlLabel: String {
        let value = ttl ?? 1
        return value == 1 ? "Auto" : "\(value)s"
    }
}

struct CFZoneSetting: Decodable, Identifiable {
    let id: String
    let value: CFJSONValue
    let editable: Bool?
    let modifiedOn: String?

    enum CodingKeys: String, CodingKey {
        case id
        case value
        case editable
        case modifiedOn = "modified_on"
    }
}

struct CFRuleset: Decodable, Identifiable {
    let id: String
    let name: String?
    let description: String?
    let kind: String?
    let phase: String?
    let version: String?
    let lastUpdated: String?
    let rules: [CFRule]?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        case kind
        case phase
        case version
        case rules
        case lastUpdated = "last_updated"
    }
}

struct CFRule: Decodable, Identifiable, Hashable {
    let id: String
    let version: String?
    let action: String?
    let actionParameters: CFJSONValue?
    let expression: String?
    let description: String?
    let enabled: Bool?
    let ref: String?
    let logging: CFJSONValue?
    let lastUpdated: String?

    enum CodingKeys: String, CodingKey {
        case id
        case version
        case action
        case expression
        case description
        case enabled
        case ref
        case logging
        case actionParameters = "action_parameters"
        case lastUpdated = "last_updated"
    }
}

struct CFCertificatePack: Decodable, Identifiable {
    let id: String
    let type: String?
    let hosts: [String]?
    let status: String?
    let primaryCertificate: Certificate?
    let certificates: [Certificate]?

    struct Certificate: Decodable {
        let id: String?
        let hosts: [String]?
        let issuer: String?
        let expiresOn: String?
        let status: String?

        enum CodingKeys: String, CodingKey {
            case id
            case hosts
            case issuer
            case status
            case expiresOn = "expires_on"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id
        case type
        case hosts
        case status
        case certificates
        case primaryCertificate = "primary_certificate"
    }

    var expiresOn: String? {
        primaryCertificate?.expiresOn ?? certificates?.first?.expiresOn
    }
}

struct CFUniversalSSL: Decodable {
    let enabled: Bool?
}
