import Foundation
import simd

/// Official Scalextric Advance (SCX 1:32 digital) physical constants in meters.
public enum SCXConstants {
    /// Standard 2-lane track width (156 mm).
    public static let trackWidth: Double = 0.156
    /// Half track width (78 mm).
    public static let halfTrackWidth: Double = trackWidth / 2.0
    /// Center-to-center spacing between Lane 1 and Lane 2 (78 mm).
    public static let laneSpacing: Double = 0.078
    /// Half lane spacing from track centerline to each slot (39 mm).
    public static let halfLaneSpacing: Double = laneSpacing / 2.0
    /// Pit lane lateral offset from main track centerline (117 mm right of center).
    public static let pitLaneOffset: Double = halfLaneSpacing + laneSpacing
    /// Track plastic deck thickness (10 mm).
    public static let deckThickness: Double = 0.010
    /// Slot groove width (3.2 mm).
    public static let slotWidth: Double = 0.0032
    /// Minimum vertical clearance required for a valid 1:32 car overpass (68 mm).
    public static let minOverpassClearance: Double = 0.068
    /// Standard elevation step per ramp straight (36 mm; two pieces = 72 mm).
    public static let rampStepHeight: Double = 0.036

    // Concentric curve centerline radii (meters):
    // R1 inner edge 58mm, center 136mm, outer 214mm
    // R2 inner edge 214mm, center 292mm, outer 370mm
    // R3 inner edge 370mm, center 448mm, outer 526mm
    // R4 inner edge 526mm, center 604mm, outer 682mm
    public static let radiusR1: Double = 0.136
    public static let radiusR2: Double = 0.292
    public static let radiusR3: Double = 0.448
    public static let radiusR4: Double = 0.604
}

public enum TrackCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case straights = "Straights"
    case curves = "Curves"
    case digital = "Advance Digital"
    case pitLane = "Pit Lane"
    case elevation = "Bridges & Ramps"

    public var id: String { rawValue }
}

public enum TrackGeometryShape: Codable, Hashable, Sendable {
    case straight(length: Double)
    case curve(radius: Double, angleDegrees: Double)
}

public enum DigitalFeature: String, Codable, Hashable, Sendable {
    case none
    case powerBase
    case bluetoothConnect
    case singleLaneChange
    case doubleLaneChange
    case curvedLaneChange
    case chicane
    case pitEntry
    case pitBox
    case pitExit
}

/// Catalog of authentic Scalextric Advance (SCX 1:32) track pieces.
public enum TrackPieceKind: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    // Straights
    case straight360
    case straight180
    case straight90

    // Curves
    case curveR1
    case curveR2
    case curveR3
    case curveR4

    // Advance Digital
    case powerBase
    case bluetoothTrack
    case laneChangeStraight
    case doubleLaneChange
    case laneChangeCurveR2
    case chicane

    // Pit Lane (Ref. E10291)
    case pitLaneEntry
    case pitLaneBox
    case pitLaneExit

    // Bridges / Ramps
    case bridgeRampUp
    case bridgeRampDown

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .straight360: return "Standard Straight"
        case .straight180: return "Half Straight"
        case .straight90: return "Quarter Straight"
        case .curveR1: return "Inner Curve R1 (45°)"
        case .curveR2: return "Standard Curve R2 (45°)"
        case .curveR3: return "Outer Curve R3 (22.5°)"
        case .curveR4: return "Super Outer R4 (22.5°)"
        case .powerBase: return "Advance Power Base"
        case .bluetoothTrack: return "Bluetooth Connect Track"
        case .laneChangeStraight: return "Lane Change Straight"
        case .doubleLaneChange: return "Double Lane Change (X)"
        case .laneChangeCurveR2: return "Curved Lane Change R2"
        case .chicane: return "Advance Chicane"
        case .pitLaneEntry: return "Pit Lane Entry"
        case .pitLaneBox: return "Pit Lane Refuel Box"
        case .pitLaneExit: return "Pit Lane Exit"
        case .bridgeRampUp: return "Bridge Ramp Up (+36mm)"
        case .bridgeRampDown: return "Bridge Ramp Down (-36mm)"
        }
    }

    public var shortCode: String {
        switch self {
        case .straight360: return "S360"
        case .straight180: return "S180"
        case .straight90: return "S90"
        case .curveR1: return "R1"
        case .curveR2: return "R2"
        case .curveR3: return "R3"
        case .curveR4: return "R4"
        case .powerBase: return "PWR"
        case .bluetoothTrack: return "BT"
        case .laneChangeStraight: return "LC1"
        case .doubleLaneChange: return "LCX"
        case .laneChangeCurveR2: return "LCR2"
        case .chicane: return "CHIC"
        case .pitLaneEntry: return "PIT-IN"
        case .pitLaneBox: return "PIT"
        case .pitLaneExit: return "PIT-OUT"
        case .bridgeRampUp: return "UP"
        case .bridgeRampDown: return "DN"
        }
    }

    /// Official SCX / Scalextric Advance catalog reference code where applicable.
    public var catalogRef: String {
        switch self {
        case .straight360: return "U10297"
        case .straight180: return "U10298"
        case .straight90: return "U10299"
        case .curveR1: return "U10293"
        case .curveR2: return "U10294"
        case .curveR3: return "U10295"
        case .curveR4: return "U10296"
        case .powerBase: return "E10289"
        case .bluetoothTrack: return "E10292"
        case .laneChangeStraight: return "E10287"
        case .doubleLaneChange: return "E10288"
        case .laneChangeCurveR2: return "E10290"
        case .chicane: return "U10301"
        case .pitLaneEntry: return "E10291-A"
        case .pitLaneBox: return "E10291-B"
        case .pitLaneExit: return "E10291-C"
        case .bridgeRampUp: return "U10297+"
        case .bridgeRampDown: return "U10297-"
        }
    }

    public var category: TrackCategory {
        switch self {
        case .straight360, .straight180, .straight90:
            return .straights
        case .curveR1, .curveR2, .curveR3, .curveR4:
            return .curves
        case .powerBase, .bluetoothTrack, .laneChangeStraight, .doubleLaneChange, .laneChangeCurveR2, .chicane:
            return .digital
        case .pitLaneEntry, .pitLaneBox, .pitLaneExit:
            return .pitLane
        case .bridgeRampUp, .bridgeRampDown:
            return .elevation
        }
    }

    public var shape: TrackGeometryShape {
        switch self {
        case .straight360, .powerBase, .bluetoothTrack, .laneChangeStraight,
             .chicane, .pitLaneEntry, .pitLaneBox, .pitLaneExit,
             .bridgeRampUp, .bridgeRampDown:
            return .straight(length: 0.360)
        case .doubleLaneChange:
            return .straight(length: 0.720)
        case .straight180:
            return .straight(length: 0.180)
        case .straight90:
            return .straight(length: 0.090)
        case .curveR1:
            return .curve(radius: SCXConstants.radiusR1, angleDegrees: 45.0)
        case .curveR2, .laneChangeCurveR2:
            return .curve(radius: SCXConstants.radiusR2, angleDegrees: 45.0)
        case .curveR3:
            return .curve(radius: SCXConstants.radiusR3, angleDegrees: 22.5)
        case .curveR4:
            return .curve(radius: SCXConstants.radiusR4, angleDegrees: 22.5)
        }
    }

    public var digitalFeature: DigitalFeature {
        switch self {
        case .powerBase: return .powerBase
        case .bluetoothTrack: return .bluetoothConnect
        case .laneChangeStraight: return .singleLaneChange
        case .doubleLaneChange: return .doubleLaneChange
        case .laneChangeCurveR2: return .curvedLaneChange
        case .chicane: return .chicane
        case .pitLaneEntry: return .pitEntry
        case .pitLaneBox: return .pitBox
        case .pitLaneExit: return .pitExit
        default: return .none
        }
    }

    /// Default vertical change in meters.
    public var defaultElevationDelta: Double {
        switch self {
        case .bridgeRampUp: return SCXConstants.rampStepHeight
        case .bridgeRampDown: return -SCXConstants.rampStepHeight
        default: return 0.0
        }
    }

    public var isCurve: Bool {
        if case .curve = shape { return true }
        return false
    }

    public var canFlip: Bool {
        isCurve || self == .laneChangeStraight
    }

    /// Centerline arc length in meters.
    public var centerLength: Double {
        switch shape {
        case .straight(let length):
            return length
        case .curve(let radius, let angleDegrees):
            return radius * angleDegrees * .pi / 180.0
        }
    }

    /// Physical description for palette cards.
    public var specSummary: String {
        switch shape {
        case .straight(let length):
            let mm = Int((length * 1000).rounded())
            if defaultElevationDelta > 0 {
                return "\(mm) mm • +\(Int((defaultElevationDelta * 1000).rounded())) mm"
            } else if defaultElevationDelta < 0 {
                return "\(mm) mm • \(Int((defaultElevationDelta * 1000).rounded())) mm"
            }
            return "\(mm) mm"
        case .curve(let radius, let angleDegrees):
            let rMM = Int((radius * 1000).rounded())
            let degStr = angleDegrees.truncatingRemainder(dividingBy: 1) == 0
                ? "\(Int(angleDegrees))°"
                : String(format: "%.1f°", angleDegrees)
            return "R\(rMM) mm • \(degStr)"
        }
    }
}
