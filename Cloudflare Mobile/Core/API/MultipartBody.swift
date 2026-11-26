//
//  MultipartBody.swift
//  Cloudflare Mobile
//
//  A tiny multipart/form-data writer for Workers script uploads.
//

import Foundation

struct MultipartBody {
    let boundary: String
    private(set) var data = Data()

    init() {
        boundary = "Boundary-\(UUID().uuidString)"
    }

    mutating func addPart(name: String, filename: String?, contentType: String, content: Data) {
        var header = "--\(boundary)\r\n"
        if let filename {
            header += "Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n"
        } else {
            header += "Content-Disposition: form-data; name=\"\(name)\"\r\n"
        }
        header += "Content-Type: \(contentType)\r\n\r\n"
        data.append(Data(header.utf8))
        data.append(content)
        data.append(Data("\r\n".utf8))
    }

    func finalized() -> Data {
        var finished = data
        finished.append(Data("--\(boundary)--\r\n".utf8))
        return finished
    }
}
