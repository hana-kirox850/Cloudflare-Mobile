//
//  WorkerTailView.swift
//  Cloudflare Mobile
//
//  Live Worker logs over the tail WebSocket while this screen is open.
//

import SwiftUI

struct TailEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let outcome: String
    let headline: String
    let details: [String]
}

struct CFTailSession: Decodable {
    let id: String?
    let url: String?
    let expiresAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case url
        case expiresAt = "expires_at"
    }
}

@MainActor
@Observable
final class TailController {
    var entries: [TailEntry] = []
    var isRunning = false
    var errorMessage: String?

    private var socket: URLSessionWebSocketTask?
    private var listener: Task<Void, Never>?

    func start(accountID: String, scriptName: String, outcome: String? = nil) async {
        guard !isRunning else { return }
        isRunning = true
        entries.removeAll()
        errorMessage = nil

        do {
            var filters: [[String: String]] = []
            if let outcome, !outcome.isEmpty {
                filters.append(["outcome": outcome])
            }
            let session: CFTailSession = try await CFClient.shared.post(
                "accounts/\(accountID)/workers/scripts/\(scriptName)/tail",
                json: ["filters": filters]
            )
            guard let urlString = session.url, let url = URL(string: urlString) else {
                throw CFError.decoding("The tail session returned no WebSocket URL.")
            }
            var request = URLRequest(url: url)
            if let token = TokenStore.read() {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            let socket = URLSession.shared.webSocketTask(with: request)
            self.socket = socket
            socket.resume()
            listen()
        } catch {
            errorMessage = error.localizedDescription
            isRunning = false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        isRunning = false
    }

    private func listen() {
        listener = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                do {
                    guard let socket = await self.socket else { return }
                    let message = try await socket.receive()
                    let text: String?
                    switch message {
                    case let .string(value): text = value
                    case let .data(value): text = String(data: value, encoding: .utf8)
                    @unknown default: text = nil
                    }
                    if let text {
                        await MainActor.run { self.ingest(text) }
                    }
                } catch {
                    await MainActor.run {
                        if self.isRunning {
                            self.errorMessage = error.localizedDescription
                        }
                        self.isRunning = false
                    }
                    return
                }
            }
        }
    }

    private func ingest(_ text: String) {
        for line in text.split(whereSeparator: \.isNewline) {
            guard !line.isEmpty, let data = line.data(using: .utf8) else { continue }
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            entries.insert(makeEntry(from: object), at: 0)
        }
        if entries.count > 200 { entries = Array(entries.prefix(200)) }
    }

    private func makeEntry(from object: [String: Any]) -> TailEntry {
        let outcome = (object["outcome"] as? String) ?? "ok"
        var details: [String] = []

        if let event = object["event"] as? [String: Any],
           let request = event["request"] as? [String: Any] {
            let method = (request["method"] as? String) ?? "GET"
            let url = (request["url"] as? String) ?? ""
            details.append("\(method) \(url)")
        }
        if let logs = object["logs"] as? [[String: Any]] {
            for log in logs {
                let level = (log["level"] as? String) ?? "log"
                let message = (log["message"] as? AnyHashable).map { "\($0)" } ?? ""
                details.append("[\(level)] \(message)")
            }
        }
        if let exceptions = object["exceptions"] as? [[String: Any]] {
            for exception in exceptions {
                let name = (exception["name"] as? String) ?? "Exception"
                let message = (exception["message"] as? String) ?? ""
                details.append("\(name): \(message)")
            }
        }

        return TailEntry(
            timestamp: Date(),
            outcome: outcome,
            headline: details.first ?? "request",
            details: Array(details.dropFirst())
        )
    }
}

struct WorkerTailView: View {
    let scriptName: String

    @Environment(AppState.self) private var app
    @State private var controller = TailController()
    @State private var outcome = "all"

    var body: some View {
        VStack(spacing: 0) {
            if let message = controller.errorMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.08))
            }

            if controller.entries.isEmpty {
                EmptyStateView(
                    title: controller.isRunning ? "Waiting for requests…" : "Tail stopped",
                    message: controller.isRunning
                        ? "Live invocations stream in while this screen is open."
                        : "Tap Start to attach to the script's live logs.",
                    systemImage: "text.alignleft"
                )
            } else {
                List(controller.entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(entry.outcome.lowercased() == "ok" ? Color.green : Color.red)
                                .frame(width: 7, height: 7)
                            Text(entry.outcome)
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text(entry.headline)
                            .font(.caption.monospaced())
                            .lineLimit(2)
                        ForEach(Array(entry.details.enumerated()), id: \.offset) { item in
                            Text(item.element)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Tail · \(scriptName)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    ForEach(Self.outcomes, id: \.self) { value in
                        Button {
                            selectOutcome(value)
                        } label: {
                            if value == outcome {
                                Label(Self.title(for: value), systemImage: "checkmark")
                            } else {
                                Text(Self.title(for: value))
                            }
                        }
                    }
                } label: {
                    Text(Self.title(for: outcome))
                        .font(.footnote.weight(.medium))
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if controller.isRunning {
                        controller.stop()
                    } else {
                        start()
                    }
                } label: {
                    Text(controller.isRunning ? "Stop" : "Start")
                        .fontWeight(.semibold)
                }
            }
        }
        .onDisappear { controller.stop() }
    }

    private static let outcomes = ["all", "ok", "exception", "exceededCpu", "exceededMemory"]

    private static func title(for value: String) -> String {
        switch value {
        case "all": return "All outcomes"
        case "ok": return "OK"
        case "exception": return "Exceptions"
        case "exceededCpu": return "CPU limit"
        case "exceededMemory": return "Memory limit"
        default: return value
        }
    }

    private func start() {
        Task {
            await controller.start(
                accountID: app.accountID ?? "",
                scriptName: scriptName,
                outcome: outcome == "all" ? nil : outcome
            )
        }
    }

    private func selectOutcome(_ value: String) {
        outcome = value
        if controller.isRunning {
            controller.stop()
            start()
        }
    }
}
