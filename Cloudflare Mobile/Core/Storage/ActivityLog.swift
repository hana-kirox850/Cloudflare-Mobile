//
//  ActivityLog.swift
//  Cloudflare Mobile
//
//  A small local log of the actions taken from this device, shown on the overview.
//

import Foundation

struct HomeActivityEntry: Codable, Identifiable {
    let zone: String
    let title: String
    let date: Date

    var id: String { "\(zone)-\(date.timeIntervalSince1970)-\(title)" }
}

enum HomeActivityLog {
    private static let key = "cfm.activity"
    private static let maximum = 20

    static func record(zone: String, title: String) {
        var entries = load()
        entries.insert(HomeActivityEntry(zone: zone, title: title, date: Date()), at: 0)
        save(Array(entries.prefix(maximum)))
    }

    static func recent(limit: Int = 2) -> [HomeActivityEntry] {
        Array(load().prefix(limit))
    }

    private static func load() -> [HomeActivityEntry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let entries = try? JSONDecoder().decode([HomeActivityEntry].self, from: data)
        else { return [] }
        return entries
    }

    private static func save(_ entries: [HomeActivityEntry]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: key)
    }
}
