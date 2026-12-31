import SwiftUI
import UniformTypeIdentifiers
import TrackEngine

struct ContentView: View {
    @Bindable var store: StudioStore

    @State private var showInspector: Bool = true
    @State private var showCatalogSheet: Bool = false
    @State private var showExportSheet: Bool = false
    @State private var showImportSheet: Bool = false
    @State private var exportDocument: TrackLayoutDocument?
    @State private var alertMessage: String?

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    private var isCompact: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    var body: some View {
        Group {
            if isCompact {
                compactLayout
            } else {
                splitLayout
            }
        }
        .fileExporter(
            isPresented: $showExportSheet,
            document: exportDocument,
            contentType: .json,
            defaultFilename: store.layout.name.replacingOccurrences(of: " ", with: "_")
        ) { result in
            if case .failure(let error) = result {
                alertMessage = "Export failed: \(error.localizedDescription)"
            }
        }
        .fileImporter(
            isPresented: $showImportSheet,
            allowedContentTypes: [.json]
        ) { result in
            switch result {
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    try store.importJSON(data)
                } catch {
                    alertMessage = "Could not load circuit: \(error.localizedDescription)"
                }
            case .failure(let error):
                alertMessage = "Import failed: \(error.localizedDescription)"
            }
        }
        .alert("Circuit Studio", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    // MARK: - macOS & iPadOS Split Workspace

    private var splitLayout: some View {
        NavigationSplitView {
            TrackCatalogSidebar(store: store)
                .navigationSplitViewColumnWidth(min: 250, ideal: 280, max: 340)
        } detail: {
            viewportStack
                .inspector(isPresented: $showInspector) {
                    CircuitInspectorView(store: store)
                        .inspectorColumnWidth(min: 280, ideal: 310, max: 380)
                }
        }
        .toolbar {
            studioToolbarContent
        }
    }

    // MARK: - iPhone Compact Workspace

    private var compactLayout: some View {
        NavigationStack {
            VStack(spacing: 0) {
                viewportStack

                // Quick-add dock for rapid one-handed building on iPhone
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button {
                            showCatalogSheet = true
                        } label: {
                            Label("Catalog", systemImage: "square.grid.2x2")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button {
                            store.flipNewPieces.toggle()
                        } label: {
                            Label(store.flipNewPieces ? "Left" : "Right", systemImage: store.flipNewPieces ? "arrow.turn.up.left" : "arrow.turn.up.right")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        ForEach([TrackPieceKind.straight360, .curveR2, .curveR1, .laneChangeStraight, .bridgeRampUp, .bridgeRampDown], id: \.self) { kind in
                            Button(kind.shortCode) {
                                store.appendPiece(kind)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(.bar)
            }
            .navigationTitle("Advance Studio")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                studioToolbarContent
            }
            .sheet(isPresented: $showCatalogSheet) {
                NavigationStack {
                    TrackCatalogSidebar(store: store)
                        .navigationTitle("Track Catalog")
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showCatalogSheet = false }
                            }
                        }
                }
            }
            .sheet(isPresented: $showInspector) {
                NavigationStack {
                    CircuitInspectorView(store: store)
                        .navigationTitle("Inspector")
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showInspector = false }
                            }
                        }
                }
            }
        }
    }

    // MARK: - Main Viewport + Floating Telemetry HUD

    private var viewportStack: some View {
        ZStack(alignment: .topLeading) {
            Group {
                switch store.viewMode {
                case .studio3D:
                    Track3DView(store: store)
                case .blueprint2D:
                    Track2DBlueprintView(store: store)
                case .arRoom:
                    TrackARView(store: store)
                }
            }

            // Top telemetry HUD
            telemetryHUD
                .padding(12)

            // Bottom-left Live Slot Car Controls (hidden in 2D blueprint)
            if store.viewMode != .blueprint2D && !store.analysis.pieces.isEmpty {
                VStack {
                    Spacer()
                    HStack {
                        slotCarHUD
                            .padding(14)
                        Spacer()
                    }
                }
            }
        }
    }

    private var telemetryHUD: some View {
        HStack(spacing: 8) {
            closureBadge

            if !store.analysis.pieces.isEmpty {
                metricPill(
                    icon: "road.lanes",
                    text: String(format: "%.2f m", store.analysis.totalCenterLength)
                )

                metricPill(
                    icon: "ruler",
                    text: String(format: "%.2f × %.2f m", store.analysis.bounds.width, store.analysis.bounds.depth)
                )

                if store.analysis.maxElevationMM > 5 {
                    metricPill(
                        icon: "arrow.up.to.line",
                        text: String(format: "%.0f mm", store.analysis.maxElevationMM)
                    )
                }
            }
        }
    }

    private var closureBadge: some View {
        let status = store.analysis.closure.status
        let color: Color = {
            switch status {
            case .closed: return .green
            case .closeable: return .yellow
            case .open: return .orange
            case .empty: return .secondary
            }
        }()

        let label: String = {
            switch status {
            case .closed:
                return "Closed Loop"
            case .closeable:
                return String(format: "Nearly Closed (%.0f mm)", store.analysis.closure.gapMM)
            case .open:
                return String(format: "Open • %.0f mm gap", store.analysis.closure.gapMM)
            case .empty:
                return "Empty Circuit"
            }
        }()

        return HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private func metricPill(icon: String, text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.monospacedDigit().weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
    }

    private var slotCarHUD: some View {
        HStack(spacing: 10) {
            Button {
                store.isSimulatingCars.toggle()
            } label: {
                Label(
                    store.isSimulatingCars ? "Pause" : "Race",
                    systemImage: store.isSimulatingCars ? "pause.fill" : "play.fill"
                )
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            if !isCompact {
                HStack(spacing: 4) {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $store.carSpeed, in: 0.3...2.2)
                        .frame(width: 84)
                    Text(String(format: "%.1fx", store.carSpeed))
                        .font(.caption2.monospacedDigit())
                        .frame(width: 28)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var studioToolbarContent: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("Mode", selection: $store.viewMode) {
                ForEach(ViewportMode.allCases) { mode in
                    Label(mode.rawValue, systemImage: mode.systemImage)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                store.undo()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            }
            .disabled(!store.canUndo)

            Button {
                store.removeLastPiece()
            } label: {
                Label("Pop Last", systemImage: "delete.left")
            }
            .disabled(store.layout.pieces.isEmpty)

            Menu {
                Section("Presets") {
                    ForEach(PresetCircuits.all) { preset in
                        Button(preset.title) {
                            store.loadPreset(preset)
                        }
                    }
                    Button("New Blank Circuit", role: .destructive) {
                        store.clearLayout()
                    }
                }
                Section("File") {
                    Button {
                        do {
                            let data = try store.exportJSON()
                            exportDocument = TrackLayoutDocument(data: data)
                            showExportSheet = true
                        } catch {
                            alertMessage = "Export failed: \(error.localizedDescription)"
                        }
                    } label: {
                        Label("Export JSON…", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        showImportSheet = true
                    } label: {
                        Label("Import JSON…", systemImage: "square.and.arrow.down")
                    }
                }
            } label: {
                Label("Circuits", systemImage: "flag.checkered")
            }

            Button {
                showInspector.toggle()
            } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }
        }
    }
}
