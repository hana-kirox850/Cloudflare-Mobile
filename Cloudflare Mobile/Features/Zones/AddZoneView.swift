//
//  AddZoneView.swift
//  Cloudflare Mobile
//
//  Adds a domain to the account, points the registrar at Cloudflare, and checks activation.
//

import SwiftUI
import UIKit

struct AddZonePlan: Identifiable, Hashable {
    /// The rate plan id the subscription endpoint takes.
    let id: String
    let title: String
    let monthlyPrice: Int

    var priceLabel: String { "\(monthlyPrice) USD/month" }
}

enum AddZonePlans {
    static let all: [AddZonePlan] = [
        AddZonePlan(id: "free", title: "Free", monthlyPrice: 0),
        AddZonePlan(id: "pro", title: "Pro", monthlyPrice: 20),
        AddZonePlan(id: "business", title: "Business", monthlyPrice: 200)
    ]
}

enum AddZoneDomain {
    static func normalized(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func isValid(_ domain: String) -> Bool {
        domain.range(
            of: #"^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$"#,
            options: .regularExpression
        ) != nil
    }
}

private extension View {
    func addZoneCard() -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct AddZoneView: View {
    /// Called when the sheet closes after a zone was created, so the list can reload.
    var onFinished: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var domainText = ""
    @State private var accountID = ""
    @State private var planID = "free"
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var confirmsPaidPlan = false

    @State private var createdZone: CFZone?
    @State private var planNotice: String?
    @State private var copiedValue: String?

    private var domain: String { AddZoneDomain.normalized(domainText) }
    private var isDomainValid: Bool { AddZoneDomain.isValid(domain) }
    private var selectedPlan: AddZonePlan {
        AddZonePlans.all.first { $0.id == planID } ?? AddZonePlans.all[0]
    }
    private var selectedAccountName: String {
        app.accounts.first { $0.id == accountID }?.name ?? "Choose an account"
    }
    private var canCreate: Bool {
        isDomainValid && !accountID.isEmpty && !isWorking && createdZone == nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let zone = createdZone {
                        createdContent(zone)
                    } else {
                        formContent
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Add a zone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(createdZone == nil ? "Cancel" : "Done") { dismiss() }
                }
                if createdZone == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") { requestCreate() }
                            .fontWeight(.semibold)
                            .disabled(!canCreate)
                    }
                }
            }
            .confirmationDialog(
                "Add \(domain) on \(selectedPlan.title)?",
                isPresented: $confirmsPaidPlan,
                titleVisibility: .visible
            ) {
                Button("Add and subscribe · \(selectedPlan.priceLabel)") {
                    Task { await create() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This bills \(selectedAccountName) \(selectedPlan.priceLabel), monthly, starting now. Manage the subscription in the dashboard.")
            }
            .errorAlert($errorMessage)
        }
        .interactiveDismissDisabled(isWorking)
        .onAppear {
            if accountID.isEmpty { accountID = app.accountID ?? "" }
        }
        .onDisappear {
            if createdZone != nil { onFinished() }
        }
    }

    // MARK: - Form

    private var formContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Cloudflare becomes your authoritative DNS host. Nothing changes for your visitors until you switch the nameservers.")
                .font(.body)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Domain")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TextField("example.com", text: $domainText)
                        .font(.body.monospaced())
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    if !domain.isEmpty && !isDomainValid {
                        Text("Enter the bare domain, such as example.com.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(16)

                Divider().padding(.leading, 16)

                accountRow
                    .padding(16)
            }
            .addZoneCard()

            VStack(alignment: .leading, spacing: 0) {
                Text("Plan")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 8)

                ForEach(Array(AddZonePlans.all.enumerated()), id: \.element.id) { item in
                    planRow(item.element)
                    if item.offset < AddZonePlans.all.count - 1 {
                        Divider().padding(.leading, 20)
                    }
                }
                .padding(.bottom, 6)
            }
            .addZoneCard()

            Button {
                requestCreate()
            } label: {
                HStack(spacing: 8) {
                    if isWorking {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text("Add zone")
                            .fontWeight(.semibold)
                    }
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    canCreate || isWorking ? Color.cfOrange : Color.cfOrange.opacity(0.45),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .disabled(!canCreate)
        }
    }

    private var accountRow: some View {
        Menu {
            ForEach(app.accounts) { account in
                Button(account.name ?? account.id) {
                    accountID = account.id
                }
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Account")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(selectedAccountName)
                        .font(.body)
                        .foregroundStyle(.primary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .disabled(app.accounts.count < 2)
    }

    private func planRow(_ plan: AddZonePlan) -> some View {
        let isSelected = plan.id == planID
        return Button {
            planID = plan.id
        } label: {
            HStack(spacing: 6) {
                Text(plan.title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(plan.priceLabel)
                    .font(.body)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.cfOrange)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(
                isSelected ? Color.cfOrange.opacity(0.10) : Color.clear,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - After creation

    private func createdContent(_ zone: CFZone) -> some View {
        let status = statusLabel(zone)
        return VStack(alignment: .leading, spacing: 18) {
            Text("\(zone.name) is added. Point your registrar at the two nameservers below, then check activation.")
                .font(.body)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 12) {
                Text("Nameservers")
                    .font(.subheadline.weight(.semibold))

                let servers = zone.nameServers ?? []
                if servers.isEmpty {
                    Text("Cloudflare is still assigning nameservers. Check again in a moment.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(servers, id: \.self) { server in
                        HStack(spacing: 10) {
                            Text(server)
                                .font(.callout.monospaced())
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            Button {
                                copy(server)
                            } label: {
                                Image(systemName: copiedValue == server ? "checkmark" : "doc.on.doc")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(copiedValue == server ? Color.green : Color.cfOrange)
                                    .frame(width: 32, height: 32)
                                    .background(Color(.tertiarySystemFill), in: Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Text("Point your registrar at both, then check activation.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .addZoneCard()

            VStack(alignment: .leading, spacing: 12) {
                Button {
                    Task { await checkActivation() }
                } label: {
                    HStack(spacing: 8) {
                        if isWorking {
                            ProgressView()
                        } else {
                            Text("Check activation")
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .tint(.cfOrange)
                .controlSize(.large)
                .disabled(isWorking)

                HStack(spacing: 6) {
                    Text("Status")
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(status.text)
                        .fontWeight(.medium)
                        .foregroundStyle(status.color)
                }
                .font(.footnote)
                .frame(maxWidth: .infinity)
            }

            if let planNotice {
                Label(planNotice, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func statusLabel(_ zone: CFZone) -> (text: String, color: Color) {
        switch zone.status?.lowercased() {
        case "active"?:
            return ("Active", .green)
        case "pending"?:
            return ("Pending", Color.cfAmber)
        case let value?:
            return (value.capitalized, .secondary)
        case nil:
            return ("Unknown", .secondary)
        }
    }

    // MARK: - Actions

    private func requestCreate() {
        guard canCreate else { return }
        if selectedPlan.id == "free" {
            Task { await create() }
        } else {
            confirmsPaidPlan = true
        }
    }

    private func create() async {
        guard canCreate else { return }
        isWorking = true
        defer { isWorking = false }

        do {
            let zone: CFZone = try await CFClient.shared.post("zones", json: [
                "account": ["id": accountID],
                "name": domain,
                "type": "full"
            ])
            createdZone = zone

            if selectedPlan.id != "free" {
                do {
                    let _: CFEmpty = try await CFClient.shared.post("zones/\(zone.id)/subscription", json: [
                        "frequency": "monthly",
                        "rate_plan": ["id": selectedPlan.id]
                    ])
                } catch {
                    planNotice = "\(zone.name) was added on Free. \(selectedPlan.title) could not be set: \(error.localizedDescription)"
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func checkActivation() async {
        guard let zone = createdZone else { return }
        isWorking = true
        defer { isWorking = false }

        do {
            let _: CFEmpty = try await CFClient.shared.put("zones/\(zone.id)/activation_check", json: [:])
            let refreshed: CFZone = try await CFClient.shared.get("zones/\(zone.id)")
            createdZone = refreshed
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func copy(_ value: String) {
        UIPasteboard.general.string = value
        copiedValue = value
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if copiedValue == value {
                copiedValue = nil
            }
        }
    }
}
