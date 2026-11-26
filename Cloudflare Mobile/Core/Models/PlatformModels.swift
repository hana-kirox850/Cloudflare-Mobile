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
