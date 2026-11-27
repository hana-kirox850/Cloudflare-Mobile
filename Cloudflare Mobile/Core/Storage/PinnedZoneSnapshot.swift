//
//  PinnedZoneSnapshot.swift
//  Cloudflare Mobile
//
//  The numbers the home-screen widget shows. The app writes them to the shared
//  app-group container whenever it refreshes the overview; the widget reads them.
//  The widget extension keeps its own reader with the same field names and raw values,
//  so change this file and the widget's reader together.
//

import Foundation

struct PinnedZoneSnapshot: Codable, Identifiable, Hashable {
    enum Status: String, Codable {
        case active
        case paused
        case developmentMode
        case inactive
    }

    let zoneID: String
    let name: String
    let status: Status
    /// Requests over the last 24 hours. Nil when the analytics query failed.
    let requests: Double?
    /// Cache hit ratio from 0 to 1. Nil when the analytics query failed.
    let cachedRatio: Double?

    var id: String { zoneID }
}

struct PinnedZonesSnapshot: Codable {
    static let appGroup = "group.com.organizationName.Cloudflare-Mobile.shared"
    static let fileName = "pinned-zones.json"

    let accountName: String
    let updated: Date
    let zones: [PinnedZoneSnapshot]

    static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(fileName)
    }

    static func load() -> PinnedZonesSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PinnedZonesSnapshot.self, from: data)
    }

    func save() {
        guard let url = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
