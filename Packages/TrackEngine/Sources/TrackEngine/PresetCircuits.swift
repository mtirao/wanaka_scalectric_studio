import Foundation

/// Curated Scalextric Advance preset circuits with exact geometric closure.
public enum PresetCircuits {
    public struct Preset: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let subtitle: String
        public let layout: TrackLayout
    }

    public static let all: [Preset] = [
        advanceGPOverpass,
        classicAdvanceOval,
        technicalClubGP
    ]

    /// 3D Overpass Figure-8 inspired GP circuit with 72 mm bridge, Pit Lane, Lane Changers & Bluetooth track.
    /// Closes with 0.000 mm geometric error.
    public static let advanceGPOverpass: Preset = {
        var p: [PlacedPiece] = []

        // Main start/finish straight (+X, 5 x 360 = 1800 mm)
        p.append(.init(kind: .powerBase))
        p.append(.init(kind: .straight360))
        p.append(.init(kind: .straight360)) // Bridge crosses cleanly above this piece!
        p.append(.init(kind: .laneChangeStraight))
        p.append(.init(kind: .straight360))

        // Turn 1-2: 90° Left (2 x R2) -> heading -Z
        p.append(.init(kind: .curveR2, isFlipped: true))
        p.append(.init(kind: .curveR2, isFlipped: true))

        // North short straight (-Z, 2 x 360 = 720 mm)
        p.append(.init(kind: .bluetoothTrack))
        p.append(.init(kind: .straight360))

        // Turn 3-4: 90° Left (2 x R2) -> heading -X
        p.append(.init(kind: .curveR2, isFlipped: true))
        p.append(.init(kind: .curveR2, isFlipped: true))

        // Upper back straight (-X, 2 x 360 = 720 mm)
        p.append(.init(kind: .laneChangeStraight, isFlipped: true))
        p.append(.init(kind: .straight360))

        // Turn 5-6: 90° Left (2 x R2) -> heading +Z
        p.append(.init(kind: .curveR2, isFlipped: true))
        p.append(.init(kind: .curveR2, isFlipped: true))

        // Elevated Bridge Overpass (+Z, 5 x 360 = 1800 mm, peaks at +72 mm over main straight!)
        p.append(.init(kind: .bridgeRampUp))
        p.append(.init(kind: .bridgeRampUp))
        p.append(.init(kind: .straight360))
        p.append(.init(kind: .bridgeRampDown))
        p.append(.init(kind: .bridgeRampDown))

        // Turn 7-8: 90° Left (2 x R2) -> heading +X
        p.append(.init(kind: .curveR2, isFlipped: true))
        p.append(.init(kind: .curveR2, isFlipped: true))

        // Hairpin East: 180° Right (4 x R2) -> heading -X
        p.append(.init(kind: .curveR2, isFlipped: false))
        p.append(.init(kind: .laneChangeCurveR2, isFlipped: false))
        p.append(.init(kind: .curveR2, isFlipped: false))
        p.append(.init(kind: .curveR2, isFlipped: false))

        // South Pit Lane Straight (-X, 4 x 360 = 1440 mm)
        p.append(.init(kind: .pitLaneEntry))
        p.append(.init(kind: .pitLaneBox))
        p.append(.init(kind: .pitLaneExit))
        p.append(.init(kind: .straight360))

        // Turn 9-10: 90° Right (2 x R2) -> heading -Z
        p.append(.init(kind: .curveR2, isFlipped: false))
        p.append(.init(kind: .curveR2, isFlipped: false))

        // West straight (-Z, 3 x 360 = 1080 mm)
        p.append(.init(kind: .straight360))
        p.append(.init(kind: .chicane))
        p.append(.init(kind: .straight360))

        // Final corner: 90° Right (2 x R2) -> heading +X
        p.append(.init(kind: .curveR2, isFlipped: false))
        p.append(.init(kind: .curveR2, isFlipped: false))

        // Final sprint to Start/Finish (+X, 360 mm)
        p.append(.init(kind: .straight360))

        return Preset(
            id: "advance-gp-overpass",
            title: "Advance GP Overpass",
            subtitle: "3D 72mm bridge, Pit Lane, BT track & 3 lane changers",
            layout: TrackLayout(
                name: "Advance GP Overpass",
                pieces: p,
                room: RoomConstraints(widthMeters: 3.2, depthMeters: 3.2)
            )
        )
    }()

    /// Compact starter-box oval ideal for living-room table testing.
    public static let classicAdvanceOval: Preset = {
        let p: [PlacedPiece] = [
            .init(kind: .powerBase),
            .init(kind: .laneChangeStraight),
            .init(kind: .bluetoothTrack),
            .init(kind: .curveR2),
            .init(kind: .curveR2),
            .init(kind: .curveR2),
            .init(kind: .curveR2),
            .init(kind: .straight360),
            .init(kind: .laneChangeStraight, isFlipped: true),
            .init(kind: .straight360),
            .init(kind: .curveR2),
            .init(kind: .curveR2),
            .init(kind: .curveR2),
            .init(kind: .curveR2)
        ]
        return Preset(
            id: "classic-advance-oval",
            title: "Starter Set Oval",
            subtitle: "Compact 1.8m × 0.8m loop with dual lane changers",
            layout: TrackLayout(
                name: "Starter Set Oval",
                pieces: p,
                room: RoomConstraints(widthMeters: 2.2, depthMeters: 1.2)
            )
        )
    }()

    /// Wide technical club circuit using R2 + R3 sweeping curves, Double Lane Change X, and Pit Lane.
    public static let technicalClubGP: Preset = {
        var p: [PlacedPiece] = []
        // Main straight (+X, 4 x 360 = 1440 mm)
        p.append(.init(kind: .powerBase))
        p.append(.init(kind: .doubleLaneChange)) // 720 mm
        p.append(.init(kind: .bluetoothTrack))

        // Sweeping 180° R3 outer curve (8 x 22.5° = 180°, diameter 2*448 = 896 mm)
        for _ in 0..<8 { p.append(.init(kind: .curveR3, isFlipped: false)) }

        // Back straight with Pit Lane (-X, 4 x 360 = 1440 mm)
        p.append(.init(kind: .pitLaneEntry))
        p.append(.init(kind: .pitLaneBox))
        p.append(.init(kind: .pitLaneExit))
        p.append(.init(kind: .straight360))

        // Sweeping 180° R3 return (8 x 22.5° = 180°)
        for _ in 0..<8 { p.append(.init(kind: .curveR3, isFlipped: false)) }

        return Preset(
            id: "technical-club-gp",
            title: "Club High-Speed R3",
            subtitle: "Sweeping R3 corners, Double X-Changer & Pit Lane",
            layout: TrackLayout(
                name: "Club High-Speed R3",
                pieces: p,
                room: RoomConstraints(widthMeters: 2.8, depthMeters: 1.4)
            )
        )
    }()
}

/// Starter kits & personal track inventory helper for Bill of Materials diffing.
public struct TrackInventory: Codable, Hashable, Sendable {
    public var ownedCounts: [TrackPieceKind: Int]

    public init(ownedCounts: [TrackPieceKind: Int] = Self.starterBoxDefault) {
        self.ownedCounts = ownedCounts
    }

    public static let starterBoxDefault: [TrackPieceKind: Int] = [
        .powerBase: 1,
        .bluetoothTrack: 1,
        .laneChangeStraight: 2,
        .straight360: 8,
        .straight180: 2,
        .curveR2: 12,
        .pitLaneEntry: 1,
        .pitLaneBox: 1,
        .pitLaneExit: 1,
        .bridgeRampUp: 2,
        .bridgeRampDown: 2
    ]

    public func missingCount(for kind: TrackPieceKind, required: Int) -> Int {
        max(0, required - (ownedCounts[kind] ?? 0))
    }
}
