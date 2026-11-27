//
//  BindZoneParser.swift
//  Cloudflare Mobile
//
//  Reads the BIND zone-file text Cloudflare exports, so records can be imported back.
//

import Foundation

struct BindRecord {
    let line: Int
    let name: String
    let type: String
    let content: String
    let ttl: Int?
    let priority: Int?
    let flags: Int?
    let tag: String?
}

struct BindSkippedLine {
    let line: Int
    let text: String
    let reason: String
}

struct BindParseResult {
    var records: [BindRecord] = []
    var skipped: [BindSkippedLine] = []
}

enum BindZoneParser {
    struct BindProblem: Error {
        let message: String
    }

    private struct Fields {
        var content: String
        var priority: Int? = nil
        var flags: Int? = nil
        var tag: String? = nil
    }

    private struct LogicalLine {
        let line: Int
        let text: String
        let startsWithBlank: Bool
    }

    static func parse(_ source: String, origin zoneName: String) -> BindParseResult {
        var result = BindParseResult()
        var origin = normalizeName(zoneName)
        var defaultTTL: Int?
        var lastOwner = origin

        for logical in logicalLines(source) {
            let tokens = tokenize(logical.text)
            guard let first = tokens.first else { continue }

            if first.hasPrefix("$") {
                let value = tokens.count > 1 ? tokens[1] : ""
                switch first.uppercased() {
                case "$ORIGIN":
                    origin = absolute(value, origin: origin)
                case "$TTL":
                    defaultTTL = Int(value)
                default:
                    result.skipped.append(BindSkippedLine(line: logical.line, text: logical.text, reason: "\(first) isn't supported"))
                }
                continue
            }

            var index = 0
            let owner: String
            if logical.startsWithBlank {
                owner = lastOwner
            } else {
                owner = absolute(first, origin: origin)
                lastOwner = owner
                index = 1
            }

            var ttl: Int?
            while index < tokens.count {
                let token = tokens[index]
                if ttl == nil, let value = Int(token) {
                    ttl = value
                } else if !["IN", "CH", "HS"].contains(token.uppercased()) {
                    break
                }
                index += 1
            }

            guard index < tokens.count else {
                result.skipped.append(BindSkippedLine(line: logical.line, text: logical.text, reason: "No record type on this line"))
                continue
            }

            let type = tokens[index].uppercased()
            let data = Array(tokens[(index + 1)...])

            do {
                let fields = try recordFields(type: type, data: data, origin: origin)
                result.records.append(BindRecord(
                    line: logical.line,
                    name: owner,
                    type: type,
                    content: fields.content,
                    ttl: ttl ?? defaultTTL,
                    priority: fields.priority,
                    flags: fields.flags,
                    tag: fields.tag
                ))
            } catch let problem as BindProblem {
                result.skipped.append(BindSkippedLine(line: logical.line, text: logical.text, reason: problem.message))
            } catch {
                result.skipped.append(BindSkippedLine(line: logical.line, text: logical.text, reason: error.localizedDescription))
            }
        }

        return result
    }

    // MARK: - Names

    static func normalizeName(_ value: String) -> String {
        var name = value.lowercased()
        while name.hasSuffix(".") {
            name.removeLast()
        }
        return name
    }

    static func absolute(_ raw: String, origin: String) -> String {
        if raw == "@" { return origin }
        if raw.hasSuffix(".") { return normalizeName(raw) }
        let relative = normalizeName(raw)
        return origin.isEmpty ? relative : relative + "." + origin
    }

    static func unquote(_ token: String) -> String {
        guard token.count >= 2, token.hasPrefix("\""), token.hasSuffix("\"") else { return token }
        return String(token.dropFirst().dropLast())
    }

    // MARK: - Record data

    private static func recordFields(type: String, data: [String], origin: String) throws -> Fields {
        switch type {
        case "A":
            let address = try firstValue(data, "address")
            guard address.range(of: #"^\d{1,3}(\.\d{1,3}){3}$"#, options: .regularExpression) != nil else {
                throw BindProblem(message: "\(address) isn't an IPv4 address")
            }
            return Fields(content: address)

        case "AAAA":
            let address = try firstValue(data, "address")
            guard address.contains(":") else {
                throw BindProblem(message: "\(address) isn't an IPv6 address")
            }
            return Fields(content: address)

        case "CNAME", "NS", "PTR":
            let target = try firstValue(data, "target")
            return Fields(content: absolute(target, origin: origin))

        case "MX":
            guard data.count >= 2, let priority = Int(data[0]) else {
                throw BindProblem(message: "MX needs a priority and a host")
            }
            return Fields(content: absolute(data[1], origin: origin), priority: priority)

        case "TXT":
            guard !data.isEmpty else {
                throw BindProblem(message: "TXT needs some text")
            }
            return Fields(content: data.map { unquote($0) }.joined())

        case "CAA":
            guard data.count >= 3, let flags = Int(data[0]) else {
                throw BindProblem(message: "CAA needs flags, a tag and a value")
            }
            let value = data[2...].map { unquote($0) }.joined(separator: " ")
            return Fields(content: value, flags: flags, tag: data[1].lowercased())

        case "SRV":
            throw BindProblem(message: "SRV records aren't imported yet; add them in the dashboard")

        case "SOA":
            throw BindProblem(message: "SOA is managed by Cloudflare")

        default:
            throw BindProblem(message: "\(type) records aren't imported by this app")
        }
    }

    private static func firstValue(_ data: [String], _ label: String) throws -> String {
        guard let value = data.first else {
            throw BindProblem(message: "Missing \(label)")
        }
        return value
    }

    // MARK: - Lines and tokens

    /// Joins parenthesised continuations (SOA records span several lines) and drops comments.
    private static func logicalLines(_ source: String) -> [LogicalLine] {
        var lines: [LogicalLine] = []
        var buffer = ""
        var depth = 0
        var startLine = 0
        var startsBlank = false

        for (offset, raw) in source.components(separatedBy: .newlines).enumerated() {
            let stripped = stripComment(raw)
            if depth == 0 {
                startLine = offset + 1
                startsBlank = stripped.first?.isWhitespace ?? false
                buffer = ""
            }

            for character in stripped {
                switch character {
                case "(":
                    depth += 1
                    buffer.append(" ")
                case ")":
                    depth = max(0, depth - 1)
                    buffer.append(" ")
                default:
                    buffer.append(character)
                }
            }

            if depth == 0 {
                let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    lines.append(LogicalLine(line: startLine, text: text, startsWithBlank: startsBlank))
                }
                buffer = ""
            }
        }

        return lines
    }

    private static func stripComment(_ line: String) -> String {
        var output = ""
        var inQuotes = false
        for character in line {
            if character == "\"" {
                inQuotes.toggle()
            }
            if character == ";" && !inQuotes {
                break
            }
            output.append(character)
        }
        return output
    }

    /// Splits on whitespace, keeping quoted strings (TXT, CAA values) together with their quotes.
    private static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false

        for character in text {
            if character == "\"" {
                inQuotes.toggle()
                current.append(character)
            } else if character.isWhitespace && !inQuotes {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            } else {
                current.append(character)
            }
        }

        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }
}
