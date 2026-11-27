//
//  WidgetReloader.swift
//  Cloudflare Mobile
//

import Foundation
import WidgetKit

enum WidgetReloader {
    static func reloadAll() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
