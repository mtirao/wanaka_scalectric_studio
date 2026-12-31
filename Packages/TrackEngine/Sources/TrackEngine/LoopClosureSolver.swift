import Foundation

/// A suggested sequence of 1–3 pieces that closes an open Scalextric Advance circuit.
public struct ClosureSuggestion: Identifiable, Sendable {
    public let id = UUID()
    public let pieces: [PlacedPiece]
    public let residualGapMM: Double
    public let residualAngleDegrees: Double

    public var summary: String {
        pieces.map { piece in
            if piece.kind.isCurve {
                return "\(piece.kind.shortCode)\(piece.isFlipped ? "L" : "R")"
            }
            return piece.kind.shortCode
        }.joined(separator: " → ")
    }
}

/// Fast bounded search that proposes up to 3 Scalextric Advance pieces to close an open loop.
public enum LoopClosureSolver {
    private static let candidateMoves: [(TrackPieceKind, Bool)] = [
        (.straight360, false),
        (.straight180, false),
        (.straight90, false),
        (.curveR2, false),
        (.curveR2, true),
        (.curveR1, false),
        (.curveR1, true),
        (.curveR3, false),
        (.curveR3, true),
        (.curveR4, false),
        (.curveR4, true)
    ]

    public static func suggestClosures(for layout: TrackLayout, maxPieces: Int = 3, maxResults: Int = 5) -> [ClosureSuggestion] {
        let analysis = layout.analyze()
        guard let last = analysis.pieces.last, analysis.closure.status != .closed else {
            return []
        }

        let startPose = last.endPose
        // Only auto-solve when elevation is already near ground level
        guard abs(startPose.y) < 0.015 else { return [] }

        let target = TrackPose(x: 0, y: 0, z: 0, heading: 0)
        var results: [ClosureSuggestion] = []
        var seenSignatures: Set<String> = []

        func search(current: TrackPose, chosen: [PlacedPiece], depth: Int) {
            let dx = current.x - target.x
            let dz = current.z - target.z
            let dist = hypot(dx, dz)
            let angDeg = abs(current.angleDelta(to: target)) * 180.0 / .pi

            if !chosen.isEmpty && dist <= 0.020 && angDeg <= 3.0 {
                let sig = chosen.map { "\($0.kind.rawValue):\($0.isFlipped)" }.joined(separator: "|")
                if !seenSignatures.contains(sig) {
                    seenSignatures.insert(sig)
                    results.append(ClosureSuggestion(
                        pieces: chosen,
                        residualGapMM: dist * 1000.0,
                        residualAngleDegrees: angDeg
                    ))
                }
                return
            }

            if depth == 0 { return }
            // Prune branches that cannot physically reach the origin in remaining steps
            let maxReachPerStep = 0.45
            if dist > Double(depth) * maxReachPerStep + 0.05 { return }

            for (kind, flipped) in candidateMoves {
                let next = TrackGeometry.endPose(
                    kind: kind,
                    startPose: current,
                    isFlipped: flipped,
                    elevationDelta: 0
                )
                let piece = PlacedPiece(kind: kind, isFlipped: flipped, elevationDelta: 0)
                search(current: next, chosen: chosen + [piece], depth: depth - 1)
            }
        }

        search(current: startPose, chosen: [], depth: min(maxPieces, 3))

        return results
            .sorted {
                if $0.pieces.count != $1.pieces.count {
                    return $0.pieces.count < $1.pieces.count
                }
                return $0.residualGapMM < $1.residualGapMM
            }
            .prefix(maxResults)
            .map { $0 }
    }
}
