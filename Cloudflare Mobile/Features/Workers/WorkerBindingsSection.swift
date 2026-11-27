//
//  WorkerBindingsSection.swift
//  Cloudflare Mobile
//
//  Secrets, KV namespaces, D1 databases and the other bindings of a Worker.
//

import SwiftUI

struct WorkerBindingsService {
    let accountID: String
    let scriptName: String

    private var path: String {
        "accounts/\(accountID)/workers/scripts/\(scriptName)/bindings"
    }

    func list() async throws -> [CFWorkerBinding] {
        try await CFClient.shared.get(path)
    }

    func put(name: String, binding: [String: Any]) async throws {
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name
        let body = try CFJSON.object(binding)
        _ = try await CFClient.shared.raw(.put, "\(path)/\(encoded)", body: body, contentType: "application/json")
    }

    func delete(name: String) async throws {
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name
        _ = try await CFClient.shared.raw(.delete, "\(path)/\(encoded)")
    }
}

struct SecretEditorTarget: Identifiable {
    let id = UUID()
    var name: String
    var isNew: Bool
}

enum AttachMode: String, Identifiable {
    case kv
    case d1

    var id: String { rawValue }

    var title: String {
        self == .kv ? "Attach KV Namespace" : "Attach D1 Database"
    }
}

enum BindingSheetTarget: Identifiable {
    case secret(SecretEditorTarget)
    case attach(AttachMode)

    var id: String {
        switch self {
        case let .secret(target): return "secret-" + target.id.uuidString
        case let .attach(mode): return "attach-" + mode.id
        }
    }
}

struct WorkerBindingsSection: View {
    let scriptName: String
    /// Bumped by the screen's pull to refresh, so the bindings reload with it.
    let revision: Int

    @Environment(AppState.self) private var app

    @State private var bindings: [CFWorkerBinding] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var errorMessage: String?
    @State private var sheetTarget: BindingSheetTarget?
    @State private var pendingDetach: CFWorkerBinding?

    private var accountID: String { app.accountID ?? "" }
    private var service: WorkerBindingsService {
        WorkerBindingsService(accountID: accountID, scriptName: scriptName)
    }

    private var ordered: [CFWorkerBinding] {
        bindings.sorted { left, right in
            if left.isSecret != right.isSecret { return left.isSecret }
            return (left.name ?? "") < (right.name ?? "")
        }
    }

    var body: some View {
        Group {
            if isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Reading bindings…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if let loadError {
                VStack(alignment: .leading, spacing: 6) {
                    Text(loadError)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Try again") {
                        Task { await load() }
                    }
                    .font(.footnote.weight(.semibold))
                }
            } else {
                if bindings.isEmpty {
                    Text("No bindings on this script yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(ordered) { binding in
                        bindingRow(binding)
                    }
                }

                Button {
                    sheetTarget = .secret(SecretEditorTarget(name: "", isNew: true))
                } label: {
                    Label("Create secret", systemImage: "key")
                }

                Button {
                    sheetTarget = .attach(.kv)
                } label: {
                    Label("Attach KV namespace", systemImage: "key.horizontal")
                }

                Button {
                    sheetTarget = .attach(.d1)
                } label: {
                    Label("Attach D1 database", systemImage: "cylinder.split.1x2")
                }
            }
        }
        .task { await load() }
        .onChange(of: revision) { _, _ in
            Task { await load() }
        }
        .sheet(item: $sheetTarget) { target in
            switch target {
            case let .secret(secret):
                WorkerSecretEditorView(scriptName: scriptName, target: secret) {
                    Task { await load() }
                }
            case let .attach(mode):
                WorkerBindingAttachView(mode: mode, scriptName: scriptName) {
                    Task { await load() }
                }
            }
        }
        .confirmationDialog(
            detachTitle,
            isPresented: Binding(get: { pendingDetach != nil }, set: { if !$0 { pendingDetach = nil } }),
            presenting: pendingDetach
        ) { binding in
            Button(binding.isSecret ? "Delete secret" : "Detach", role: .destructive) {
                Task { await detach(binding) }
            }
            Button("Cancel", role: .cancel) { pendingDetach = nil }
        } message: { binding in
            Text(binding.isSecret
                 ? "\(binding.name ?? "This secret") is removed from the script. Workers reading it will fail until it is set again."
                 : "\(binding.name ?? "This binding") stops being available to the script.")
        }
        .errorAlert($errorMessage)
    }

    private var detachTitle: String {
        guard let pendingDetach else { return "Remove binding?" }
        return pendingDetach.isSecret
            ? "Delete \(pendingDetach.name ?? "secret")?"
            : "Detach \(pendingDetach.name ?? "binding")?"
    }

    private func bindingRow(_ binding: CFWorkerBinding) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(binding.name ?? "unnamed")
                        .font(.subheadline.monospaced())
                    Text(binding.typeLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.cfOrange.opacity(0.12), in: Capsule())
                }
                Text(binding.valueSummary)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if binding.isSecret || binding.isDetachable {
                Menu {
                    if binding.isSecret {
                        Button {
                            sheetTarget = .secret(SecretEditorTarget(name: binding.name ?? "", isNew: false))
                        } label: {
                            Label("Replace value", systemImage: "arrow.triangle.2.circlepath")
                        }
                        Button(role: .destructive) {
                            pendingDetach = binding
                        } label: {
                            Label("Delete secret", systemImage: "trash")
                        }
                    } else {
                        Button(role: .destructive) {
                            pendingDetach = binding
                        } label: {
                            Label("Detach", systemImage: "minus.circle")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 24)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        do {
            bindings = try await service.list()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func detach(_ binding: CFWorkerBinding) async {
        pendingDetach = nil
        guard let name = binding.name else { return }
        do {
            try await service.delete(name: name)
            bindings.removeAll { $0.id == binding.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Secret editor

struct WorkerSecretEditorView: View {
    let scriptName: String
    let target: SecretEditorTarget
    var onSaved: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var value = ""
    @State private var showsValue = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(scriptName: String, target: SecretEditorTarget, onSaved: @escaping () -> Void) {
        self.scriptName = scriptName
        self.target = target
        self.onSaved = onSaved
        _name = State(initialValue: target.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("SECRET_NAME", text: $name)
                        .font(.callout.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .disabled(!target.isNew)

                    HStack {
                        Group {
                            if showsValue {
                                TextField("Secret value", text: $value)
                            } else {
                                SecureField("Secret value", text: $value)
                            }
                        }
                        .font(.callout.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        Button {
                            showsValue.toggle()
                        } label: {
                            Image(systemName: showsValue ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text(target.isNew ? "New secret" : "Replace value")
                } footer: {
                    Text("The value is sent to Cloudflare and never read back — not by this app, not by the dashboard. Names use letters, digits and underscores.")
                }
            }
            .navigationTitle(target.isNew ? "Create Secret" : "Replace Secret")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Save").fontWeight(.semibold) }
                    }
                    .disabled(!canSave)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private var canSave: Bool {
        !isSaving && WorkerBindingNames.isValid(name) && !value.isEmpty
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let service = WorkerBindingsService(accountID: app.accountID ?? "", scriptName: scriptName)
        let payload: [String: Any] = [
            "type": "secret_text",
            "name": name,
            "text": value
        ]
        do {
            try await service.put(name: name, binding: payload)
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Attach a KV namespace or D1 database

struct AttachResource: Identifiable, Hashable {
    let id: String
    let title: String
}

struct WorkerBindingAttachView: View {
    let mode: AttachMode
    let scriptName: String
    var onSaved: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var resources: [AttachResource] = []
    @State private var selectedID = ""
    @State private var bindingName = ""
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Loading \(mode == .kv ? "namespaces" : "databases")…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else if let loadError {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(loadError)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Try again") { Task { await load() } }
                            .font(.footnote.weight(.semibold))
                    }
                } else if resources.isEmpty {
                    Text("This account has no \(mode == .kv ? "KV namespaces" : "D1 databases") yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Section {
                        Picker("Resource", selection: $selectedID) {
                            ForEach(resources) { resource in
                                Text(resource.title).tag(resource.id)
                            }
                        }
                        TextField("BINDING_NAME", text: $bindingName)
                            .font(.callout.monospaced())
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                    } footer: {
                        Text("The script reads this resource as \(bindingName.isEmpty ? "BINDING_NAME" : bindingName). Letters, digits and underscores only.")
                    }
                }
            }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Attach").fontWeight(.semibold) }
                    }
                    .disabled(!canSave)
                }
            }
            .task { await load() }
            .onChange(of: selectedID) { _, newValue in
                if let match = resources.first(where: { $0.id == newValue }) {
                    bindingName = WorkerBindingNames.suggested(for: match.title)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private var canSave: Bool {
        !isSaving && !selectedID.isEmpty && WorkerBindingNames.isValid(bindingName)
    }

    private func load() async {
        let accountID = app.accountID ?? ""
        do {
            if mode == .kv {
                let items: [CFKVNamespace] = try await CFClient.shared.list(
                    "accounts/\(accountID)/storage/kv/namespaces",
                    perPage: 50,
                    maxPages: 4
                )
                resources = items.map { AttachResource(id: $0.id, title: $0.title ?? $0.id) }
            } else {
                let items: [CFD1Database] = try await CFClient.shared.list(
                    "accounts/\(accountID)/d1/database",
                    perPage: 50,
                    maxPages: 4
                )
                resources = items.map { AttachResource(id: $0.uuid, title: $0.name) }
            }
            if selectedID.isEmpty, let first = resources.first {
                selectedID = first.id
                bindingName = WorkerBindingNames.suggested(for: first.title)
            }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }

        let payload: [String: Any]
        if mode == .kv {
            payload = [
                "type": "kv_namespace",
                "name": bindingName,
                "namespace_id": selectedID
            ]
        } else {
            payload = [
                "type": "d1",
                "name": bindingName,
                "id": selectedID
            ]
        }

        let service = WorkerBindingsService(accountID: app.accountID ?? "", scriptName: scriptName)
        do {
            try await service.put(name: bindingName, binding: payload)
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
