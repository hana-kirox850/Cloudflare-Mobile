//
//  CFClient.swift
//  Cloudflare Mobile
//
//  One actor owns every request to the Cloudflare API v4.
//

import Foundation

enum CFMethod: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

enum CFJSON {
    static func data<T: Encodable>(_ value: T) throws -> Data {
        do {
            return try JSONEncoder().encode(value)
        } catch {
            throw CFError.decoding(error.localizedDescription)
        }
    }

    static func object(_ value: [String: Any]) throws -> Data {
        do {
            return try JSONSerialization.data(withJSONObject: value)
        } catch {
            throw CFError.decoding(error.localizedDescription)
        }
    }
}

actor CFClient {
    static let shared = CFClient()

    private let baseString = "https://api.cloudflare.com/client/v4"
    private let session: URLSession
    private var token: String?

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.waitsForConnectivity = true
        session = URLSession(configuration: configuration)
    }

    func setToken(_ value: String?) {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        token = (trimmed?.isEmpty ?? true) ? nil : trimmed
    }

    // MARK: - Typed helpers

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        let envelope: CFEnvelope<T> = try await rawRequest(.get, path, query: query, body: nil, contentType: "application/json")
        return try unwrap(envelope)
    }

    func post<B: Encodable, T: Decodable>(_ path: String, body: B) async throws -> T {
        let envelope: CFEnvelope<T> = try await rawRequest(.post, path, query: [], body: try CFJSON.data(body), contentType: "application/json")
        return try unwrap(envelope)
    }

    func post<T: Decodable>(_ path: String, json: [String: Any]) async throws -> T {
        let envelope: CFEnvelope<T> = try await rawRequest(.post, path, query: [], body: try CFJSON.object(json), contentType: "application/json")
        return try unwrap(envelope)
    }

    func put<B: Encodable, T: Decodable>(_ path: String, body: B) async throws -> T {
        let envelope: CFEnvelope<T> = try await rawRequest(.put, path, query: [], body: try CFJSON.data(body), contentType: "application/json")
        return try unwrap(envelope)
    }

    func put<T: Decodable>(_ path: String, json: [String: Any]) async throws -> T {
        let envelope: CFEnvelope<T> = try await rawRequest(.put, path, query: [], body: try CFJSON.object(json), contentType: "application/json")
        return try unwrap(envelope)
    }

    func patch<T: Decodable>(_ path: String, json: [String: Any]) async throws -> T {
        let envelope: CFEnvelope<T> = try await rawRequest(.patch, path, query: [], body: try CFJSON.object(json), contentType: "application/json")
        return try unwrap(envelope)
    }

    func delete<T: Decodable>(_ path: String) async throws -> T {
        let envelope: CFEnvelope<T> = try await rawRequest(.delete, path, query: [], body: nil, contentType: "application/json")
        return try unwrap(envelope)
    }

    /// Follows `result_info.total_pages` so large accounts behave like small ones.
    func list<T: Decodable>(
        _ path: String,
        query: [URLQueryItem] = [],
        perPage: Int = 50,
        maxPages: Int = 12
    ) async throws -> [T] {
        var accumulated: [T] = []
        var page = 1
        while page <= maxPages {
            var items = query
            items.append(URLQueryItem(name: "page", value: String(page)))
            items.append(URLQueryItem(name: "per_page", value: String(perPage)))
            let envelope: CFEnvelope<[T]> = try await rawRequest(.get, path, query: items, body: nil, contentType: "application/json")
            let batch = envelope.result ?? []
            accumulated.append(contentsOf: batch)
            let totalPages = envelope.resultInfo?.totalPages ?? 1
            if batch.isEmpty || page >= totalPages { break }
            page += 1
        }
        return accumulated
    }

    /// Multipart upload (Workers script content, KV metadata + value).
    func upload<T: Decodable>(_ method: CFMethod, _ path: String, body: Data, boundary: String) async throws -> T {
        let envelope: CFEnvelope<T> = try await rawRequest(
            method,
            path,
            query: [],
            body: body,
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
        return try unwrap(envelope)
    }

    /// Raw request/response for endpoints that do not use the JSON envelope (KV values).
    func raw(_ method: CFMethod, _ path: String, body: Data? = nil, contentType: String = "text/plain") async throws -> Data {
        let (data, status) = try await perform(method, path, query: [], body: body, contentType: contentType)
        if status >= 400 {
            let messages = (try? JSONDecoder().decode(CFEnvelope<CFEmpty>.self, from: data))?.errors ?? []
            throw CFError.http(status: status, messages: messages)
        }
        return data
    }

    // MARK: - GraphQL analytics
    func graphql<T: Decodable>(_ query: String, variables: [String: Any] = [:]) async throws -> T {
        let payload: [String: Any] = ["query": query, "variables": variables]
        let body: Data
        do {
            body = try JSONSerialization.data(withJSONObject: payload)
        } catch {
            throw CFError.decoding(error.localizedDescription)
        }
        let (data, status) = try await perform(.post, "graphql", query: [], body: body, contentType: "application/json")
        guard status < 400 else {
            let messages = (try? JSONDecoder().decode(CFEnvelope<CFEmpty>.self, from: data))?.errors ?? []
            throw CFError.http(status: status, messages: messages)
        }
        let response: GQLResponse<T>
        do {
            response = try JSONDecoder().decode(GQLResponse<T>.self, from: data)
        } catch {
            throw CFError.decoding(error.localizedDescription)
        }
        if let value = response.data { return value }
        let messages = response.errors?.map(\.message) ?? []
        throw CFError.graphql(messages)
    }

    // MARK: - Plumbing

    private func unwrap<T: Decodable>(_ envelope: CFEnvelope<T>) throws -> T {
        if let result = envelope.result { return result }
        if let empty = CFEmpty() as? T { return empty }
        throw CFError.decoding("The response contained no data.")
    }

    private func rawRequest<T: Decodable>(
        _ method: CFMethod,
        _ path: String,
        query: [URLQueryItem],
        body: Data?,
        contentType: String
    ) async throws -> CFEnvelope<T> {
        let (data, status) = try await perform(method, path, query: query, body: body, contentType: contentType)

        if status >= 400, let failure = try? JSONDecoder().decode(CFEnvelope<CFEmpty>.self, from: data) {
            if status == 401, failure.errors?.isEmpty ?? true {
                throw CFError.unauthorized
            }
            throw CFError.http(status: status, messages: failure.errors ?? [])
        }

        if data.isEmpty || status >= 400 {
            if status >= 400 { throw CFError.http(status: status, messages: []) }
            return CFEnvelope(success: true, errors: nil, messages: nil, result: nil, resultInfo: nil)
        }

        do {
            let envelope = try JSONDecoder().decode(CFEnvelope<T>.self, from: data)
            if envelope.success == false {
                throw CFError.http(status: status, messages: envelope.errors ?? [])
            }
            return envelope
        } catch let error as CFError {
            throw error
        } catch {
            throw CFError.decoding(error.localizedDescription)
        }
    }

    private func perform(
        _ method: CFMethod,
        _ path: String,
        query: [URLQueryItem],
        body: Data?,
        contentType: String
    ) async throws -> (Data, Int) {
        guard let token else { throw CFError.noToken }
        let trimmedPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        guard var components = URLComponents(string: baseString + "/" + trimmedPath) else {
            throw CFError.invalidURL
        }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw CFError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }

        var attempt = 0
        while true {
            attempt += 1
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw CFError.invalidURL }

                if http.statusCode == 429, attempt < 3 {
                    let header = http.value(forHTTPHeaderField: "Retry-After") ?? "2"
                    let seconds = min(Double(header) ?? 2, 6)
                    try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                    continue
                }
                if http.statusCode >= 500, attempt < 2 {
                    try await Task.sleep(nanoseconds: 800_000_000)
                    continue
                }
                return (data, http.statusCode)
            } catch let error as CFError {
                throw error
            } catch {
                let nsError = error as NSError
                let retryable = (nsError.domain == NSURLErrorDomain
                    && [NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorCannotConnectToHost].contains(nsError.code))
                if retryable, attempt < 2 { continue }
                throw CFError.transport(error.localizedDescription)
            }
        }
    }
}
