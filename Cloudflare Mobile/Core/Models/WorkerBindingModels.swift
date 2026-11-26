//
//  WorkerBindingModels.swift
//  Cloudflare Mobile
//
//  The bindings attached to a Worker script.
//

import Foundation

struct CFWorkerBinding: Decodable, Identifiable {
    let name: String?
    let type: String?
    let namespaceId: String?
    let databaseId: String?
    let bucketName: String?
    let queueName: String?
    let className: String?
    let text: String?
    let service: String?
    let environment: String?

    enum CodingKeys: String, CodingKey {
        case name
        case type
        case text
        case service
        case environment
        case namespaceId = "namespace_id"
        case databaseId = "id"
        case bucketName = "bucket_name"
        case queueName = "queue_name"
        case className = "class_name"
    }

    var id: String { name ?? type ?? "binding" }

    var typeLabel: String {
        switch (type ?? "").lowercased() {
        case "kv_namespace": return "KV"
        case "d1": return "D1"
        case "r2_bucket": return "R2"
        case "queue": return "Queue"
        case "secret_text": return "Secret"
        case "plain_text": return "Text"
        case "json": return "JSON"
        case "service": return "Service"
        case "durable_object_namespace": return "Durable Object"
        case "analytics_engine": return "Analytics"
        case "inherit": return "Inherited"
        case "wasm_module": return "WASM"
        case "text_blob": return "Blob"
        case "ai": return "Workers AI"
        default: return (type ?? "Binding").replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var valueSummary: String {
        if let namespaceId { return namespaceId }
        if let databaseId { return databaseId }
        if let bucketName { return bucketName }
        if let queueName { return queueName }
        if let service {
            if let environment, !environment.isEmpty { return "\(service) · \(environment)" }
            return service
        }
        if let className { return className }
        if let text, !text.isEmpty { return text }
        if type == "secret_text" { return "Write-only" }
        return "—"
    }

    var isSecret: Bool { type == "secret_text" }

    /// Detaching is offered only for the two resources the app attaches.
    var isDetachable: Bool { type == "kv_namespace" || type == "d1" }
}

enum WorkerBindingNames {
    static func isValid(_ name: String) -> Bool {
        name.range(of: "^[A-Za-z_$][A-Za-z0-9_$]*$", options: .regularExpression) != nil
    }

    static func suggested(for title: String) -> String {
        let characters = title.uppercased().map { character -> Character in
            if character.isLetter || character.isNumber { return character }
            return "_"
        }
        var name = String(characters)
        if let first = name.first, first.isNumber { name = "B" + name }
        return name.isEmpty ? "BINDING" : name
    }
}
