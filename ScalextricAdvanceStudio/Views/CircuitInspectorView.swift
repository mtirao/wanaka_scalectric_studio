import SwiftUI
import TrackEngine

/// Right inspector showing Selected Piece controls, Auto-Close Solver,
/// Advance Digital Diagnostics, Room Constraints, and Bill of Materials / Inventory.
struct CircuitInspectorView: View {
    @Bindable var store: StudioStore
    @State private var selectedTab: InspectorTab = .overview

    enum InspectorTab: String, CaseIterable, Identifiable {
        case overview = "Circuit"
        case bom = "Pieces & Box"
        case room = "Room"

        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $selectedTab) {
                ForEach(InspectorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(10)

            Divider()

            Form {
                switch selectedTab {
                case .overview:
                    overviewSections
                case .bom:
                    bomSections
                case .room:
                    roomSections
                }
            }
            .formStyle(.grouped)
        }
    }

    // MARK: - Overview & Selected Piece

    @ViewBuilder
    private var overviewSections: some View {
        if let selected = store.selectedComputedPiece {
            Section("Selected Piece (#\(selected.index + 1))") {
                LabeledContent("Type", value: selected.kind.displayName)
                LabeledContent("Ref", value: selected.kind.catalogRef)
                LabeledContent("Elevation", value: String(format: "%.0f mm → %.0f mm", selected.startPose.y * 1000, selected.endPose.y * 1000))

                HStack {
                    if selected.kind.canFlip {
                        Button {
                            store.flipSelectedPiece()
                        } label: {
                            Label(selected.isFlipped ? "Flip to Right" : "Flip to Left", systemImage: "arrow.left.and.right")
                        }
                        .buttonStyle(.bordered)
                    }

                    Spacer()

                    Button(role: .destructive) {
                        store.deleteSelectedPiece()
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }

                HStack {
                    Text("Bridge Slope")
                    Spacer()
                    Button("-18 mm") { store.adjustSelectedElevation(deltaMM: -18) }
                        .buttonStyle(.bordered).controlSize(.small)
                    Button("+18 mm") { store.adjustSelectedElevation(deltaMM: 18) }
                        .buttonStyle(.bordered).controlSize(.small)
                }
            }
        }

        if store.analysis.closure.status != .closed && !store.closureSuggestions.isEmpty {
            Section("Auto-Close Suggestions") {
                ForEach(store.closureSuggestions) { suggestion in
                    Button {
                        store.applySuggestion(suggestion)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(suggestion.summary)
                                    .font(.subheadline.monospaced().weight(.semibold))
                                Text(String(format: "%d piece(s) • %.1f mm residual gap", suggestion.pieces.count, suggestion.residualGapMM))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "wand.and.stars")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        Section("Track Telemetry") {
            LabeledContent("Total Pieces", value: "\(store.analysis.pieces.count)")
            LabeledContent("Centerline Length", value: String(format: "%.2f m", store.analysis.totalCenterLength))
            LabeledContent("Lane 1 / Lane 2", value: String(format: "%.2f m / %.2f m", store.analysis.lane1Length, store.analysis.lane2Length))
            LabeledContent("Lane Balance Δ", value: String(format: "%.1f cm", store.analysis.laneDeltaMeters * 100))
            LabeledContent("Footprint", value: String(format: "%.2f m × %.2f m", store.analysis.bounds.width, store.analysis.bounds.depth))
            LabeledContent("Max Bridge Height", value: String(format: "%.0f mm", store.analysis.maxElevationMM))
        }

        Section("Scalextric Advance Checks") {
            if store.analysis.issues.isEmpty {
                Label("All digital & geometry checks passed!", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            } else {
                ForEach(store.analysis.issues) { issue in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: icon(for: issue.severity))
                            .foregroundStyle(color(for: issue.severity))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(issue.title)
                                .font(.subheadline.weight(.semibold))
                            Text(issue.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }

        if !store.analysis.overpasses.isEmpty {
            Section("Bridges & Crossings") {
                ForEach(store.analysis.overpasses) { crossing in
                    HStack {
                        Image(systemName: crossing.isValidOverpass ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(crossing.isValidOverpass ? .green : .red)
                        VStack(alignment: .leading) {
                            Text("Piece #\(crossing.upperPieceIndex + 1) over #\(crossing.lowerPieceIndex + 1)")
                                .font(.subheadline.weight(.medium))
                            Text(String(format: "Clearance: %.0f mm (min 68 mm)", crossing.clearanceMM))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Bill of Materials & Personal Box Inventory

    @ViewBuilder
    private var bomSections: some View {
        let usedKinds = store.analysis.billOfMaterials.keys.sorted { $0.displayName < $1.displayName }

        Section("Required Pieces vs. My Box") {
            if usedKinds.isEmpty {
                Text("Add track pieces to generate a Bill of Materials.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(usedKinds) { kind in
                    let needed = store.analysis.billOfMaterials[kind] ?? 0
                    let owned = store.inventory.ownedCounts[kind] ?? 0
                    let missing = max(0, needed - owned)

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(kind.displayName)
                                .font(.subheadline.weight(.medium))
                            Text("Ref. \(kind.catalogRef) • Need \(needed)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if missing > 0 {
                            Text("Buy +\(missing)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.red, in: Capsule())
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }

                        Stepper(
                            value: Binding(
                                get: { store.inventory.ownedCounts[kind] ?? 0 },
                                set: { store.setOwnedCount(for: kind, count: $0) }
                            ),
                            in: 0...99
                        ) {
                            Text("\(owned)")
                                .font(.caption.monospacedDigit())
                                .frame(minWidth: 20, alignment: .trailing)
                        }
                        .labelsHidden()
                        Text("\(owned)")
                            .font(.caption.monospacedDigit())
                            .frame(width: 22, alignment: .trailing)
                    }
                }
            }
        }
    }

    // MARK: - Room / Table Dimensions

    @ViewBuilder
    private var roomSections: some View {
        Section("Available Space (Meters)") {
            VStack(alignment: .leading) {
                HStack {
                    Text("Room Width")
                    Spacer()
                    Text(String(format: "%.2f m", store.layout.room.widthMeters))
                        .monospacedDigit()
                }
                Slider(
                    value: Binding(
                        get: { store.layout.room.widthMeters },
                        set: { store.updateRoom(width: $0, depth: store.layout.room.depthMeters) }
                    ),
                    in: 1.0...6.0,
                    step: 0.1
                )
            }

            VStack(alignment: .leading) {
                HStack {
                    Text("Room Depth")
                    Spacer()
                    Text(String(format: "%.2f m", store.layout.room.depthMeters))
                        .monospacedDigit()
                }
                Slider(
                    value: Binding(
                        get: { store.layout.room.depthMeters },
                        set: { store.updateRoom(width: store.layout.room.widthMeters, depth: $0) }
                    ),
                    in: 1.0...6.0,
                    step: 0.1
                )
            }

            HStack(spacing: 8) {
                Button("Table 2.0×1.2m") { store.updateRoom(width: 2.0, depth: 1.2) }
                    .buttonStyle(.bordered).controlSize(.small)
                Button("Room 3.2×2.4m") { store.updateRoom(width: 3.2, depth: 2.4) }
                    .buttonStyle(.bordered).controlSize(.small)
                Button("Garage 4.5×3.0m") { store.updateRoom(width: 4.5, depth: 3.0) }
                    .buttonStyle(.bordered).controlSize(.small)
            }
        }

        Section("Circuit Name") {
            TextField("Circuit Name", text: $store.layout.name)
        }
    }

    private func icon(for severity: ValidationSeverity) -> String {
        switch severity {
        case .error: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private func color(for severity: ValidationSeverity) -> Color {
        switch severity {
        case .error: return .red
        case .warning: return .orange
        case .info: return .blue
        }
    }
}
