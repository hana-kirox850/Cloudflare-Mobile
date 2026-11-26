//
//  PinZonesView.swift
//  Cloudflare Mobile
//
//  Choose which zones appear on the overview, and in what order.
//

import SwiftUI

struct PinZonesView: View {
    let zones: [CFZone]
    @Binding var pinnedIDs: [String]

    @Environment(\.dismiss) private var dismiss

    private var pinnedZones: [CFZone] {
        pinnedIDs.compactMap { id in zones.first { $0.id == id } }
    }

    private var otherZones: [CFZone] {
        zones.filter { zone in !pinnedIDs.contains(zone.id) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if pinnedZones.isEmpty {
                        Text("Nothing pinned yet. Pick a zone below.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(pinnedZones) { zone in
                            row(zone, isPinned: true)
                        }
                        .onMove { source, destination in
                            pinnedIDs.move(fromOffsets: source, toOffset: destination)
                        }
                        .onDelete { offsets in
                            pinnedIDs.remove(atOffsets: offsets)
                        }
                    }
                } header: {
                    Text("On the overview")
                } footer: {
                    Text("Drag to reorder. Swipe to remove.")
                }

                Section {
                    if otherZones.isEmpty {
                        Text("Every zone in this account is pinned.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(otherZones) { zone in
                            row(zone, isPinned: false)
                        }
                    }
                } header: {
                    Text("Other zones")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Pinned Zones")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func row(_ zone: CFZone, isPinned: Bool) -> some View {
        Button {
            if isPinned {
                pinnedIDs.removeAll { $0 == zone.id }
            } else {
                pinnedIDs.append(zone.id)
            }
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(zone.isPaused ? Color.orange : (zone.isActive ? Color.green : Color(.systemGray2)))
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(zone.name)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle(for: zone))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: isPinned ? "minus.circle.fill" : "plus.circle")
                    .font(.title3)
                    .foregroundStyle(isPinned ? Color.red : Color.cfOrange)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func subtitle(for zone: CFZone) -> String {
        if zone.isPaused { return "Paused" }
        if zone.developmentModeOn { return "Development mode on" }
        return zone.planName
    }
}
