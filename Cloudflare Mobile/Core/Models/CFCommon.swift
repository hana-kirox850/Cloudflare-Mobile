//
//  CFCommon.swift
//  Cloudflare Mobile
//
//  Lenient value types for the many places Cloudflare mixes strings and numbers.
//

import Foundation

/// Cloudflare sometimes returns `content` as a string, an integer or a boolean.
struct CFString: Decodable, Hashable {
    let value: String

    init(_ value: String) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            value = string
        } else if let int = try? container.decode(Int.self) {
            value = String(int)
        } else if let double = try? container.decode(Double.self) {
            value = String(double)
        } else if let bool = try? container.decode(Bool.self) {
            value = bool ? "true" : "false"
        } else {
            value = ""
        }
    }
}

/// Arbitrary JSON, used for zone setting values, D1 rows and metadata blobs.
enum CFJSONValue: Decodable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([CFJSONValue])
    case object([String: CFJSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([CFJSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: CFJSONValue].self) {
            self = .object(value)
        } else {
            self = .null
        }
    }

    var stringValue: String? {
        if case let .string(value) = self { return value }
        return nil
    }

    var intValue: Int? {
        switch self {
        case let .number(value): return Int(value)
        case let .string(value): return Int(value)
        case let .bool(value): return value ? 1 : 0
        case .array, .object, .null: return nil
        }
    }

    var boolValue: Bool? {
        switch self {
        case let .bool(value): return value
        case let .number(value): return value != 0
        case let .string(value): return value == "on" || value == "true" || value == "1"
        case .array, .object, .null: return nil
        }
    }

    var displayText: String {
        switch self {
        case let .string(value): return value
        case let .number(value):
            return value == value.rounded() ? String(Int(value)) : String(value)
        case let .bool(value): return value ? "On" : "Off"
        case let .array(value): return value.map(\.displayText).joined(separator: ", ")
        case let .object(value):
            return value.keys.sorted().map { "\($0): \(value[$0]?.displayText ?? "")" }.joined(separator: ", ")
        case .null: return "—"
        }
    }
}

// MARK: - Dates

enum CFDate {
    static func parse(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]

        if let date = fractional.date(from: raw) { return date }
        if let date = plain.date(from: raw) { return date }

        // Cloudflare sometimes sends six fractional digits, which ISO8601 rejects.
        if let dot = raw.firstIndex(of: "."), let end = raw.lastIndex(of: "Z") {
            let fraction = raw[raw.index(after: dot)..<end]
            let rebuilt = String(raw[..<dot]) + "." + String(fraction.prefix(3)) + "Z"
            return fractional.date(from: rebuilt)
        }
        return nil
    }

    static func relative(_ raw: String?) -> String {
        guard let date = parse(raw) else { return "—" }
        return relative(date)
    }

    static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func short(_ raw: String?) -> String {
        guard let date = parse(raw) else { return "—" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    /// Cloudflare GraphQL wants RFC 3339 in UTC.
    static func rfc3339(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }
}

// MARK: - Formatting

enum CFFormat {
    static func compact(_ value: Double) -> String {
        if value >= 1_000_000_000 { return String(format: "%.1fB", value / 1_000_000_000) }
        if value >= 1_000_000 { return String(format: "%.1fM", value / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fK", value / 1_000) }
        return String(format: "%.0f", value)
    }

    static func bytes(_ value: Double) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useAll]
        return formatter.string(fromByteCount: Int64(value))
    }

    static func percent(_ fraction: Double) -> String {
        String(format: "%.1f%%", fraction * 100)
    }
}
