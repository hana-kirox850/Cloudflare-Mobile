//
//  GraphQL.swift
//  Cloudflare Mobile
//
//  Analytics queries against https://api.cloudflare.com/client/v4/graphql
//

import Foundation

enum GQLRange: String, CaseIterable, Identifiable {
    case sixHours
    case day
    case week
    case month

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sixHours: return "6h"
        case .day: return "24h"
        case .week: return "7d"
        case .month: return "30d"
        }
    }

    var seconds: TimeInterval {
        switch self {
        case .sixHours: return 6 * 3600
        case .day: return 24 * 3600
        case .week: return 7 * 86_400
        case .month: return 30 * 86_400
        }
    }

    /// Minute buckets would blow past the group limit on longer ranges.
    var usesHours: Bool { self == .week || self == .month }
}

struct MetricPoint: Identifiable, Hashable {
    let date: Date
    let value: Double
    var id: Date { date }
}

struct MetricBucket: Identifiable, Hashable {
    let label: String
    let value: Double
    var id: String { label }
}

struct ZoneOverview: Hashable {
    var requests: Double = 0
    var bytes: Double = 0
    var cachedRequests: Double = 0
    var series: [MetricPoint] = []
    var statusBuckets: [MetricBucket] = []
    var cacheBuckets: [MetricBucket] = []
    var countryBuckets: [MetricBucket] = []

    var cacheRatio: Double {
        requests > 0 ? cachedRequests / requests : 0
    }

    var serverErrors: Double {
        statusBuckets.filter { $0.label.hasPrefix("5") }.reduce(0) { $0 + $1.value }
    }

    var clientErrors: Double {
        statusBuckets.filter { $0.label.hasPrefix("4") }.reduce(0) { $0 + $1.value }
    }
}

struct SecuritySnapshot: Hashable {
    var byAction: [MetricBucket] = []
    var topRules: [MetricBucket] = []
    var series: [MetricPoint] = []

    var total: Double {
        byAction.reduce(0) { $0 + $1.value }
    }

    var blocked: Double {
        byAction.filter { ["block", "drop", "challenge", "jschallenge", "managedchallenge"].contains($0.label.lowercased()) }
            .reduce(0) { $0 + $1.value }
    }
}

struct WorkerAnalytics: Hashable {
    var requests: Double = 0
    var errors: Double = 0
    var subrequests: Double = 0
    /// Microseconds, as Cloudflare reports them.
    var cpuP50: Double?
    var cpuP99: Double?

    var errorRate: Double {
        requests > 0 ? errors / requests : 0
    }
}

// MARK: - Response shapes

private struct ZoneOverviewResponse: Decodable {
    let viewer: Viewer

    struct Viewer: Decodable {
        let zones: [Zone]
    }

    struct Zone: Decodable {
        let byTime: [TimeGroup]?
        let byStatus: [StatusGroup]?
        let byCache: [CacheGroup]?
        let byCountry: [CountryGroup]?
    }

    struct TimeGroup: Decodable {
        let count: Int?
        let sum: Sum?
        let dimensions: Dimensions

        struct Sum: Decodable { let edgeResponseBytes: Int? }
        struct Dimensions: Decodable {
            let datetimeMinute: String?
            let datetimeHour: String?
        }
    }

    struct StatusGroup: Decodable {
        let count: Int?
        let dimensions: Dimensions
        struct Dimensions: Decodable { let edgeResponseStatus: Int? }
    }

    struct CacheGroup: Decodable {
        let count: Int?
        let dimensions: Dimensions
        struct Dimensions: Decodable { let cacheStatus: String? }
    }

    struct CountryGroup: Decodable {
        let count: Int?
        let dimensions: Dimensions
        struct Dimensions: Decodable { let clientCountryName: String? }
    }
}

private struct SecurityResponse: Decodable {
    let viewer: Viewer

    struct Viewer: Decodable {
        let zones: [Zone]
    }

    struct Zone: Decodable {
        let byAction: [ActionGroup]?
        let byRule: [RuleGroup]?
        let byTime: [TimeGroup]?
    }

    struct ActionGroup: Decodable {
        let count: Int?
        let dimensions: Dimensions
        struct Dimensions: Decodable { let action: String? }
    }

    struct RuleGroup: Decodable {
        let count: Int?
        let dimensions: Dimensions
        struct Dimensions: Decodable {
            let ruleId: String?
            let source: String?
        }
    }

    struct TimeGroup: Decodable {
        let count: Int?
        let dimensions: Dimensions
        struct Dimensions: Decodable {
            let datetimeMinute: String?
            let datetimeHour: String?
        }
    }
}

private struct WorkerAnalyticsResponse: Decodable {
    let viewer: Viewer

    struct Viewer: Decodable {
        let accounts: [Account]
    }

    struct Account: Decodable {
        let groups: [Group]?

        enum CodingKeys: String, CodingKey {
            case groups = "workersInvocationsAdaptive"
        }
    }

    struct Group: Decodable {
        let sum: Sum?
        let quantiles: Quantiles?

        struct Sum: Decodable {
            let requests: Int?
            let errors: Int?
            let subrequests: Int?
        }

        struct Quantiles: Decodable {
            let cpuTimeP50: Double?
            let cpuTimeP99: Double?
        }
    }
}

// MARK: - Queries

enum CFAnalytics {
    static func overview(zoneID: String, range: GQLRange) async throws -> ZoneOverview {
        let now = Date()
        let start = now.addingTimeInterval(-range.seconds)
        let dimension = range.usesHours ? "datetimeHour" : "datetimeMinute"

        let query = """
        query ZoneOverview($zoneTag: String!, $start: Time!, $end: Time!) {
          viewer {
            zones(filter: { zoneTag: $zoneTag }) {
              byTime: httpRequestsAdaptiveGroups(limit: 2000, filter: { datetime_geq: $start, datetime_leq: $end }) {
                count
                sum { edgeResponseBytes }
                dimensions { \(dimension) }
              }
              byStatus: httpRequestsAdaptiveGroups(limit: 50, filter: { datetime_geq: $start, datetime_leq: $end }) {
                count
                dimensions { edgeResponseStatus }
              }
              byCache: httpRequestsAdaptiveGroups(limit: 50, filter: { datetime_geq: $start, datetime_leq: $end }) {
                count
                dimensions { cacheStatus }
              }
              byCountry: httpRequestsAdaptiveGroups(limit: 8, filter: { datetime_geq: $start, datetime_leq: $end }) {
                count
                dimensions { clientCountryName }
              }
            }
          }
        }
        """

        let data: ZoneOverviewResponse = try await CFClient.shared.graphql(
            query,
            variables: [
                "zoneTag": zoneID,
                "start": CFDate.rfc3339(start),
                "end": CFDate.rfc3339(now)
            ]
        )

        var overview = ZoneOverview()
        guard let node = data.viewer.zones.first else { return overview }

        for group in node.byTime ?? [] {
            let stamp = group.dimensions.datetimeMinute ?? group.dimensions.datetimeHour
            guard let stamp, let date = CFDate.parse(stamp) else { continue }
            overview.series.append(MetricPoint(date: date, value: Double(group.count ?? 0)))
            overview.requests += Double(group.count ?? 0)
            overview.bytes += Double(group.sum?.edgeResponseBytes ?? 0)
        }
        overview.series.sort { $0.date < $1.date }

        for group in node.byStatus ?? [] {
            let status = group.dimensions.edgeResponseStatus.map(String.init) ?? "—"
            overview.statusBuckets.append(MetricBucket(label: status, value: Double(group.count ?? 0)))
        }
        overview.statusBuckets.sort { $0.value > $1.value }

        for group in node.byCache ?? [] {
            let label = group.dimensions.cacheStatus ?? "unknown"
            let count = Double(group.count ?? 0)
            overview.cacheBuckets.append(MetricBucket(label: label, value: count))
            if label.lowercased() != "miss" && label.lowercased() != "unknown" {
                overview.cachedRequests += count
            }
        }
        overview.cacheBuckets.sort { $0.value > $1.value }

        for group in node.byCountry ?? [] {
            let label = group.dimensions.clientCountryName ?? "Unknown"
            overview.countryBuckets.append(MetricBucket(label: label, value: Double(group.count ?? 0)))
        }
        overview.countryBuckets.sort { $0.value > $1.value }

        return overview
    }

    static func security(zoneID: String, range: GQLRange) async throws -> SecuritySnapshot {
        let now = Date()
        let start = now.addingTimeInterval(-range.seconds)
        let dimension = range.usesHours ? "datetimeHour" : "datetimeMinute"

        let query = """
        query ZoneSecurity($zoneTag: String!, $start: Time!, $end: Time!) {
          viewer {
            zones(filter: { zoneTag: $zoneTag }) {
              byAction: firewallEventsAdaptiveGroups(limit: 50, filter: { datetime_geq: $start, datetime_leq: $end }) {
                count
                dimensions { action }
              }
              byRule: firewallEventsAdaptiveGroups(limit: 50, filter: { datetime_geq: $start, datetime_leq: $end }) {
                count
                dimensions { ruleId source }
              }
              byTime: firewallEventsAdaptiveGroups(limit: 2000, filter: { datetime_geq: $start, datetime_leq: $end }) {
                count
                dimensions { \(dimension) }
              }
            }
          }
        }
        """

        let data: SecurityResponse = try await CFClient.shared.graphql(
            query,
            variables: [
                "zoneTag": zoneID,
                "start": CFDate.rfc3339(start),
                "end": CFDate.rfc3339(now)
            ]
        )

        var snapshot = SecuritySnapshot()
        guard let node = data.viewer.zones.first else { return snapshot }

        for group in node.byAction ?? [] {
            snapshot.byAction.append(MetricBucket(label: group.dimensions.action ?? "unknown", value: Double(group.count ?? 0)))
        }
        snapshot.byAction.sort { $0.value > $1.value }

        for group in node.byRule ?? [] {
            let rule = group.dimensions.ruleId ?? "—"
            let source = group.dimensions.source ?? ""
            let label = source.isEmpty ? rule : "\(rule) · \(source)"
            snapshot.topRules.append(MetricBucket(label: label, value: Double(group.count ?? 0)))
        }
        snapshot.topRules.sort { $0.value > $1.value }
        if snapshot.topRules.count > 8 { snapshot.topRules = Array(snapshot.topRules.prefix(8)) }

        for group in node.byTime ?? [] {
            let stamp = group.dimensions.datetimeMinute ?? group.dimensions.datetimeHour
            guard let stamp, let date = CFDate.parse(stamp) else { continue }
            snapshot.series.append(MetricPoint(date: date, value: Double(group.count ?? 0)))
        }
        snapshot.series.sort { $0.date < $1.date }

        return snapshot
    }

    static func worker(accountID: String, scriptName: String, range: GQLRange) async throws -> WorkerAnalytics {
        let now = Date()
        let start = now.addingTimeInterval(-range.seconds)

        let query = """
        query WorkerAnalytics($accountTag: String!, $scriptName: String!, $start: Time!, $end: Time!) {
          viewer {
            accounts(filter: { accountTag: $accountTag }) {
              workersInvocationsAdaptive(limit: 1000, filter: { scriptName: $scriptName, datetime_geq: $start, datetime_leq: $end }) {
                sum { requests errors subrequests }
                quantiles { cpuTimeP50 cpuTimeP99 }
              }
            }
          }
        }
        """

        let data: WorkerAnalyticsResponse = try await CFClient.shared.graphql(
            query,
            variables: [
                "accountTag": accountID,
                "scriptName": scriptName,
                "start": CFDate.rfc3339(start),
                "end": CFDate.rfc3339(now)
            ]
        )

        var snapshot = WorkerAnalytics()
        guard let account = data.viewer.accounts.first else { return snapshot }

        for group in account.groups ?? [] {
            snapshot.requests += Double(group.sum?.requests ?? 0)
            snapshot.errors += Double(group.sum?.errors ?? 0)
            snapshot.subrequests += Double(group.sum?.subrequests ?? 0)
            if let p50 = group.quantiles?.cpuTimeP50 {
                snapshot.cpuP50 = max(snapshot.cpuP50 ?? 0, p50)
            }
            if let p99 = group.quantiles?.cpuTimeP99 {
                snapshot.cpuP99 = max(snapshot.cpuP99 ?? 0, p99)
            }
        }

        return snapshot
    }
}
