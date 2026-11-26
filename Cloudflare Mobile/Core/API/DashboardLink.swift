//
//  DashboardLink.swift
//  Cloudflare Mobile
//
//  Deep links into the web dashboard for the few things the API cannot do.
//

import Foundation
import SwiftUI

enum DashboardLink {
    static func zone(_ zone: CFZone, path: String = "") -> URL? {
        let account = zone.account?.id ?? ""
        return URL(string: "https://dash.cloudflare.com/\(account)/\(zone.name)\(path)")
    }

    static func account(_ accountID: String?, path: String = "") -> URL? {
        guard let accountID else { return URL(string: "https://dash.cloudflare.com") }
        return URL(string: "https://dash.cloudflare.com/\(accountID)\(path)")
    }

    static let apiTokens = URL(string: "https://dash.cloudflare.com/profile/api-tokens")!
}

/// A footer row that explains what lives only on the web, with a tap-through.
struct DashboardLinkRow: View {
    let title: String
    let url: URL?
    var detail: String?

    var body: some View {
        if let url {
            Link(destination: url) {
                HStack(spacing: 10) {
                    Image(systemName: "safari")
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if let detail {
                            Text(detail)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        }
    }
}
