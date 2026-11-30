//
//  PlatformModels.swift
//  Cloudflare Mobile
//
//  Workers, Pages, KV, R2, D1 and Queues.
//

import Foundation

// MARK: - Workers

struct CFWorkerScript: Decodable, Identifiable {
    let id: String
    let etag: String?
    let createdOn: String?
    let modifiedOn: String?
    let usageModel: String?

    enum CodingKeys: String, CodingKey {
        case id
        case etag
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
        case usageModel = "usage_model"
    }
}

struct CFWorkerRoute: Decodable, Identifiable {
    let id: String
    let pattern: String?
    let script: String?
}

struct CFWorkerSchedules: Decodable {
    let schedules: [Schedule]?

    struct Schedule: Decodable {
        let cron: String?
        let createdOn: String?
        let modifiedOn: String?

        enum CodingKeys: String, CodingKey {
            case cron
            case createdOn = "created_on"
            case modifiedOn = "modified_on"
        }
    }
}

struct CFWorkerDeployments: Decodable {
    let deployments: [Deployment]?

    struct Deployment: Decodable, Identifiable {
        let id: String
        let createdOn: String?
        let source: String?
        let versions: [Version]?

        enum CodingKeys: String, CodingKey {
            case id
            case source
            case versions
            case createdOn = "created_on"
        }

        struct Version: Decodable {
            let versionId: String?
            let percentage: Double?

            enum CodingKeys: String, CodingKey {
                case percentage
                case versionId = "version_id"
            }
        }
    }
}

struct CFWorkerSubdomain: Decodable {
    let enabled: Bool?
    let previewsEnabled: Bool?

    enum CodingKeys: String, CodingKey {
        case enabled
        case previewsEnabled = "previews_enabled"
    }
}

struct CFWorkerVersion: Decodable, Identifiable {
    let id: String
    let number: Int?
    let createdOn: String?
    let annotations: Annotations?

    struct Annotations: Decodable {
        let workersMessage: String?
        let workersTriggeredBy: String?

        enum CodingKeys: String, CodingKey {
            case workersMessage = "workers/message"
            case workersTriggeredBy = "workers/triggered_by"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id
        case number
        case annotations
        case createdOn = "created_on"
    }

    var message: String? {
        guard let workersMessage = annotations?.workersMessage, !workersMessage.isEmpty else { return nil }
        return workersMessage
    }
}

/// The versions endpoint answers with either an array or `{ "items": [...] }`.
struct CFWorkerVersionList: Decodable {
    let items: [CFWorkerVersion]
    let count: Int?

    private struct Wrapper: Decodable {
        let items: [CFWorkerVersion]?
        let count: Int?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let array = try? container.decode([CFWorkerVersion].self) {
            items = array
            count = array.count
            return
        }
        let wrapper = try container.decode(Wrapper.self)
        items = wrapper.items ?? []
        count = wrapper.count
    }
}

struct CFWorkerScriptSettings: Decodable {
    let logpush: Bool?
    let observability: Observability?
    let tailConsumers: [CFJSONValue]?

    struct Observability: Decodable {
        let enabled: Bool?
        let headSamplingRate: Double?

        enum CodingKeys: String, CodingKey {
            case enabled
            case headSamplingRate = "head_sampling_rate"
        }
    }

    enum CodingKeys: String, CodingKey {
        case logpush
        case observability
        case tailConsumers = "tail_consumers"
    }
}

/// The classic script settings endpoint, which also reports the compatibility date.
struct CFWorkerSettings: Decodable {
    let compatibilityDate: String?
    let compatibilityFlags: [String]?
    let logpush: Bool?
    let observability: CFWorkerScriptSettings.Observability?
    let tailConsumers: [CFJSONValue]?

    enum CodingKeys: String, CodingKey {
        case logpush
        case observability
        case compatibilityDate = "compatibility_date"
        case compatibilityFlags = "compatibility_flags"
        case tailConsumers = "tail_consumers"
    }
}

// MARK: - Pages

struct CFPagesProject: Decodable, Identifiable {
    let id: String
    let name: String
    let subdomain: String?
    let domains: [String]?
    let createdOn: String?
    let productionBranch: String?
    let latestDeployment: CFPagesDeployment?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case subdomain
        case domains
        case createdOn = "created_on"
        case productionBranch = "production_branch"
        case latestDeployment = "latest_deployment"
    }
}

struct CFPagesDeployment: Decodable, Identifiable {
    let id: String
    let url: String?
    let environment: String?
    let createdOn: String?
    let projectName: String?
    let latestStage: Stage?

    struct Stage: Decodable {
        let name: String?
        let status: String?
    }

    enum CodingKeys: String, CodingKey {
        case id
        case url
        case environment
        case createdOn = "created_on"
        case projectName = "project_name"
        case latestStage = "latest_stage"
    }

    var stageLabel: String {
        guard let latestStage else { return environment ?? "—" }
        let name = latestStage.name ?? "stage"
        let status = latestStage.status ?? "unknown"
        return "\(name) · \(status)"
    }

    var isFailure: Bool {
        (latestStage?.status ?? "").lowercased().contains("fail")
    }
}

// MARK: - KV

struct CFKVNamespace: Decodable, Identifiable {
    let id: String
    let title: String?
    let supportsUrlEncoding: Bool?

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case supportsUrlEncoding = "supports_url_encoding"
    }
}

struct CFKVKey: Decodable, Identifiable {
    let name: String
    let expiration: Int?
    let metadata: CFJSONValue?

    var id: String { name }
}

// MARK: - R2

struct CFR2Bucket: Decodable, Identifiable {
    let name: String
    let creationDate: String?
    let location: String?
    let storageClass: String?

    var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name
        case creationDate = "creation_date"
        case location
        case storageClass = "storage_class"
    }
}

// MARK: - D1

struct CFD1Database: Decodable, Identifiable {
    let uuid: String
    let name: String
    let version: String?
    let numTables: Int?
    let fileSize: Int?
    let createdAt: String?

    var id: String { uuid }

    enum CodingKeys: String, CodingKey {
        case uuid
        case name
        case version
        case numTables = "num_tables"
        case fileSize = "file_size"
        case createdAt = "created_at"
    }
}

struct CFD1QueryResponse: Decodable {
    let results: [CFJSONValue]?
    let success: Bool?
    let meta: Meta?

    struct Meta: Decodable {
        let duration: Double?
        let rowsRead: Int?
        let rowsWritten: Int?
        let changes: Int?

        enum CodingKeys: String, CodingKey {
            case duration
            case changes
            case rowsRead = "rows_read"
            case rowsWritten = "rows_written"
        }
    }
}

struct CFD1Export: Decodable {
    let atBookmark: String?
    let status: String?
    let result: Result?

    struct Result: Decodable {
        let filename: String?
        let signedUrl: String?

        enum CodingKeys: String, CodingKey {
            case filename
            case signedUrl = "signed_url"
        }
    }

    enum CodingKeys: String, CodingKey {
        case status
        case result
        case atBookmark = "at_bookmark"
    }

    var isComplete: Bool { (status ?? "").lowercased() == "complete" }
    var hasFailed: Bool { (status ?? "").lowercased() == "error" }
    var signedURL: URL? {
        guard let raw = result?.signedUrl, !raw.isEmpty else { return nil }
        return URL(string: raw)
    }
}

struct CFD1Bookmark: Decodable {
    let bookmark: String?
    let timestamp: String?
}

struct CFD1Restore: Decodable {
    let message: String?
}

// MARK: - Queues

struct CFQueue: Decodable, Identifiable {
    let queueId: String
    let queueName: String
    let createdOn: String?
    let modifiedOn: String?
    let consumersTotalCount: Int?
    let producersTotalCount: Int?

    var id: String { queueId }

    enum CodingKeys: String, CodingKey {
        case queueId = "queue_id"
        case queueName = "queue_name"
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
        case consumersTotalCount = "consumers_total_count"
        case producersTotalCount = "producers_total_count"
    }
}
