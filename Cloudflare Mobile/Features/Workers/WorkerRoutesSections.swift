//
//  WorkerRoutesSections.swift
//  Cloudflare Mobile
//
//  A Worker's routes, grouped by zone, with create, edit and delete.
//  Routes that run other Workers are listed too, so the zone reads whole.
//

import SwiftUI

struct WorkerRouteGroup: Identifiable {
    let zone: CFZone
    var routes: [CFWorkerRoute]
    var failure: String?

    var id: String { zone.id }
}

struct WorkerRouteTarget: Identifiable {
    let id = UUID()
    var routeID: String?
    var zone: CFZone?
    var pattern: String
    var script: String?
}

struct WorkerRouteDeleteTarget: Identifiable {
    let zoneID: String
    let route: CFWorkerRoute

    var id: String { route.id }
}

struct WorkerRouteFetch: Sendable {
    let zoneID: String
    let routes: [CFWorkerRoute]
    let failure: String?
}

enum WorkerRouteValidation {
    /// A route must sit on the zone it is created in: example.com/* or *.example.com/api/*.
    static func problem(for pattern: String, zone: CFZone) -> String? {
        let trimmed = pattern.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            return "Enter a pattern such as \(zone.name)/*."
        }
        guard !trimmed.contains(where: { $0.isWhitespace }) else {
            return "A route pattern can't contain spaces."
        }

        let host = trimmed.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        var bare = host.lowercased()
        if bare.hasPrefix("*.") {
            bare.removeFirst(2)
        } else if bare.hasPrefix("*") {
            return "A wildcard must be followed by a dot, such as *.\(zone.name)/*."
        }

        let zoneName = zone.name.lowercased()
        guard bare == zoneName || bare.hasSuffix("." + zoneName) else {
            return "The pattern must be on \(zone.name), such as \(zone.name)/* or *.\(zone.name)/*."
        }
        return nil
    }
}

struct WorkerRoutesSections: View {
    let scriptName: String
    /// Bumped by the screen's pull to refresh, so the routes reload with it.
    let revision: Int

    @Environment(AppState.self) private var app

    @State private var groups: [WorkerRouteGroup] = []
    @State private var zones: [CFZone] = []
    @State private var scripts: [String] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var editorTarget: WorkerRouteTarget?
    @State private var pendingDelete: WorkerRouteDeleteTarget?
    @State private var errorMessage: String?

    private var accountID: String { app.accountID ?? "" }

    private var allRoutes: [CFWorkerRoute] {
        groups.flatMap(\.routes)
    }

    private var thisWorkerCount: Int {
        allRoutes.filter { $0.script == scriptName }.count
    }

    private var visibleGroups: [WorkerRouteGroup] {
        groups.filter { !$0.routes.isEmpty || $0.failure != nil }
    }

    var body: some View {
        Group {
            Section {
                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Reading routes…")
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
                } else if zones.isEmpty {
                    Text("This account has no zones, so there are no routes to manage.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if allRoutes.isEmpty {
                    Text("No routes yet. A route sends requests matching a pattern to a Worker.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Button {
                    editorTarget = WorkerRouteTarget(routeID: nil, zone: zones.first, pattern: "", script: scriptName)
                } label: {
                    Label("New route", systemImage: "plus.circle")
                }
                .disabled(isLoading || zones.isEmpty)
            } header: {
                Text("Routes")
            } footer: {
                if !isLoading && loadError == nil && !allRoutes.isEmpty {
                    Text("\(thisWorkerCount) run this Worker · \(allRoutes.count - thisWorkerCount) run other scripts.")
                }
            }

            ForEach(visibleGroups) { group in
                Section {
                    if let failure = group.failure {
                        Text(failure)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(group.routes) { route in
                        routeRow(route, in: group.zone)
                    }
                } header: {
                    Text(group.zone.name)
                }
            }
        }
        .task { await load() }
        .onChange(of: revision) { _, _ in
            Task { await load() }
        }
        .sheet(item: $editorTarget) { target in
            WorkerRouteEditorView(
                target: target,
                zones: zones,
                scripts: scripts,
                scriptName: scriptName
            ) {
                Task { await load() }
            }
        }
        .confirmationDialog(
            "Delete this route?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { target in
            Button("Delete route", role: .destructive) {
                Task { await delete(target) }
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { target in
            Text("\(target.route.pattern ?? "This route") stops matching straight away. This cannot be undone.")
        }
        .errorAlert($errorMessage)
    }

    // MARK: - Rows

    private func routeRow(_ route: CFWorkerRoute, in zone: CFZone) -> some View {
        let isThisWorker = route.script == scriptName
        return Button {
            editorTarget = WorkerRouteTarget(
                routeID: route.id,
                zone: zone,
                pattern: route.pattern ?? "",
                script: route.script
            )
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(route.pattern ?? "—")
                        .font(.subheadline.monospaced())
                        .foregroundStyle(isThisWorker ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(scriptLabel(route, isThisWorker: isThisWorker))
                        .font(.caption)
                        .foregroundStyle(isThisWorker ? Color.cfOrange : Color.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                pendingDelete = WorkerRouteDeleteTarget(zoneID: zone.id, route: route)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func scriptLabel(_ route: CFWorkerRoute, isThisWorker: Bool) -> String {
        if isThisWorker { return "This Worker" }
        if let script = route.script, !script.isEmpty { return "Runs \(script)" }
        return "No script"
    }

    // MARK: - Data

    private func load() async {
        do {
            let loadedZones: [CFZone] = try await CFClient.shared.list(
                "zones",
                query: [URLQueryItem(name: "account.id", value: accountID)],
                perPage: 50,
                maxPages: 10
            )
            let loadedScripts: [CFWorkerScript] = (try? await CFClient.shared.list(
                "accounts/\(accountID)/workers/scripts",
                perPage: 50,
                maxPages: 4
            )) ?? []

            zones = loadedZones.sorted { $0.name < $1.name }
            scripts = loadedScripts.map(\.id).sorted()

            let fetched = await Self.fetchRoutes(for: zones)
            groups = zones.map { zone in
                let result = fetched[zone.id]
                return WorkerRouteGroup(
                    zone: zone,
                    routes: result?.routes ?? [],
                    failure: result?.failure
                )
            }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    /// Reads each zone's routes, a few zones at a time, so large accounts don't trip rate limits.
    private static func fetchRoutes(for zones: [CFZone]) async -> [String: WorkerRouteFetch] {
        var results: [String: WorkerRouteFetch] = [:]
        let batchSize = 8
        var start = 0

        while start < zones.count {
            let batch = Array(zones[start..<min(start + batchSize, zones.count)])
            await withTaskGroup(of: WorkerRouteFetch.self) { group in
                for zone in batch {
                    group.addTask {
                        do {
                            let routes: [CFWorkerRoute] = try await CFClient.shared.list(
                                "zones/\(zone.id)/workers/routes",
                                perPage: 50,
                                maxPages: 4
                            )
                            return WorkerRouteFetch(zoneID: zone.id, routes: routes, failure: nil)
                        } catch {
                            return WorkerRouteFetch(
                                zoneID: zone.id,
                                routes: [],
                                failure: "Routes couldn't be read: \(error.localizedDescription)"
                            )
                        }
                    }
                }
                for await fetch in group {
                    results[fetch.zoneID] = fetch
                }
            }
            start += batchSize
        }
        return results
    }

    private func delete(_ target: WorkerRouteDeleteTarget) async {
        pendingDelete = nil
        do {
            let _: CFIdentifier = try await CFClient.shared.delete(
                "zones/\(target.zoneID)/workers/routes/\(target.route.id)"
            )
            for index in groups.indices where groups[index].zone.id == target.zoneID {
                groups[index].routes.removeAll { $0.id == target.route.id }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Editor

struct WorkerRouteEditorView: View {
    let target: WorkerRouteTarget
    let zones: [CFZone]
    let scripts: [String]
    let scriptName: String
    var onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var zoneID: String
    @State private var pattern: String
    @State private var script: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        target: WorkerRouteTarget,
        zones: [CFZone],
        scripts: [String],
        scriptName: String,
        onSaved: @escaping () -> Void
    ) {
        self.target = target
        self.zones = zones
        self.scripts = scripts
        self.scriptName = scriptName
        self.onSaved = onSaved
        _zoneID = State(initialValue: target.zone?.id ?? zones.first?.id ?? "")
        _pattern = State(initialValue: target.pattern)
        _script = State(initialValue: target.script ?? scriptName)
    }

    private var isEditing: Bool { target.routeID != nil }

    private var selectedZone: CFZone? {
        zones.first { $0.id == zoneID }
    }

    private var validationMessage: String? {
        guard let selectedZone else { return "Pick a zone for this route." }
        return WorkerRouteValidation.problem(for: pattern, zone: selectedZone)
    }

    private var scriptChoices: [String] {
        scripts.contains(scriptName) ? scripts : [scriptName] + scripts
    }

    private var canSave: Bool {
        guard !isSaving, validationMessage == nil else { return false }
        return isEditing || !script.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isEditing {
                        KeyValueRow(label: "Zone", value: target.zone?.name ?? "—")
                    } else {
                        Picker("Zone", selection: $zoneID) {
                            ForEach(zones) { zone in
                                Text(zone.name).tag(zone.id)
                            }
                        }
                    }
                    TextField("example.com/*", text: $pattern)
                        .font(.callout.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("Pattern")
                } footer: {
                    patternFooter
                }

                Section {
                    if isEditing {
                        KeyValueRow(label: "Runs", value: target.script ?? "No script")
                    } else {
                        Picker("Worker", selection: $script) {
                            ForEach(scriptChoices, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                    }
                } header: {
                    Text("Script")
                } footer: {
                    Text(isEditing
                         ? "Editing changes the pattern. To send matching requests to another Worker, create a new route for it."
                         : "Requests matching this pattern run the chosen Worker.")
                }
            }
            .navigationTitle(isEditing ? "Edit Route" : "New Route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save").fontWeight(.semibold)
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    @ViewBuilder
    private var patternFooter: some View {
        if let problem = validationMessage, !pattern.trimmingCharacters(in: .whitespaces).isEmpty {
            Text(problem)
                .foregroundStyle(.red)
        } else {
            Text("Wildcards work, for example \(selectedZone?.name ?? "example.com")/* or *.\(selectedZone?.name ?? "example.com")/api/*.")
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let trimmed = pattern.trimmingCharacters(in: .whitespaces)

        do {
            if let routeID = target.routeID {
                var body: [String: Any] = ["pattern": trimmed]
                if let existing = target.script {
                    body["script"] = existing
                }
                let _: CFWorkerRoute = try await CFClient.shared.put(
                    "zones/\(zoneID)/workers/routes/\(routeID)",
                    json: body
                )
            } else {
                let _: CFWorkerRoute = try await CFClient.shared.post(
                    "zones/\(zoneID)/workers/routes",
                    json: ["pattern": trimmed, "script": script]
                )
            }
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
