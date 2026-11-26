//
//  Components.swift
//  Cloudflare Mobile
//
//  Shared visual language for every screen.
//

import SwiftUI

extension Color {
    static let cfOrange = Color(red: 0.949, green: 0.392, blue: 0.129)
    static let cfAmber = Color(red: 0.980, green: 0.678, blue: 0.196)
}

// MARK: - Containers

struct SectionCard<Content: View>: View {
    var title: String?
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var caption: String?
    var tint: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let caption {
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct KeyValueRow: View {
    let label: String
    let value: String
    var monospaced = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(monospaced ? .subheadline.monospaced() : .subheadline)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

struct StatusDot: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
    }
}

// MARK: - Charts

struct Sparkline: View {
    let points: [Double]
    var tint: Color = .cfOrange

    var body: some View {
        GeometryReader { proxy in
            let maxValue = points.max() ?? 1
            let stepX = points.count > 1 ? proxy.size.width / CGFloat(points.count - 1) : proxy.size.width

            Path { path in
                for (index, value) in points.enumerated() {
                    let ratio = maxValue > 0 ? value / maxValue : 0
                    let x = CGFloat(index) * stepX
                    let y = proxy.size.height - CGFloat(ratio) * proxy.size.height
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

            Path { path in
                path.move(to: CGPoint(x: 0, y: proxy.size.height))
                for (index, value) in points.enumerated() {
                    let ratio = maxValue > 0 ? value / maxValue : 0
                    let x = CGFloat(index) * stepX
                    let y = proxy.size.height - CGFloat(ratio) * proxy.size.height
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height))
                path.closeSubpath()
            }
            .fill(
                LinearGradient(
                    colors: [tint.opacity(0.28), tint.opacity(0.02)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .frame(height: 64)
    }
}

struct BarBreakdown: View {
    let buckets: [MetricBucket]
    var tint: Color = .cfOrange
    var limit = 6

    private var total: Double {
        buckets.reduce(0) { $0 + $1.value }
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(buckets.prefix(limit))) { bucket in
                VStack(spacing: 4) {
                    HStack {
                        Text(bucket.label)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        Text(CFFormat.compact(bucket.value))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    GeometryReader { proxy in
                        let ratio = total > 0 ? bucket.value / total : 0
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color(.tertiarySystemFill))
                            .overlay(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(tint)
                                    .frame(width: max(2, proxy.size.width * CGFloat(ratio)))
                            }
                    }
                    .frame(height: 6)
                }
            }
        }
    }
}

// MARK: - States

struct LoadingStateView: View {
    var label: String = "Loading…"

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

struct ErrorStateView: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                if let retry {
                    Button("Try Again", action: retry)
                        .buttonStyle(.borderedProminent)
                        .tint(.cfOrange)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(28)
        }
    }
}

struct EmptyStateView: View {
    let title: String
    var message: String?
    var systemImage: String = "tray"

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.title)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.subheadline.weight(.medium))
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(28)
    }
}

// MARK: - Loading wrapper

struct Loadable<Value, Content: View>: View {
    let operation: () async throws -> Value
    let content: (Value) -> Content

    @State private var value: Value?
    @State private var message: String?
    @State private var hasLoaded = false

    init(operation: @escaping () async throws -> Value, @ViewBuilder content: @escaping (Value) -> Content) {
        self.operation = operation
        self.content = content
    }

    var body: some View {
        Group {
            if let value {
                content(value)
            } else if let message {
                ErrorStateView(message: message) {
                    Task { await run() }
                }
            } else {
                LoadingStateView()
            }
        }
        .refreshable { await run() }
        .task {
            guard !hasLoaded else { return }
            await run()
        }
    }

    private func run() async {
        do {
            let fresh = try await operation()
            value = fresh
            message = nil
            hasLoaded = true
        } catch {
            if value == nil {
                message = error.localizedDescription
            }
            hasLoaded = true
        }
    }
}

// MARK: - Alerts

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        let isPresented = Binding<Bool>(
            get: { message.wrappedValue != nil },
            set: { newValue in if !newValue { message.wrappedValue = nil } }
        )
        return alert("Something Went Wrong", isPresented: isPresented) {
            Button("OK", role: .cancel) { message.wrappedValue = nil }
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

// MARK: - Row helpers

struct DisclosureRow: View {
    let title: String
    var subtitle: String?
    var value: String?
    var systemImage: String?
    var tint: Color = .cfOrange

    var body: some View {
        HStack(spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 26, height: 26)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }
}
