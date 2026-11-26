//
//  R2BucketView.swift
//  Cloudflare Mobile
//
//  Object browser for one R2 bucket, over the S3-compatible API.
//

import SwiftUI
import UIKit

struct R2BucketView: View {
    let bucket: CFR2Bucket

    @Environment(AppState.self) private var app

    @State private var credentials: R2Credentials?
    @State private var objects: [R2Object] = []
    @State private var prefixes: [String] = []
    @State private var prefix = ""
    @State private var searchText = ""
    @State private var nextToken: String?
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var loadError: String?

    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var showsCredentials = false
    @State private var isImporting = false
    @State private var isUploading = false

    @State private var downloadKey: String?
    @State private var downloadProgress: Double = 0
    @State private var downloadTask: Task<Void, Never>?
    @State private var shareItem: R2ShareItem?

    @State private var deleteTarget: R2DeleteTarget?
    @State private var isDeletingPrefix = false
    @State private var deleteProgress = ""

    private var accountID: String { app.accountID ?? "" }
    private var storageClass: String {
        (bucket.storageClass ?? "Standard").capitalized
    }
    private var totalBytes: Double {
        objects.reduce(0) { $0 + Double($1.size) }
    }

    var body: some View {
        List {
            if credentials == nil {
                Section {
                    credentialsCard
                }
            } else {
                Section {
                    summaryCard
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                Section {
                    if !prefix.isEmpty {
                        parentRow
                    }

                    ForEach(prefixes, id: \.self) { folder in
                        folderRow(folder)
                    }

                    ForEach(objects) { object in
                        objectRow(object)
                    }

                    if nextToken != nil {
                        loadMoreRow
                    }

                    if isEmptyListing {
                        emptyRow
                    }

                    if let loadError {
                        errorRow(loadError)
                    }

                    if let statusMessage {
                        Label(statusMessage, systemImage: "checkmark.circle")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }

                    if isDeletingPrefix {
                        Label(deleteProgress, systemImage: "trash")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(prefix.isEmpty ? "Bucket root" : prefix)
                        .lineLimit(1)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(bucket.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search prefix")
        .onSubmit(of: .search) {
            prefix = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            Task { await reload() }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        Task { await reload() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    Button {
                        showsCredentials = true
                    } label: {
                        Label(credentials == nil ? "Add R2 access keys" : "R2 access keys", systemImage: "key")
                    }
                    Divider()
                    Button(role: .destructive) {
                        deleteTarget = .prefix(prefix)
                    } label: {
                        Label(
                            prefix.isEmpty ? "Delete everything in this bucket" : "Delete \"\(prefix)\"",
                            systemImage: "trash"
                        )
                    }
                    .disabled(credentials == nil)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            uploadBar
        }
        .task {
            credentials = R2KeyStore.read(accountID: accountID)
            await reload()
        }
        .onChange(of: credentials) { _, _ in
            Task { await reload() }
        }
        .sheet(isPresented: $showsCredentials) {
            R2CredentialsView(accountID: accountID, hasSavedKeys: credentials != nil) { _ in
                credentials = R2KeyStore.read(accountID: accountID)
            }
        }
        .sheet(item: $shareItem) { item in
            ActivityView(url: item.url)
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case let .success(urls):
                if let url = urls.first { Task { await upload(from: url) } }
            case let .failure(error):
                errorMessage = error.localizedDescription
            }
        }
        .confirmationDialog(
            deleteTitle,
            isPresented: Binding(
                get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } }
            ),
            presenting: deleteTarget
        ) { target in
            Button(target.confirmLabel, role: .destructive) {
                Task { await performDelete(target) }
            }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        } message: { target in
            Text(target.message)
        }
        .errorAlert($errorMessage)
    }

    // MARK: - Cards

    private var summaryCard: some View {
        HStack(spacing: 0) {
            summaryStat("Objects", value: "\(objects.count.formatted())\(nextToken != nil ? "+" : "")")
            Divider().frame(height: 34)
            summaryStat("Size", value: CFFormat.bytes(totalBytes))
            Divider().frame(height: 34)
            summaryStat("Class", value: storageClass)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 4)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func summaryStat(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
    }

    private var credentialsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("R2 access keys needed", systemImage: "key")
                .font(.subheadline.weight(.semibold))
            Text("Objects are read and written through the S3 API, which needs its own access keys. In the Cloudflare dashboard open R2 → Manage R2 API Tokens, create a token with object read and write for this bucket, then paste the Access Key ID and Secret Access Key here. They are kept in the iOS Keychain.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("Add keys") {
                    showsCredentials = true
                }
                .buttonStyle(.borderedProminent)
                .tint(.cfOrange)

                if let url = DashboardLink.account(accountID, path: "/r2/api-tokens") {
                    Link("Create in dashboard", destination: url)
                        .font(.footnote)
                }
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }

    private var uploadBar: some View {
        Button {
            isImporting = true
        } label: {
            HStack(spacing: 8) {
                if isUploading {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: "square.and.arrow.up")
                    Text("Upload file")
                        .fontWeight(.semibold)
                }
            }
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                (credentials == nil ? Color(.systemGray3) : Color.cfOrange),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .disabled(credentials == nil || isUploading)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.bar)
    }

    // MARK: - Rows

    private var parentRow: some View {
        Button {
            navigate(to: parentPrefix)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 34)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text(parentPrefix.isEmpty ? "Bucket root" : parentLabel)
                    .font(.body)
                    .foregroundStyle(.primary)
                Spacer()
            }
        }
        .buttonStyle(.plain)
    }

    private func folderRow(_ folder: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "folder")
                .font(.system(size: 16))
                .foregroundStyle(Color.cfOrange)
                .frame(width: 34, height: 34)
                .background(Color.cfOrange.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            Button {
                navigate(to: folder)
            } label: {
                Text(folderLabel(folder))
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    navigate(to: folder)
                } label: {
                    Label("Open", systemImage: "folder")
                }
                Button(role: .destructive) {
                    deleteTarget = .prefix(folder)
                } label: {
                    Label("Delete prefix", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
        }
        .swipeActions {
            Button(role: .destructive) {
                deleteTarget = .prefix(folder)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func objectRow(_ object: R2Object) -> some View {
        let isDownloading = downloadKey == object.key
        return HStack(spacing: 12) {
            Image(systemName: "doc")
                .font(.system(size: 16))
                .foregroundStyle(isDownloading ? Color.cfOrange : Color.secondary)
                .frame(width: 34, height: 34)
                .background(
                    (isDownloading ? Color.cfOrange.opacity(0.14) : Color(.tertiarySystemFill)),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(object.displayName)
                    .font(.body)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text("\(CFFormat.bytes(Double(object.size))) · \(object.lastModified.map { CFDate.relative($0) } ?? "—")")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if isDownloading {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(.systemGray5))
                            Capsule()
                                .fill(Color.cfOrange)
                                .frame(width: max(2, proxy.size.width * downloadProgress))
                        }
                    }
                    .frame(height: 4)
                    .padding(.top, 5)
                }
            }

            Spacer(minLength: 4)

            if isDownloading {
                Button("Cancel") {
                    downloadTask?.cancel()
                }
                .font(.footnote.weight(.medium))
                .buttonStyle(.borderless)
                .foregroundStyle(Color.cfOrange)
            } else {
                Menu {
                    Button {
                        Task { await download(object) }
                    } label: {
                        Label("Download & share", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        UIPasteboard.general.string = object.key
                        statusMessage = "Key copied."
                    } label: {
                        Label("Copy key", systemImage: "doc.on.doc")
                    }
                    Divider()
                    Button(role: .destructive) {
                        deleteTarget = .object(object)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.borderless)
            }
        }
        .listRowBackground(isDownloading ? Color.cfOrange.opacity(0.10) : Color(.secondarySystemGroupedBackground))
        .swipeActions {
            Button(role: .destructive) {
                deleteTarget = .object(object)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private var loadMoreRow: some View {
        Button {
            Task { await loadMore() }
        } label: {
            HStack {
                if isLoadingMore {
                    ProgressView()
                    Text("Loading more…")
                } else {
                    Image(systemName: "arrow.down.circle")
                    Text("Load more objects")
                }
            }
            .font(.subheadline)
            .foregroundStyle(Color.cfOrange)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .buttonStyle(.plain)
        .disabled(isLoadingMore)
    }

    private var emptyRow: some View {
        VStack(spacing: 6) {
            if isLoading {
                ProgressView()
                    .padding(.bottom, 4)
                Text("Listing objects…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "doc")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("Nothing under this prefix")
                    .font(.subheadline.weight(.medium))
                Text("Upload a file or try a different prefix.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }

    private func errorRow(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Could not list this prefix", systemImage: "exclamationmark.triangle")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.orange)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Try again") {
                    Task { await reload() }
                }
                .font(.footnote.weight(.semibold))
                Button("Edit keys") {
                    showsCredentials = true
                }
                .font(.footnote)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Derived

    private var isEmptyListing: Bool {
        objects.isEmpty && prefixes.isEmpty && !isLoading && loadError == nil
    }

    private var parentPrefix: String {
        guard !prefix.isEmpty else { return "" }
        var trimmed = prefix
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let index = trimmed.lastIndex(of: "/") else { return "" }
        return String(trimmed[...index])
    }

    private var parentLabel: String {
        let parent = parentPrefix
        return parent.isEmpty ? "Bucket root" : parent
    }

    private func folderLabel(_ folder: String) -> String {
        var trimmed = folder
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        return trimmed.split(separator: "/").last.map(String.init) ?? folder
    }

    private var deleteTitle: String {
        guard let deleteTarget else { return "Delete?" }
        switch deleteTarget {
        case let .object(object):
            return "Delete \(object.displayName)?"
        case let .prefix(value):
            return value.isEmpty ? "Delete every object?" : "Delete \(value)?"
        }
    }

    // MARK: - Actions

    private func navigate(to value: String) {
        prefix = value
        searchText = value
        objects = []
        prefixes = []
        nextToken = nil
        Task { await reload() }
    }

    private func reload() async {
        guard let credentials else {
            isLoading = false
            return
        }
        isLoading = true
        loadError = nil
        statusMessage = nil
        do {
            let client = R2Client(accountID: accountID, credentials: credentials)
            let page = try await client.list(bucket: bucket.name, prefix: prefix)
            objects = page.objects
            prefixes = page.prefixes
            nextToken = page.isTruncated ? page.nextToken : nil
        } catch {
            loadError = error.localizedDescription
            objects = []
            prefixes = []
            nextToken = nil
        }
        isLoading = false
    }

    private func loadMore() async {
        guard let credentials, let token = nextToken else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let client = R2Client(accountID: accountID, credentials: credentials)
            let page = try await client.list(
                bucket: bucket.name,
                prefix: prefix,
                continuationToken: token
            )
            objects.append(contentsOf: page.objects)
            nextToken = page.isTruncated ? page.nextToken : nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func download(_ object: R2Object) async {
        guard let credentials else { return }
        downloadKey = object.key
        downloadProgress = 0

        let client = R2Client(accountID: accountID, credentials: credentials)
        let filename = object.displayName.isEmpty ? "object" : object.displayName
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(filename)

        let task = Task {
            do {
                try await client.download(bucket: bucket.name, key: object.key, to: destination) { value in
                    Task { @MainActor in
                        downloadProgress = value
                    }
                }
                downloadKey = nil
                downloadProgress = 0
                shareItem = R2ShareItem(url: destination)
            } catch is CancellationError {
                downloadKey = nil
                downloadProgress = 0
                statusMessage = "Download cancelled."
            } catch {
                downloadKey = nil
                downloadProgress = 0
                if (error as NSError).code != NSURLErrorCancelled {
                    errorMessage = error.localizedDescription
                } else {
                    statusMessage = "Download cancelled."
                }
            }
        }
        downloadTask = task
        await task.value
    }

    private func upload(from url: URL) async {
        guard let credentials else { return }
        isUploading = true
        defer { isUploading = false }

        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try Data(contentsOf: url)
            let key = prefix + url.lastPathComponent
            let client = R2Client(accountID: accountID, credentials: credentials)
            try await client.upload(
                bucket: bucket.name,
                key: key,
                data: data,
                contentType: Self.contentType(for: url.pathExtension)
            )
            statusMessage = "Uploaded \(url.lastPathComponent) · \(CFFormat.bytes(Double(data.count)))"
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func performDelete(_ target: R2DeleteTarget) async {
        deleteTarget = nil
        guard let credentials else { return }
        let client = R2Client(accountID: accountID, credentials: credentials)

        switch target {
        case let .object(object):
            do {
                try await client.delete(bucket: bucket.name, key: object.key)
                objects.removeAll { $0.key == object.key }
                statusMessage = "Deleted \(object.displayName)."
            } catch {
                errorMessage = error.localizedDescription
            }

        case let .prefix(value):
            isDeletingPrefix = true
            deleteProgress = "Preparing…"
            defer { isDeletingPrefix = false }
            do {
                let deleted = try await client.deletePrefix(bucket: bucket.name, prefix: value) { done, total in
                    Task { @MainActor in
                        deleteProgress = "Deleting \(done) of \(total)…"
                    }
                }
                statusMessage = "Deleted \(deleted) object\(deleted == 1 ? "" : "s")."
                if prefix.hasPrefix(value) { navigate(to: parentPrefix) }
                else { await reload() }
            } catch is CancellationError {
                statusMessage = "Deletion cancelled."
            } catch {
                errorMessage = error.localizedDescription
            }
            deleteProgress = ""
        }
    }

    private static func contentType(for pathExtension: String) -> String {
        switch pathExtension.lowercased() {
        case "html", "htm": return "text/html"
        case "css": return "text/css"
        case "js", "mjs": return "application/javascript"
        case "json": return "application/json"
        case "txt", "md": return "text/plain"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "pdf": return "application/pdf"
        case "mp4": return "video/mp4"
        case "mp3": return "audio/mpeg"
        case "zip": return "application/zip"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - Delete target

enum R2DeleteTarget: Identifiable {
    case object(R2Object)
    case prefix(String)

    var id: String {
        switch self {
        case let .object(object): return "object-" + object.key
        case let .prefix(value): return "prefix-" + value
        }
    }

    var confirmLabel: String {
        switch self {
        case let .object(object): return "Delete \(object.displayName)"
        case .prefix: return "Delete everything under this prefix"
        }
    }

    var message: String {
        switch self {
        case let .object(object):
            return "\(object.key) is removed from the bucket permanently."
        case let .prefix(value):
            let scope = value.isEmpty ? "the whole bucket" : "everything under \(value)"
            return "Every object in \(scope) is deleted one at a time. This cannot be undone."
        }
    }
}

// MARK: - Sharing

struct R2ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ActivityView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Keys

struct R2CredentialsView: View {
    let accountID: String
    let hasSavedKeys: Bool
    var onSave: (R2Credentials) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var accessKeyID = ""
    @State private var secretAccessKey = ""
    @State private var showsSecret = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Access Key ID", text: $accessKeyID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.callout.monospaced())
                    HStack {
                        Group {
                            if showsSecret {
                                TextField("Secret Access Key", text: $secretAccessKey)
                            } else {
                                SecureField("Secret Access Key", text: $secretAccessKey)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.callout.monospaced())

                        Button {
                            showsSecret.toggle()
                        } label: {
                            Image(systemName: showsSecret ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("R2 access keys")
                } footer: {
                    Text("Create a token in the dashboard under R2 → Manage R2 API Tokens with object read and write for this bucket. The keys stay in the iOS Keychain on this device.")
                }

                Section {
                    if let url = DashboardLink.account(accountID, path: "/r2/api-tokens") {
                        Link("Open R2 API tokens", destination: url)
                    }
                    if hasSavedKeys {
                        Button("Remove saved keys", role: .destructive) {
                            R2KeyStore.clear(accountID: accountID)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("R2 Access Keys")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(accessKeyID.trimmingCharacters(in: .whitespaces).isEmpty
                            || secretAccessKey.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private func save() {
        let credentials = R2Credentials(
            accessKeyID: accessKeyID.trimmingCharacters(in: .whitespacesAndNewlines),
            secretAccessKey: secretAccessKey.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        guard credentials.isComplete else {
            errorMessage = "Both the access key ID and the secret access key are required."
            return
        }
        guard R2KeyStore.save(credentials, accountID: accountID) else {
            errorMessage = "The keys could not be saved on this device."
            return
        }
        onSave(credentials)
        dismiss()
    }
}
