import Foundation
import simd

/// A single placed piece in the user's circuit chain.
public struct PlacedPiece: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var kind: TrackPieceKind
    /// For curves: `false` = Right turn (CW), `true` = Left turn (CCW).
    /// For single lane change: `false` = Lane 1 -> Lane 2, `true` = Lane 2 -> Lane 1.
    public var isFlipped: Bool
    /// Vertical elevation change in meters (defaults to `kind.defaultElevationDelta`).
    public var elevationDelta: Double

    public init(
        id: UUID = UUID(),
        kind: TrackPieceKind,
        isFlipped: Bool = false,
        elevationDelta: Double? = nil
    ) {
        self.id = id
        self.kind = kind
        self.isFlipped = isFlipped
        self.elevationDelta = elevationDelta ?? kind.defaultElevationDelta
    }
}

/// World-space computed representation of a placed piece.
public struct ComputedPiece: Identifiable, Sendable {
    public let id: UUID
    public let index: Int
    public let placed: PlacedPiece
    public let startPose: TrackPose
    public let endPose: TrackPose
    public let samples: [TrackSample]
    public let lane1Length: Double
    public let lane2Length: Double

    public var kind: TrackPieceKind { placed.kind }
    public var isFlipped: Bool { placed.isFlipped }
    public var elevationDelta: Double { placed.elevationDelta }

    public var midPose: TrackPose {
        TrackGeometry.evaluatePose(
            kind: placed.kind,
            startPose: startPose,
            isFlipped: placed.isFlipped,
            elevationDelta: placed.elevationDelta,
            t: 0.5
        )
    }
}

/// Axis-aligned bounding box in meters (XZ footprint + Y elevation range).
public struct TrackBounds: Sendable {
    public let minX: Double
    public let maxX: Double
    public let minY: Double
    public let maxY: Double
    public let minZ: Double
    public let maxZ: Double

    public var width: Double { max(0, maxX - minX) }
    public var depth: Double { max(0, maxZ - minZ) }
    public var height: Double { max(0, maxY - minY) }
    public var centerXZ: SIMD2<Double> {
        SIMD2<Double>((minX + maxX) / 2.0, (minZ + maxZ) / 2.0)
    }

    public static let empty = TrackBounds(minX: 0, maxX: 0, minY: 0, maxY: 0, minZ: 0, maxZ: 0)
}

public enum LoopClosureStatus: String, Sendable {
    case empty = "Empty"
    case open = "Open"
    case closeable = "Nearly Closed"
    case closed = "Closed Loop"
}

public struct LoopClosureReport: Sendable {
    public let status: LoopClosureStatus
    public let gapMeters: Double
    public let angleErrorDegrees: Double
    public let elevationErrorMeters: Double

    public var gapMM: Double { gapMeters * 1000.0 }
    public var elevationErrorMM: Double { elevationErrorMeters * 1000.0 }
}

public struct OverpassFinding: Identifiable, Sendable {
    public let id = UUID()
    public let lowerPieceIndex: Int
    public let upperPieceIndex: Int
    public let clearanceMeters: Double
    public let isValidOverpass: Bool
    public let location: SIMD3<Double>

    public var clearanceMM: Double { clearanceMeters * 1000.0 }
}

public enum ValidationSeverity: String, Sendable {
    case info
    case warning
    case error
}

public struct TrackValidationIssue: Identifiable, Sendable {
    public let id = UUID()
    public let severity: ValidationSeverity
    public let title: String
    public let detail: String
}

/// Complete computed analysis of a circuit layout.
public struct TrackAnalysis: Sendable {
    public let pieces: [ComputedPiece]
    public let bounds: TrackBounds
    public let closure: LoopClosureReport
    public let totalCenterLength: Double
    public let lane1Length: Double
    public let lane2Length: Double
    public let overpasses: [OverpassFinding]
    public let issues: [TrackValidationIssue]
    public let billOfMaterials: [TrackPieceKind: Int]

    public var laneDeltaMeters: Double { abs(lane1Length - lane2Length) }
    public var maxElevationMM: Double { bounds.maxY * 1000.0 }
}

/// Available room / table constraints in meters.
public struct RoomConstraints: Codable, Hashable, Sendable {
    public var widthMeters: Double
    public var depthMeters: Double

    public init(widthMeters: Double = 3.2, depthMeters: Double = 2.0) {
        self.widthMeters = widthMeters
        self.depthMeters = depthMeters
    }
}

/// Serializable Scalextric Advance circuit document.
public struct TrackLayout: Codable, Hashable, Sendable {
    public var name: String
    public var pieces: [PlacedPiece]
    public var room: RoomConstraints

    public init(
        name: String = "Untitled Advance Circuit",
        pieces: [PlacedPiece] = [],
        room: RoomConstraints = RoomConstraints()
    ) {
        self.name = name
        self.pieces = pieces
        self.room = room
    }

    /// Computes exact world poses, bounding box, loop closure, bridge clearance, and Advance digital validation.
    public func analyze() -> TrackAnalysis {
        guard !pieces.isEmpty else {
            return TrackAnalysis(
                pieces: [],
                bounds: .empty,
                closure: LoopClosureReport(status: .empty, gapMeters: 0, angleErrorDegrees: 0, elevationErrorMeters: 0),
                totalCenterLength: 0,
                lane1Length: 0,
                lane2Length: 0,
                overpasses: [],
                issues: [],
                billOfMaterials: [:]
            )
        }

        var computed: [ComputedPiece] = []
        computed.reserveCapacity(pieces.count)

        var cursor = TrackPose(x: 0, y: 0, z: 0, heading: 0)
        var minX = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude
        var maxY = -Double.greatestFiniteMagnitude
        var minZ = Double.greatestFiniteMagnitude
        var maxZ = -Double.greatestFiniteMagnitude

        var totalCenter = 0.0
        var totalL1 = 0.0
        var totalL2 = 0.0
        var bom: [TrackPieceKind: Int] = [:]

        for (index, placed) in pieces.enumerated() {
            let endPose = TrackGeometry.endPose(
                kind: placed.kind,
                startPose: cursor,
                isFlipped: placed.isFlipped,
                elevationDelta: placed.elevationDelta
            )
            let segs = placed.kind.isCurve ? 12 : 8
            let samples = TrackGeometry.sampleSeries(
                kind: placed.kind,
                startPose: cursor,
                isFlipped: placed.isFlipped,
                elevationDelta: placed.elevationDelta,
                segments: segs
            )

            for s in samples {
                let leftPt = s.point(lateralOffset: -s.leftHalfWidth)
                let rightPt = s.point(lateralOffset: s.rightHalfWidth)
                for pt in [leftPt, rightPt] {
                    minX = min(minX, pt.x)
                    maxX = max(maxX, pt.x)
                    minY = min(minY, pt.y)
                    maxY = max(maxY, pt.y)
                    minZ = min(minZ, pt.z)
                    maxZ = max(maxZ, pt.z)
                }
            }

            let (l1, l2) = TrackGeometry.laneLengths(
                kind: placed.kind,
                isFlipped: placed.isFlipped,
                elevationDelta: placed.elevationDelta
            )
            totalCenter += placed.kind.centerLength
            totalL1 += l1
            totalL2 += l2
            bom[placed.kind, default: 0] += 1

            computed.append(ComputedPiece(
                id: placed.id,
                index: index,
                placed: placed,
                startPose: cursor,
                endPose: endPose,
                samples: samples,
                lane1Length: l1,
                lane2Length: l2
            ))
            cursor = endPose
        }

        let bounds = TrackBounds(minX: minX, maxX: maxX, minY: minY, maxY: maxY, minZ: minZ, maxZ: maxZ)

        // Loop closure check between last endPose and origin pose (0,0,0, heading 0)
        let origin = TrackPose(x: 0, y: 0, z: 0, heading: 0)
        let dx = cursor.x - origin.x
        let dz = cursor.z - origin.z
        let gapXZ = hypot(dx, dz)
        let elevErr = abs(cursor.y - origin.y)
        let angleErrDeg = abs(cursor.angleDelta(to: origin)) * 180.0 / .pi

        let status: LoopClosureStatus
        if pieces.count >= 4 && gapXZ <= 0.015 && angleErrDeg <= 2.5 && elevErr <= 0.008 {
            status = .closed
        } else if pieces.count >= 4 && gapXZ <= 0.055 && angleErrDeg <= 7.0 && elevErr <= 0.025 {
            status = .closeable
        } else {
            status = .open
        }

        let closure = LoopClosureReport(
            status: status,
            gapMeters: gapXZ,
            angleErrorDegrees: angleErrDeg,
            elevationErrorMeters: elevErr
        )

        // Overpass / Collision detection between non-adjacent pieces
        let overpasses = detectCrossings(computed: computed, isClosed: status == .closed)

        // Scalextric Advance validation rules
        var issues: [TrackValidationIssue] = []

        if (bom[.powerBase] ?? 0) == 0 {
            issues.append(TrackValidationIssue(
                severity: .warning,
                title: "Missing Advance Power Base",
                detail: "Add an Advance Power Base (Ref. E10289) to power cars and start/finish detection."
            ))
        }

        let laneChangers = (bom[.laneChangeStraight] ?? 0) + (bom[.doubleLaneChange] ?? 0) + (bom[.laneChangeCurveR2] ?? 0)
        if laneChangers == 0 {
            issues.append(TrackValidationIssue(
                severity: .info,
                title: "No Lane Changers Placed",
                detail: "Scalextric Advance supports digital overtaking—add at least 1–2 Lane Change tracks."
            ))
        }

        if (bom[.bluetoothTrack] ?? 0) == 0 {
            issues.append(TrackValidationIssue(
                severity: .info,
                title: "No Bluetooth Connect Track",
                detail: "Add Ref. E10292 to connect the official SCX Advance lap timing & fuel app."
            ))
        }

        let pitEntries = bom[.pitLaneEntry] ?? 0
        let pitExits = bom[.pitLaneExit] ?? 0
        if pitEntries != pitExits {
            issues.append(TrackValidationIssue(
                severity: .warning,
                title: "Unmatched Pit Lane Entry/Exit",
                detail: "Found \(pitEntries) Pit Entry and \(pitExits) Pit Exit piece(s). Pair them with a Pit Refuel Box."
            ))
        }

        if bounds.minY < -0.002 {
            issues.append(TrackValidationIssue(
                severity: .error,
                title: "Track Dips Below Floor",
                detail: String(format: "Lowest point is %.0f mm below floor level. Remove an extra Ramp Down.", abs(bounds.minY * 1000))
            ))
        }

        for finding in overpasses where !finding.isValidOverpass {
            issues.append(TrackValidationIssue(
                severity: .error,
                title: "Track Overlap / Insufficient Clearance",
                detail: String(
                    format: "Piece #%d and #%d cross with only %.0f mm clearance (need ≥ %.0f mm for 1:32 cars).",
                    finding.lowerPieceIndex + 1,
                    finding.upperPieceIndex + 1,
                    finding.clearanceMM,
                    SCXConstants.minOverpassClearance * 1000
                )
            ))
        }

        // Check room dimensions (allow either orientation: width×depth or depth×width)
        let fitsNormal = bounds.width <= room.widthMeters + 0.005 && bounds.depth <= room.depthMeters + 0.005
        let fitsRotated = bounds.depth <= room.widthMeters + 0.005 && bounds.width <= room.depthMeters + 0.005
        if !fitsNormal && !fitsRotated {
            issues.append(TrackValidationIssue(
                severity: .warning,
                title: "Exceeds Room / Table Space",
                detail: String(
                    format: "Layout is %.2f m × %.2f m (room limit: %.2f m × %.2f m).",
                    bounds.width, bounds.depth, room.widthMeters, room.depthMeters
                )
            ))
        }

        return TrackAnalysis(
            pieces: computed,
            bounds: bounds,
            closure: closure,
            totalCenterLength: totalCenter,
            lane1Length: totalL1,
            lane2Length: totalL2,
            overpasses: overpasses,
            issues: issues,
            billOfMaterials: bom
        )
    }

    private func detectCrossings(computed: [ComputedPiece], isClosed: Bool) -> [OverpassFinding] {
        var findings: [OverpassFinding] = []
        let n = computed.count
        guard n >= 4 else { return findings }

        let minHorizontalDist = SCXConstants.trackWidth * 0.85
        let minAlongTrackGap = SCXConstants.trackWidth // 156 mm minimum centerline arc between nearest endpoints

        // Precompute cumulative centerline arc-length intervals [start, end] to avoid false positives across short pieces (R1 / S90)
        var arcStart: [Double] = []
        var arcEnd: [Double] = []
        arcStart.reserveCapacity(n)
        arcEnd.reserveCapacity(n)
        var accum = 0.0
        for piece in computed {
            let len = piece.kind.centerLength
            arcStart.append(accum)
            accum += len
            arcEnd.append(accum)
        }
        let totalArc = accum

        for i in 0..<(n - 2) {
            for j in (i + 2)..<n {
                // Skip wrap-around adjacency when loop is closed
                if isClosed && i == 0 && j == n - 1 { continue }

                // Skip close neighbors separated by less than one track width along the continuous centerline (e.g. a single S90 or R1)
                let forwardGap = arcStart[j] - arcEnd[i]
                let wrapGap = isClosed ? (totalArc - arcEnd[j] + arcStart[i]) : Double.greatestFiniteMagnitude
                if min(forwardGap, wrapGap) < minAlongTrackGap { continue }

                var closestDist = Double.greatestFiniteMagnitude
                var bestPair: (TrackSample, TrackSample)?

                // Sample interior points to avoid joint endpoints
                for sA in computed[i].samples.dropFirst().dropLast() {
                    for sB in computed[j].samples.dropFirst().dropLast() {
                        let dXZ = hypot(sA.position.x - sB.position.x, sA.position.z - sB.position.z)
                        if dXZ < closestDist {
                            closestDist = dXZ
                            bestPair = (sA, sB)
                        }
                    }
                }

                if closestDist < minHorizontalDist, let (a, b) = bestPair {
                    let clearance = abs(a.position.y - b.position.y)
                    let lower = a.position.y <= b.position.y ? i : j
                    let upper = a.position.y <= b.position.y ? j : i
                    let mid = (a.position + b.position) * 0.5
                    findings.append(OverpassFinding(
                        lowerPieceIndex: lower,
                        upperPieceIndex: upper,
                        clearanceMeters: clearance,
                        isValidOverpass: clearance >= SCXConstants.minOverpassClearance,
                        location: mid
                    ))
                }
            }
        }
        return findings
    }
}
