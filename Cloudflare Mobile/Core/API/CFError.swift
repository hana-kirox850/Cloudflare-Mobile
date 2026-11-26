//
//  CFError.swift
//  Cloudflare Mobile
//
//  Error type and API message envelope shared by every endpoint.
//

import Foundation

/// A single entry from Cloudflare's `errors` / `messages` arrays.
struct CFMessage: Decodable, Identifiable, Hashable {
    let code: Int?
    let message: String?

    var id: String { "\(code ?? 0)-\(message ?? "")" }

    var display: String {
        switch (code, message) {
        case let (code?, message?):
            return "\(message) (code \(code))"
        case let (nil, message?):
            return message
        case let (code?, nil):
            return "Cloudflare returned error \(code)."
        case (nil, nil):
            return "Cloudflare returned an unspecified error."
        }
    }
}

enum CFError: LocalizedError {
    case noToken
    case invalidURL
    case unauthorized
    case http(status: Int, messages: [CFMessage])
    case graphql([String])
    case transport(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .noToken:
            return "No API token is saved. Add one to continue."
        case .invalidURL:
            return "The request could not be built."
        case .unauthorized:
            return "Cloudflare rejected this token. Check that it is still active and has the permissions listed under Required permissions."
        case let .http(status, messages):
            let details = messages.map(\.display).joined(separator: "\n")
            if !details.isEmpty { return details }
            if status == 403 {
                return "Cloudflare refused this request. The token is missing the permission this action needs."
            }
            return "Cloudflare returned HTTP \(status)."
        case let .graphql(messages):
            return messages.isEmpty ? "The analytics query failed." : messages.joined(separator: "\n")
        case let .transport(text):
            return text
        case let .decoding(text):
            return "Unexpected response from Cloudflare: \(text)"
        }
    }
}
