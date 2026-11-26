//
//  CFEnvelope.swift
//  Cloudflare Mobile
//
//  Every REST response is wrapped in the same envelope; GraphQL uses its own shape.
//

import Foundation

struct CFEnvelope<T: Decodable>: Decodable {
    let success: Bool
    let errors: [CFMessage]?
    let messages: [CFMessage]?
    let result: T?
    let resultInfo: CFResultInfo?

    enum CodingKeys: String, CodingKey {
        case success
        case errors
        case messages
        case result
        case resultInfo = "result_info"
    }
}

struct CFResultInfo: Decodable {
    let page: Int?
    let perPage: Int?
    let count: Int?
    let totalCount: Int?
    let totalPages: Int?

    enum CodingKeys: String, CodingKey {
        case page
        case count
        case perPage = "per_page"
        case totalCount = "total_count"
        case totalPages = "total_pages"
    }
}

/// For endpoints whose `result` carries nothing we care about.
struct CFEmpty: Decodable {}

/// For endpoints whose `result` is just `{ "id": "..." }`.
struct CFIdentifier: Decodable {
    let id: String?
}

struct CFAccount: Decodable, Identifiable, Hashable {
    let id: String
    let name: String?
    let type: String?
}

struct CFTokenStatus: Decodable {
    let id: String?
    let status: String?
    let notBefore: String?
    let expiresOn: String?

    enum CodingKeys: String, CodingKey {
        case id
        case status
        case notBefore = "not_before"
        case expiresOn = "expires_on"
    }
}

struct CFMembership: Decodable, Identifiable {
    let id: String
    let account: CFAccount?
    let status: String?
}

// MARK: - GraphQL

struct GQLResponse<T: Decodable>: Decodable {
    let data: T?
    let errors: [GQLMessage]?
}

struct GQLMessage: Decodable {
    let message: String
}
