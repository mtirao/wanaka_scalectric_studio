import Foundation
import RealityKit
import simd
import TrackEngine

/// Advances 3D GT slot cars smoothly along the circuit, including digital lane changes and pit stops.
@MainActor
public final class SlotCarSimulator {
    public struct CarState {
        public var distanceMeters: Double
        public var lane: Int // 0 = Lane 1 (left), 1 = Lane 2 (right)
        public var speedMetersPerSecond: Double
        public var lastPieceIndex: Int
        public var switchThisPiece: Bool
        public var enteringPit: Bool
        public var lapCount: Int
    }

    public var car1: CarState
    public var car2: CarState

    public init() {
        car1 = CarState(distanceMeters: 0.15, lane: 0, speedMetersPerSecond: 1.45, lastPieceIndex: -1, switchThisPiece: false, enteringPit: false, lapCount: 0)
        car2 = CarState(distanceMeters: 0.02, lane: 1, speedMetersPerSecond: 1.32, lastPieceIndex: -1, switchThisPiece: false, enteringPit: false, lapCount: 0)
    }

    public func reset() {
        car1.distanceMeters = 0.15
        car1.lane = 0
        car1.lastPieceIndex = -1
        car1.switchThisPiece = false
        car1.enteringPit = false
        car1.lapCount = 0

        car2.distanceMeters = 0.02
        car2.lane = 1
        car2.lastPieceIndex = -1
        car2.switchThisPiece = false
        car2.enteringPit = false
        car2.lapCount = 0
    }

    /// Steps both cars by `dt` seconds and updates their RealityKit transforms in track-local coordinates.
    public func step(
        dt: Double,
        speedMultiplier: Double,
        analysis: TrackAnalysis,
        car1Entity: Entity?,
        car2Entity: Entity?
    ) {
        guard !analysis.pieces.isEmpty, analysis.totalCenterLength > 0.1 else { return }
        let center = analysis.bounds.centerXZ

        updateCar(&car1, dt: dt, speedMultiplier: speedMultiplier, analysis: analysis, centerXZ: center, entity: car1Entity, carIndex: 0)
        updateCar(&car2, dt: dt, speedMultiplier: speedMultiplier, analysis: analysis, centerXZ: center, entity: car2Entity, carIndex: 1)
    }

    private func updateCar(
        _ car: inout CarState,
        dt: Double,
        speedMultiplier: Double,
        analysis: TrackAnalysis,
        centerXZ: SIMD2<Double>,
        entity: Entity?,
        carIndex: Int
    ) {
        let total = analysis.totalCenterLength
        let prevDist = car.distanceMeters
        car.distanceMeters += car.speedMetersPerSecond * speedMultiplier * dt
        if car.distanceMeters >= total {
            car.distanceMeters = car.distanceMeters.truncatingRemainder(dividingBy: total)
            if prevDist > total * 0.5 {
                car.lapCount += 1
            }
        }

        // Locate active piece
        var accum = 0.0
        var pieceIdx = 0
        var localT = 0.0
        for (idx, piece) in analysis.pieces.enumerated() {
            let len = piece.kind.centerLength
            if car.distanceMeters <= accum + len || idx == analysis.pieces.count - 1 {
                pieceIdx = idx
                localT = min(max((car.distanceMeters - accum) / max(len, 1e-6), 0.0), 1.0)
                break
            }
            accum += len
        }

        let piece = analysis.pieces[pieceIdx]

        // Handle piece entry transitions (lane switches & pit entry)
        if pieceIdx != car.lastPieceIndex {
            // Complete previous lane switch if active
            if car.switchThisPiece {
                car.lane = (car.lane == 0) ? 1 : 0
                car.switchThisPiece = false
            }

            // Decide whether to trigger a digital lane switch on this piece
            switch piece.kind {
            case .laneChangeStraight:
                let canSwitch = (!piece.isFlipped && car.lane == 0) || (piece.isFlipped && car.lane == 1)
                car.switchThisPiece = canSwitch && ((car.lapCount + pieceIdx + carIndex) % 2 == 0)
            case .doubleLaneChange, .laneChangeCurveR2:
                car.switchThisPiece = ((car.lapCount + pieceIdx + carIndex) % 2 == 0)
            case .pitLaneEntry:
                // Pull into pit box every 3rd lap when in Lane 2
                car.enteringPit = (car.lane == 1) && ((car.lapCount + carIndex) % 3 == 1)
            case .pitLaneBox:
                break // keep enteringPit state
            case .pitLaneExit:
                break // smoothly rejoin main lane
            default:
                car.enteringPit = false
            }

            car.lastPieceIndex = pieceIdx
        }

        let sample = TrackGeometry.sample(
            kind: piece.kind,
            startPose: piece.startPose,
            isFlipped: piece.isFlipped,
            elevationDelta: piece.elevationDelta,
            t: localT
        )

        let lateral = TrackGeometry.laneLateralOffset(
            kind: piece.kind,
            isFlipped: piece.isFlipped,
            fromLane: car.lane,
            switchLane: car.switchThisPiece,
            enterPit: car.enteringPit,
            t: localT
        )

        let worldPos = sample.point(lateralOffset: lateral, verticalOffset: SCXConstants.deckThickness + 0.001)
        let centeredPos = SIMD3<Float>(
            Float(worldPos.x - centerXZ.x),
            Float(worldPos.y),
            Float(worldPos.z - centerXZ.y)
        )

        // Compute tangent orientation (align local +X of car with track forward3D)
        let f = simd_normalize(SIMD3<Float>(sample.forward))
        let u = simd_normalize(SIMD3<Float>(sample.up))
        let r = simd_normalize(simd_cross(f, u))
        let rotMatrix = simd_float3x3(columns: (f, u, r))
        let orientation = simd_quatf(rotMatrix)

        entity?.position = centeredPos
        entity?.orientation = orientation
    }
}
