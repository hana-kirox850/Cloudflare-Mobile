//
//  AppState.swift
//  Cloudflare Mobile
//
//  Session state: the saved token, the accounts it can reach, and the active account.
//

import Foundation
import Observation

@MainActor
@Observable
final class AppState {
    enum Phase: Equatable {
        case starting
        case needsToken
        case ready
    }

    var phase: Phase = .starting
    var accounts: [CFAccount] = []
    var selectedAccountID: String?
    var tokenStatus: CFTokenStatus?
    var startupError: String?
    /// A zone the app was asked to open from a widget or link. The Zones tab consumes it.
    var openedZoneID: String?

    private let selectionKey = "cfm.selectedAccountID"

    var selectedAccount: CFAccount? {
        if let selectedAccountID, let match = accounts.first(where: { $0.id == selectedAccountID }) {
            return match
        }
        return accounts.first
    }

    var accountID: String? { selectedAccount?.id }
    var accountName: String { selectedAccount?.name ?? "No account" }

    // MARK: - Lifecycle

    func start() async {
        guard let token = TokenStore.read() else {
            phase = .needsToken
            return
        }
        await CFClient.shared.setToken(token)
        await reload()
    }

    func reload() async {
        do {
            tokenStatus = try await CFClient.shared.get("user/tokens/verify")
        } catch {
            tokenStatus = nil
            startupError = error.localizedDescription
        }

        var loaded: [CFAccount] = []
        if let accountsResult: [CFAccount] = try? await CFClient.shared.list("accounts", perPage: 50, maxPages: 3) {
            loaded = accountsResult
        }
        if loaded.isEmpty,
           let memberships: [CFMembership] = try? await CFClient.shared.list("memberships", perPage: 50, maxPages: 3) {
            loaded = memberships.compactMap(\.account)
        }

        accounts = loaded
        restoreSelection()
        phase = .ready
    }

    func signIn(with token: String) async throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        await CFClient.shared.setToken(trimmed)
        do {
            let status: CFTokenStatus = try await CFClient.shared.get("user/tokens/verify")
            guard TokenStore.save(trimmed) else {
                throw CFError.transport("The token could not be saved on this device.")
            }
            tokenStatus = status
            startupError = nil
            await reload()
        } catch {
            await CFClient.shared.setToken(nil)
            throw error
        }
    }

    func signOut() {
        TokenStore.clear()
        Task { await CFClient.shared.setToken(nil) }
        accounts = []
        tokenStatus = nil
        startupError = nil
        phase = .needsToken
    }

    func selectAccount(_ account: CFAccount) {
        selectedAccountID = account.id
        UserDefaults.standard.set(account.id, forKey: selectionKey)
    }

    /// Handles cloudflaremobile://zone/<id>, the link each widget row opens.
    func handle(url: URL) {
        guard url.scheme == "cloudflaremobile", url.host == "zone" else { return }
        let id = url.pathComponents.dropFirst().first ?? ""
        guard !id.isEmpty else { return }
        openedZoneID = id
    }

    func refreshTokenStatus() async {
        tokenStatus = try? await CFClient.shared.get("user/tokens/verify")
    }

    // MARK: - Helpers

    private func restoreSelection() {
        if let saved = UserDefaults.standard.string(forKey: selectionKey),
           accounts.contains(where: { $0.id == saved }) {
            selectedAccountID = saved
        } else {
            selectedAccountID = accounts.first?.id
        }
    }
}
