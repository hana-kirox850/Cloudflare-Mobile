//
//  RootView.swift
//  Cloudflare Mobile
//

import SwiftUI

struct RootView: View {
    @State private var app = AppState()

    var body: some View {
        Group {
            switch app.phase {
            case .starting:
                StartingView()
            case .needsToken:
                SignInView()
            case .ready:
                MainTabView()
            }
        }
        .environment(app)
        .tint(.cfOrange)
        .task { await app.start() }
    }
}

private struct StartingView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "cloud.fill")
                .font(.system(size: 44))
                .foregroundStyle(Color.cfOrange)
            ProgressView()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}

struct MainTabView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        TabView {
            HomeTab()
                .tabItem { Label("Overview", systemImage: "rectangle.grid.2x2") }

            ZonesTab()
                .tabItem { Label("Zones", systemImage: "globe") }

            WorkersTab()
                .tabItem { Label("Workers", systemImage: "chevron.left.forwardslash.chevron.right") }

            StorageTab()
                .tabItem { Label("Storage", systemImage: "externaldrive") }

            ZeroTrustTab()
                .tabItem { Label("Zero Trust", systemImage: "lock.shield") }

            AccountTab()
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
        }
        .tint(.cfOrange)
    }
}
