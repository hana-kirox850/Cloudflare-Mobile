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
        .onOpenURL { url in
            app.handle(url: url)
        }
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
    @State private var selectedTab = AppTab.overview

    enum AppTab: Hashable {
        case overview
        case zones
        case workers
        case storage
        case zeroTrust
        case account
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeTab()
                .tabItem { Label("Overview", systemImage: "rectangle.grid.2x2") }
                .tag(AppTab.overview)

            ZonesTab()
                .tabItem { Label("Zones", systemImage: "globe") }
                .tag(AppTab.zones)

            WorkersTab()
                .tabItem { Label("Workers", systemImage: "chevron.left.forwardslash.chevron.right") }
                .tag(AppTab.workers)

            StorageTab()
                .tabItem { Label("Storage", systemImage: "externaldrive") }
                .tag(AppTab.storage)

            ZeroTrustTab()
                .tabItem { Label("Zero Trust", systemImage: "lock.shield") }
                .tag(AppTab.zeroTrust)

            AccountTab()
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
                .tag(AppTab.account)
        }
        .tint(.cfOrange)
        .onAppear {
            if app.openedZoneID != nil { selectedTab = .zones }
        }
        .onChange(of: app.openedZoneID) { _, id in
            if id != nil { selectedTab = .zones }
        }
    }
}
