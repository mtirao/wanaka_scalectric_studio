import Foundation
import Observation
import TrackEngine

public enum ViewportMode: String, CaseIterable, Identifiable {
    case studio3D = "3D Studio"
    case blueprint2D = "2D Blueprint"
    case arRoom = "AR Room"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .studio3D: return "cube.transparent"
        case .blueprint2D: return "map"
        case .arRoom: return "arkit"
        }
    }
}

public enum CameraPreset: String, CaseIterable, Identifiable {
    case isometric = "Isometric"
    case topDown = "Top Down"
    case trackside = "Trackside"

    public var id: String { rawValue }
}

@MainActor
@Observable
public final class StudioStore {
    public var layout: TrackLayout {
        didSet {
            recompute()
        }
    }

    public private(set) var analysis: TrackAnalysis
    public private(set) var closureSuggestions: [ClosureSuggestion] = []

    public var inventory: TrackInventory = TrackInventory()
    public var selectedPieceID: UUID?
    public var activeCatalogKind: TrackPieceKind = .straight360
    public var flipNewPieces: Bool = false
    public var showGhostPreview: Bool = true
    public var showRoomBounds: Bool = true

    public var viewMode: ViewportMode = .studio3D
    public var cameraPreset: CameraPreset = .isometric
    public var cameraResetToken: Int = 0

    public var isSimulatingCars: Bool = true
    public var carSpeed: Double = 1.0

    // AR controls (iOS / iPadOS)
    public var arRealScale: Bool = true // true = 1:1 physical scale, false = 1:4 tabletop
    public var arRotationDegrees: Double = 0.0
    public var arPlacementStatus: String = "Move your device to scan your floor or table, then tap to place the circuit."
    public var arResetToken: Int = 0

    // Undo / Redo history
    private var undoStack: [TrackLayout] = []
    private var redoStack: [TrackLayout] = []
    public private(set) var revision: Int = 0

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public init(initialLayout: TrackLayout = PresetCircuits.advanceGPOverpass.layout) {
        self.layout = initialLayout
        self.analysis = initialLayout.analyze()
        self.closureSuggestions = LoopClosureSolver.suggestClosures(for: initialLayout)
    }

    private func recompute() {
        revision += 1
        analysis = layout.analyze()
        closureSuggestions = LoopClosureSolver.suggestClosures(for: layout)
        if let sel = selectedPieceID, !layout.pieces.contains(where: { $0.id == sel }) {
            selectedPieceID = nil
        }
    }

    private func mutateLayout(_ transform: (inout TrackLayout) -> Void) {
        undoStack.append(layout)
        if undoStack.count > 80 { undoStack.removeFirst() }
        redoStack.removeAll()
        var copy = layout
        transform(&copy)
        layout = copy
    }

    // MARK: - Editing Actions

    public func appendPiece(_ kind: TrackPieceKind, flipped: Bool? = nil) {
        let useFlip = flipped ?? (kind.canFlip ? flipNewPieces : false)
        let piece = PlacedPiece(kind: kind, isFlipped: useFlip)
        mutateLayout { $0.pieces.append(piece) }
        selectedPieceID = piece.id
        activeCatalogKind = kind
    }

    public func appendPieces(_ newPieces: [PlacedPiece]) {
        guard !newPieces.isEmpty else { return }
        mutateLayout { $0.pieces.append(contentsOf: newPieces) }
        selectedPieceID = newPieces.last?.id
    }

    public func applySuggestion(_ suggestion: ClosureSuggestion) {
        let freshPieces = suggestion.pieces.map {
            PlacedPiece(kind: $0.kind, isFlipped: $0.isFlipped, elevationDelta: $0.elevationDelta)
        }
        appendPieces(freshPieces)
    }

    public func removeLastPiece() {
        guard !layout.pieces.isEmpty else { return }
        mutateLayout { _ = $0.pieces.popLast() }
    }

    public func deleteSelectedPiece() {
        guard let id = selectedPieceID else { return }
        mutateLayout { $0.pieces.removeAll { $0.id == id } }
        selectedPieceID = nil
    }

    public func flipSelectedPiece() {
        guard let id = selectedPieceID,
              let idx = layout.pieces.firstIndex(where: { $0.id == id }),
              layout.pieces[idx].kind.canFlip else { return }
        mutateLayout { $0.pieces[idx].isFlipped.toggle() }
    }

    public func adjustSelectedElevation(deltaMM: Double) {
        guard let id = selectedPieceID,
              let idx = layout.pieces.firstIndex(where: { $0.id == id }) else { return }
        let deltaM = deltaMM / 1000.0
        mutateLayout {
            let next = $0.pieces[idx].elevationDelta + deltaM
            $0.pieces[idx].elevationDelta = min(max(next, -0.072), 0.072)
        }
    }

    public func replaceSelectedKind(_ newKind: TrackPieceKind) {
        guard let id = selectedPieceID,
              let idx = layout.pieces.firstIndex(where: { $0.id == id }) else { return }
        mutateLayout {
            $0.pieces[idx].kind = newKind
            $0.pieces[idx].elevationDelta = newKind.defaultElevationDelta
            if !newKind.canFlip {
                $0.pieces[idx].isFlipped = false
            }
        }
    }

    public func clearLayout() {
        mutateLayout { $0.pieces.removeAll() }
        selectedPieceID = nil
    }

    public func loadPreset(_ preset: PresetCircuits.Preset) {
        mutateLayout { $0 = preset.layout }
        selectedPieceID = nil
        cameraResetToken += 1
    }

    public func updateRoom(width: Double, depth: Double) {
        var copy = layout
        copy.room = RoomConstraints(
            widthMeters: min(max(width, 0.8), 12.0),
            depthMeters: min(max(depth, 0.8), 12.0)
        )
        layout = copy
    }

    public func setOwnedCount(for kind: TrackPieceKind, count: Int) {
        inventory.ownedCounts[kind] = max(0, count)
    }

    public func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(layout)
        layout = prev
    }

    public func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(layout)
        layout = next
    }

    public func setCameraPreset(_ preset: CameraPreset) {
        cameraPreset = preset
        cameraResetToken += 1
    }

    public var selectedComputedPiece: ComputedPiece? {
        guard let id = selectedPieceID else { return nil }
        return analysis.pieces.first { $0.id == id }
    }

    // MARK: - JSON Persistence

    public func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(layout)
    }

    public func importJSON(_ data: Data) throws {
        let decoded = try JSONDecoder().decode(TrackLayout.self, from: data)
        mutateLayout { $0 = decoded }
        selectedPieceID = nil
        cameraResetToken += 1
    }
}
