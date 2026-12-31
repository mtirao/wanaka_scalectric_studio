import Foundation
import simd

/// 3D pose along a track centerline in RealityKit's right-handed Y-up coordinate system (meters).
/// - `x`: right
/// - `y`: up (elevation)
/// - `z`: forward/down on top-down 2D map
/// - `heading`: radians in XZ plane (`0` = +X, `+π/2` = +Z right turn, `-π/2` = -Z left turn)
public struct TrackPose: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public var heading: Double

    public init(x: Double = 0, y: Double = 0, z: Double = 0, heading: Double = 0) {
        self.x = x
        self.y = y
        self.z = z
        self.heading = Self.normalizeAngle(heading)
    }

    public var position: SIMD3<Double> {
        SIMD3<Double>(x, y, z)
    }

    public var positionFloat: SIMD3<Float> {
        SIMD3<Float>(Float(x), Float(y), Float(z))
    }

    /// Forward unit vector in the horizontal XZ plane.
    public var forwardXZ: SIMD3<Double> {
        SIMD3<Double>(cos(heading), 0, sin(heading))
    }

    /// Right-hand unit vector in the horizontal XZ plane (`forward × up`).
    public var rightXZ: SIMD3<Double> {
        SIMD3<Double>(-sin(heading), 0, cos(heading))
    }

    /// Normalize angle into `[-π, π)`.
    public static func normalizeAngle(_ angle: Double) -> Double {
        var a = angle.truncatingRemainder(dividingBy: 2.0 * .pi)
        if a >= .pi { a -= 2.0 * .pi }
        if a < -.pi { a += 2.0 * .pi }
        return a
    }

    /// Shortest signed angular difference `(target - self)` in `[-π, π]`.
    public func angleDelta(to target: TrackPose) -> Double {
        Self.normalizeAngle(target.heading - heading)
    }
}

/// Sampled cross-section along a track piece for 2D rendering, 3D mesh extrusion, and car motion.
public struct TrackSample: Sendable {
    public let t: Double
    public let position: SIMD3<Double>
    public let forward: SIMD3<Double>
    public let right: SIMD3<Double>
    public let up: SIMD3<Double>
    public let heading: Double
    public let leftHalfWidth: Double
    public let rightHalfWidth: Double

    public init(
        t: Double,
        position: SIMD3<Double>,
        forward: SIMD3<Double>,
        right: SIMD3<Double>,
        up: SIMD3<Double>,
        heading: Double,
        leftHalfWidth: Double,
        rightHalfWidth: Double
    ) {
        self.t = t
        self.position = position
        self.forward = forward
        self.right = right
        self.up = up
        self.heading = heading
        self.leftHalfWidth = leftHalfWidth
        self.rightHalfWidth = rightHalfWidth
    }

    /// World point offset laterally from centerline (`< 0` = left, `> 0` = right) and vertically.
    public func point(lateralOffset: Double, verticalOffset: Double = 0) -> SIMD3<Double> {
        position + right * lateralOffset + up * verticalOffset
    }
}

/// Parametric evaluator for any placed Scalextric Advance piece.
public enum TrackGeometry {
    /// Computes the exact world pose at normalized parameter `t ∈ [0, 1]`.
    public static func evaluatePose(
        kind: TrackPieceKind,
        startPose: TrackPose,
        isFlipped: Bool,
        elevationDelta: Double,
        t: Double
    ) -> TrackPose {
        let clampedT = min(max(t, 0.0), 1.0)
        // Smooth cosine vertical profile so joints are always horizontal (zero pitch kink)
        let y = startPose.y + elevationDelta * (0.5 - 0.5 * cos(.pi * clampedT))

        switch kind.shape {
        case .straight(let length):
            let dist = length * clampedT
            let x = startPose.x + cos(startPose.heading) * dist
            let z = startPose.z + sin(startPose.heading) * dist
            return TrackPose(x: x, y: y, z: z, heading: startPose.heading)

        case .curve(let radius, let angleDegrees):
            let sweep = angleDegrees * .pi / 180.0
            let h0 = startPose.heading
            if isFlipped {
                // Left turn (CCW from above, heading decreases)
                let h = h0 - sweep * clampedT
                let x = startPose.x - radius * (sin(h) - sin(h0))
                let z = startPose.z + radius * (cos(h) - cos(h0))
                return TrackPose(x: x, y: y, z: z, heading: h)
            } else {
                // Right turn (CW from above, heading increases)
                let h = h0 + sweep * clampedT
                let x = startPose.x + radius * (sin(h) - sin(h0))
                let z = startPose.z - radius * (cos(h) - cos(h0))
                return TrackPose(x: x, y: y, z: z, heading: h)
            }
        }
    }

    /// Evaluates the exact exit pose at `t = 1`.
    public static func endPose(
        kind: TrackPieceKind,
        startPose: TrackPose,
        isFlipped: Bool,
        elevationDelta: Double
    ) -> TrackPose {
        evaluatePose(
            kind: kind,
            startPose: startPose,
            isFlipped: isFlipped,
            elevationDelta: elevationDelta,
            t: 1.0
        )
    }

    /// Evaluates a full 3D Frenet-like frame at `t ∈ [0, 1]` including smooth slope pitch and pit-lane width flares.
    public static func sample(
        kind: TrackPieceKind,
        startPose: TrackPose,
        isFlipped: Bool,
        elevationDelta: Double,
        t: Double
    ) -> TrackSample {
        let clampedT = min(max(t, 0.0), 1.0)
        let pose = evaluatePose(
            kind: kind,
            startPose: startPose,
            isFlipped: isFlipped,
            elevationDelta: elevationDelta,
            t: clampedT
        )

        let horizontalLen = max(kind.centerLength, 1e-6)
        // Derivative of y(t) wrt horizontal arc length s
        let dyds = (elevationDelta * .pi / (2.0 * horizontalLen)) * sin(.pi * clampedT)

        let flatForward = pose.forwardXZ
        let forward3D = simd_normalize(SIMD3<Double>(flatForward.x, dyds, flatForward.z))
        let right3D = pose.rightXZ
        // Up = right × forward (verify: at h=0, flat: right=(0,0,1), fwd=(1,0,0), right × fwd = (0,1,0)!)
        let up3D = simd_normalize(simd_cross(right3D, forward3D))

        let leftHalf = SCXConstants.halfTrackWidth
        let rightHalf: Double
        let smoothT = 0.5 - 0.5 * cos(.pi * clampedT)
        switch kind {
        case .pitLaneEntry:
            rightHalf = SCXConstants.halfTrackWidth + SCXConstants.laneSpacing * smoothT
        case .pitLaneBox:
            rightHalf = SCXConstants.halfTrackWidth + SCXConstants.laneSpacing
        case .pitLaneExit:
            rightHalf = SCXConstants.halfTrackWidth + SCXConstants.laneSpacing * (1.0 - smoothT)
        default:
            rightHalf = SCXConstants.halfTrackWidth
        }

        return TrackSample(
            t: clampedT,
            position: pose.position,
            forward: forward3D,
            right: right3D,
            up: up3D,
            heading: pose.heading,
            leftHalfWidth: leftHalf,
            rightHalfWidth: rightHalf
        )
    }

    /// Generates evenly spaced samples along the piece.
    public static func sampleSeries(
        kind: TrackPieceKind,
        startPose: TrackPose,
        isFlipped: Bool,
        elevationDelta: Double,
        segments: Int
    ) -> [TrackSample] {
        let count = max(segments, 2)
        return (0...count).map { i in
            let t = Double(i) / Double(count)
            return sample(
                kind: kind,
                startPose: startPose,
                isFlipped: isFlipped,
                elevationDelta: elevationDelta,
                t: t
            )
        }
    }

    /// Computes Lane 1 (left) and Lane 2 (right) exact arc lengths for a piece.
    public static func laneLengths(kind: TrackPieceKind, isFlipped: Bool, elevationDelta: Double) -> (lane1: Double, lane2: Double) {
        let verticalFactor: Double
        if abs(elevationDelta) > 1e-6 {
            let l = kind.centerLength
            verticalFactor = hypot(l, elevationDelta) / l
        } else {
            verticalFactor = 1.0
        }

        switch kind.shape {
        case .straight(let length):
            let effective = length * verticalFactor
            return (effective, effective)
        case .curve(let radius, let angleDegrees):
            let rad = angleDegrees * .pi / 180.0
            let offset = SCXConstants.halfLaneSpacing
            if isFlipped {
                // Left turn: Lane 1 (left) is inside (radius - offset), Lane 2 (right) is outside (radius + offset)
                return ((radius - offset) * rad * verticalFactor, (radius + offset) * rad * verticalFactor)
            } else {
                // Right turn: Lane 1 (left) is outside (radius + offset), Lane 2 (right) is inside (radius - offset)
                return ((radius + offset) * rad * verticalFactor, (radius - offset) * rad * verticalFactor)
            }
        }
    }

    /// Computes the lateral offset of a car in lane `0` (Lane 1 / left) or `1` (Lane 2 / right),
    /// supporting smooth lane changes on digital lane-change pieces and chicane narrowing.
    public static func laneLateralOffset(
        kind: TrackPieceKind,
        isFlipped: Bool,
        fromLane: Int,
        switchLane: Bool,
        enterPit: Bool,
        t: Double
    ) -> Double {
        let baseLeft = -SCXConstants.halfLaneSpacing
        let baseRight = SCXConstants.halfLaneSpacing
        let startOffset = (fromLane == 0) ? baseLeft : baseRight
        let smoothT = 0.5 - 0.5 * cos(.pi * min(max(t, 0.0), 1.0))

        switch kind {
        case .laneChangeStraight:
            // Single lane change switches either L1->L2 (normal) or L2->L1 (flipped)
            if switchLane {
                if !isFlipped && fromLane == 0 {
                    return baseLeft + (baseRight - baseLeft) * smoothT
                } else if isFlipped && fromLane == 1 {
                    return baseRight + (baseLeft - baseRight) * smoothT
                }
            }
            return startOffset

        case .doubleLaneChange, .laneChangeCurveR2:
            if switchLane {
                let target = (fromLane == 0) ? baseRight : baseLeft
                return startOffset + (target - startOffset) * smoothT
            }
            return startOffset

        case .chicane:
            // Smooth squeeze toward center at t = 0.5
            let squeeze = sin(.pi * t)
            return startOffset * (1.0 - 0.55 * squeeze)

        case .pitLaneEntry:
            if enterPit && fromLane == 1 {
                return baseRight + SCXConstants.laneSpacing * smoothT
            }
            return startOffset

        case .pitLaneBox:
            if enterPit && fromLane == 1 {
                return SCXConstants.pitLaneOffset
            }
            return startOffset

        case .pitLaneExit:
            if enterPit && fromLane == 1 {
                return SCXConstants.pitLaneOffset - SCXConstants.laneSpacing * smoothT
            }
            return startOffset

        default:
            return startOffset
        }
    }
}
