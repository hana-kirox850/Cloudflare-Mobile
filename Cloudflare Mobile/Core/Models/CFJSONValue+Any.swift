//
//  CFJSONValue+Any.swift
//  Cloudflare Mobile
//
//  Turns decoded JSON back into Foundation values for request bodies.
//

import Foundation

extension CFJSONValue {
    var anyValue: Any {
        switch self {
        case let .string(value):
            return value
        case let .number(value):
            return value == value.rounded() ? Int(value) : value
        case let .bool(value):
            return value
        case let .array(values):
            return values.map { $0.anyValue }
        case let .object(values):
            var converted: [String: Any] = [:]
            for (key, value) in values {
                converted[key] = value.anyValue
            }
            return converted
        case .null:
            return NSNull()
        }
    }
}
