//
//  R2Client.swift
//  Cloudflare Mobile
//
//  The subset of the S3 API needed to browse a bucket: list, upload, download, delete.
//

import Foundation

struct R2Object: Identifiable, Hashable {
    let key: String
    let size: Int
    let lastModified: Date?

    var id: String { key }

    var displayName: String {
        key.split(separator: "/").last.map(String.init) ?? key
    }
}

struct R2Page {
    var objects: [R2Object] = []
    var prefixes: [String] = []
    var isTruncated = false
    var nextToken: String?
}

enum R2Error: LocalizedError {
    case http(status: Int, code: String?, message: String?)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case let .http(status, code, message):
            var parts: [String] = []
            if let code, !code.isEmpty { parts.append(code) }
            if let message, !message.isEmpty { parts.append(message) }
            let detail = parts.joined(separator: ": ")
            if status == 401 || status == 403 {
                return detail.isEmpty
                    ? "R2 rejected these access keys."
                    : "R2 rejected the request — \(detail)"
            }
            return detail.isEmpty ? "R2 returned HTTP \(status)." : "\(detail) (HTTP \(status))"
        case let .decoding(text):
            return text
        }
    }
}

struct R2Client {
    let accountID: String
    let credentials: R2Credentials

    private var host: String { "\(accountID).r2.cloudflarestorage.com" }

    // MARK: - Operations

    func list(
        bucket: String,
        prefix: String,
        delimiter: String = "/",
        maxKeys: Int = 100,
        continuationToken: String? = nil
    ) async throws -> R2Page {
        var query: [(String, String)] = [
            ("list-type", "2"),
            ("max-keys", String(maxKeys))
        ]
        if !prefix.isEmpty { query.append(("prefix", prefix)) }
        if !delimiter.isEmpty { query.append(("delimiter", delimiter)) }
        if let continuationToken { query.append(("continuation-token", continuationToken)) }

        let request = try SigV4.signedRequest(
            method: "GET",
            host: host,
            path: encodedPath(bucket: bucket, key: ""),
            query: query,
            body: Data(),
            credentials: credentials
        )
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response: response, data: data)
        return try R2ListParser().parse(data)
    }

    func upload(bucket: String, key: String, data: Data, contentType: String) async throws {
        let request = try SigV4.signedRequest(
            method: "PUT",
            host: host,
            path: encodedPath(bucket: bucket, key: key),
            query: [],
            body: data,
            credentials: credentials,
            contentType: contentType
        )
        let (body, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response: response, data: body)
    }

    func download(
        bucket: String,
        key: String,
        to destination: URL,
        progress: @escaping (Double) -> Void
    ) async throws {
        let request = try SigV4.signedRequest(
            method: "GET",
            host: host,
            path: encodedPath(bucket: bucket, key: key),
            query: [],
            body: Data(),
            credentials: credentials
        )
        let delegate = R2DownloadProgress(progress: progress)
        let (temporaryURL, response) = try await URLSession.shared.download(for: request, delegate: delegate)

        guard let http = response as? HTTPURLResponse else {
            throw R2Error.decoding("R2 returned no response.")
        }
        if http.statusCode >= 400 {
            let snippet = (try? Data(contentsOf: temporaryURL)).map { $0.prefix(4_096) } ?? Data()
            let parsed = R2ErrorParser.parse(Data(snippet))
            throw R2Error.http(status: http.statusCode, code: parsed.code, message: parsed.message)
        }

        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
    }

    func delete(bucket: String, key: String) async throws {
        let request = try SigV4.signedRequest(
            method: "DELETE",
            host: host,
            path: encodedPath(bucket: bucket, key: key),
            query: [],
            body: Data(),
            credentials: credentials
        )
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response: response, data: data)
    }

    /// Lists everything under `prefix` (recursively) and deletes it object by object.
    @discardableResult
    func deletePrefix(
        bucket: String,
        prefix: String,
        progress: @escaping (Int, Int) -> Void
    ) async throws -> Int {
        var keys: [String] = []
        var token: String?
        var pages = 0

        repeat {
            try Task.checkCancellation()
            let page = try await list(
                bucket: bucket,
                prefix: prefix,
                delimiter: "",
                maxKeys: 1_000,
                continuationToken: token
            )
            keys.append(contentsOf: page.objects.map(\.key))
            token = page.isTruncated ? page.nextToken : nil
            pages += 1
        } while token != nil && pages < 10

        var deleted = 0
        for key in keys {
            try Task.checkCancellation()
            try await delete(bucket: bucket, key: key)
            deleted += 1
            progress(deleted, keys.count)
        }
        return deleted
    }

    // MARK: - Helpers

    private func encodedPath(bucket: String, key: String) -> String {
        var path = "/" + SigV4.uriEncode(bucket)
        if !key.isEmpty {
            let encodedKey = key
                .split(separator: "/", omittingEmptySubsequences: false)
                .map { SigV4.uriEncode(String($0)) }
                .joined(separator: "/")
            path += "/" + encodedKey
        }
        return path
    }

    private static func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw R2Error.decoding("R2 returned no response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let parsed = R2ErrorParser.parse(data)
            throw R2Error.http(status: http.statusCode, code: parsed.code, message: parsed.message)
        }
    }
}

// MARK: - Progress

final class R2DownloadProgress: NSObject, URLSessionDownloadDelegate {
    private let progress: (Double) -> Void

    init(progress: @escaping (Double) -> Void) {
        self.progress = progress
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progress(min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The async download API hands the file back directly.
    }
}

// MARK: - XML

final class R2ListParser: NSObject, XMLParserDelegate {
    private var objects: [R2Object] = []
    private var prefixes: [String] = []
    private var isTruncated = false
    private var nextToken: String?

    private var text = ""
    private var inContents = false
    private var inCommonPrefixes = false
    private var currentKey: String?
    private var currentSize = 0
    private var currentModified: String?

    func parse(_ data: Data) throws -> R2Page {
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() else {
            throw R2Error.decoding("The bucket listing could not be read.")
        }
        return R2Page(objects: objects, prefixes: prefixes, isTruncated: isTruncated, nextToken: nextToken)
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        text = ""
        if elementName == "Contents" {
            inContents = true
            currentKey = nil
            currentSize = 0
            currentModified = nil
        }
        if elementName == "CommonPrefixes" { inCommonPrefixes = true }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "Key":
            if inContents { currentKey = value }
        case "Size":
            if inContents { currentSize = Int(value) ?? 0 }
        case "LastModified":
            if inContents { currentModified = value }
        case "Prefix":
            if inCommonPrefixes { prefixes.append(value) }
        case "IsTruncated":
            isTruncated = value.lowercased() == "true"
        case "NextContinuationToken":
            nextToken = value
        case "Contents":
            if let key = currentKey {
                objects.append(R2Object(key: key, size: currentSize, lastModified: CFDate.parse(currentModified)))
            }
            inContents = false
        case "CommonPrefixes":
            inCommonPrefixes = false
        default:
            break
        }
        text = ""
    }
}

final class R2ErrorParser: NSObject, XMLParserDelegate {
    private(set) var code: String?
    private(set) var message: String?
    private var text = ""

    static func parse(_ data: Data) -> (code: String?, message: String?) {
        let parser = R2ErrorParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        return (parser.code, parser.message)
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if elementName == "Code" { code = value }
        if elementName == "Message" { message = value }
        text = ""
    }
}
