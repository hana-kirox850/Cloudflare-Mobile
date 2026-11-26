//
//  SigV4.swift
//  Cloudflare Mobile
//
//  AWS Signature Version 4 signing for R2's S3-compatible API.
//

import Foundation
import CryptoKit

struct R2Credentials: Codable, Equatable {
    let accessKeyID: String
    let secretAccessKey: String

    var isComplete: Bool {
        !accessKeyID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !secretAccessKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

enum SigV4 {
    /// Builds a signed request. `path` is already percent-encoded and starts with "/".
    static func signedRequest(
        method: String,
        host: String,
        path: String,
        query: [(String, String)],
        body: Data,
        credentials: R2Credentials,
        region: String = "auto",
        service: String = "s3",
        contentType: String? = nil,
        date: Date = Date()
    ) throws -> URLRequest {
        var encodedPairs: [(key: String, value: String)] = []
        encodedPairs.reserveCapacity(query.count)
        for pair in query {
            encodedPairs.append((key: uriEncode(pair.0), value: uriEncode(pair.1)))
        }
        encodedPairs.sort { left, right in
            if left.key == right.key { return left.value < right.value }
            return left.key < right.key
        }
        var queryParts: [String] = []
        queryParts.reserveCapacity(encodedPairs.count)
        for pair in encodedPairs {
            queryParts.append(pair.key + "=" + pair.value)
        }
        let canonicalQuery: String = queryParts.joined(separator: "&")

        let amzDate = amzDateFormatter.string(from: date)
        let dateStamp = dateStampFormatter.string(from: date)
        let payloadHash = sha256Hex(body)

        var canonicalHeaders: String = "host:" + host + "\n"
        canonicalHeaders += "x-amz-content-sha256:" + payloadHash + "\n"
        canonicalHeaders += "x-amz-date:" + amzDate + "\n"
        let signedHeaders: String = "host;x-amz-content-sha256;x-amz-date"

        let canonicalRequest: String = method + "\n"
            + path + "\n"
            + canonicalQuery + "\n"
            + canonicalHeaders + "\n"
            + signedHeaders + "\n"
            + payloadHash

        let scope: String = dateStamp + "/" + region + "/" + service + "/aws4_request"
        let canonicalRequestHash: String = sha256Hex(Data(canonicalRequest.utf8))
        let stringToSign: String = "AWS4-HMAC-SHA256" + "\n"
            + amzDate + "\n"
            + scope + "\n"
            + canonicalRequestHash

        let signingKey: Data = signatureKey(
            secret: credentials.secretAccessKey,
            dateStamp: dateStamp,
            region: region,
            service: service
        )
        let signature: String = hex(hmac(signingKey, stringToSign))

        let credentialPart: String = "Credential=" + credentials.accessKeyID + "/" + scope
        let signedHeadersPart: String = "SignedHeaders=" + signedHeaders
        let signaturePart: String = "Signature=" + signature
        let authorization: String = "AWS4-HMAC-SHA256 "
            + credentialPart + ", "
            + signedHeadersPart + ", "
            + signaturePart

        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.percentEncodedPath = path
        if !canonicalQuery.isEmpty {
            components.percentEncodedQuery = canonicalQuery
        }
        guard let url = components.url else { throw R2Error.decoding("The R2 request address could not be built.") }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(amzDate, forHTTPHeaderField: "X-Amz-Date")
        request.setValue(payloadHash, forHTTPHeaderField: "X-Amz-Content-Sha256")
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        if let contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if method != "GET" && method != "HEAD" {
            request.httpBody = body
        }
        return request
    }

    // MARK: - Encoding helpers

    static func uriEncode(_ string: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return string.addingPercentEncoding(withAllowedCharacters: allowed) ?? string
    }

    static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return hex(Data(digest))
    }

    static func hex(_ data: Data) -> String {
        var output = ""
        output.reserveCapacity(data.count * 2)
        for byte in data {
            output += String(format: "%02x", byte)
        }
        return output
    }

    // MARK: - Key derivation

    private static func signatureKey(secret: String, dateStamp: String, region: String, service: String) -> Data {
        let kDate = hmac(Data("AWS4\(secret)".utf8), dateStamp)
        let kRegion = hmac(kDate, region)
        let kService = hmac(kRegion, service)
        return hmac(kService, "aws4_request")
    }

    private static func hmac(_ key: Data, _ string: String) -> Data {
        let mac = HMAC<SHA256>.authenticationCode(for: Data(string.utf8), using: SymmetricKey(data: key))
        return Data(mac)
    }

    private static let amzDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return formatter
    }()

    private static let dateStampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd"
        return formatter
    }()
}
