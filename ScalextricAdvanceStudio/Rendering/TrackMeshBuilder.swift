import Foundation
import RealityKit
import simd
import TrackEngine

#if canImport(AppKit)
import AppKit
public typealias PlatformColor = NSColor
#elseif canImport(UIKit)
import UIKit
public typealias PlatformColor = UIColor
#endif

/// Low-level triangle mesh accumulator for generating crisp procedural RealityKit meshes.
struct ProceduralMeshAccumulator {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var indices: [UInt32] = []

    mutating func addQuad(
        _ a: SIMD3<Float>,
        _ b: SIMD3<Float>,
        _ c: SIMD3<Float>,
        _ d: SIMD3<Float>,
        normal: SIMD3<Float>? = nil
    ) {
        let computedNormal: SIMD3<Float>
        if let n = normal {
            computedNormal = simd_normalize(n)
        } else {
            let e1 = b - a
            let e2 = c - a
            let cross = simd_cross(e1, e2)
            let len = simd_length(cross)
            computedNormal = len > 1e-6 ? cross / len : SIMD3<Float>(0, 1, 0)
        }

        let base = UInt32(positions.count)
        positions.append(contentsOf: [a, b, c, d])
        normals.append(contentsOf: [computedNormal, computedNormal, computedNormal, computedNormal])
        indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
    }

    /// Adds a flat ribbon strip following a sequence of `(left, right)` edge pairs.
    mutating func addRibbon(leftPoints: [SIMD3<Float>], rightPoints: [SIMD3<Float>], upNormal: Bool = true) {
        let count = min(leftPoints.count, rightPoints.count)
        guard count >= 2 else { return }
        for i in 0..<(count - 1) {
            let l0 = leftPoints[i]
            let r0 = rightPoints[i]
            let l1 = leftPoints[i + 1]
            let r1 = rightPoints[i + 1]
            if upNormal {
                // CCW from +Y: l0 -> l1 -> r1 -> r0
                addQuad(l0, l1, r1, r0)
            } else {
                addQuad(l0, r0, r1, l1)
            }
        }
    }

    /// Adds a solid extruded 3D prism along `samples` with lateral bounds `[latMin, latMax]` and vertical bounds `[yBottom, yTop]`.
    mutating func addExtrudedStrip(
        samples: [TrackSample],
        latMin: (TrackSample) -> Double,
        latMax: (TrackSample) -> Double,
        yBottom: Double,
        yTop: Double
    ) {
        guard samples.count >= 2 else { return }

        var topL: [SIMD3<Float>] = []
        var topR: [SIMD3<Float>] = []
        var botL: [SIMD3<Float>] = []
        var botR: [SIMD3<Float>] = []

        for s in samples {
            let lMin = latMin(s)
            let lMax = latMax(s)
            topL.append(SIMD3<Float>(s.point(lateralOffset: lMin, verticalOffset: yTop)))
            topR.append(SIMD3<Float>(s.point(lateralOffset: lMax, verticalOffset: yTop)))
            botL.append(SIMD3<Float>(s.point(lateralOffset: lMin, verticalOffset: yBottom)))
            botR.append(SIMD3<Float>(s.point(lateralOffset: lMax, verticalOffset: yBottom)))
        }

        // Top & bottom faces
        addRibbon(leftPoints: topL, rightPoints: topR, upNormal: true)
        addRibbon(leftPoints: botL, rightPoints: botR, upNormal: false)

        // Left & right sidewalls
        for i in 0..<(samples.count - 1) {
            addQuad(botL[i], botL[i + 1], topL[i + 1], topL[i])
            addQuad(topR[i], topR[i + 1], botR[i + 1], botR[i])
        }

        // Start & end caps
        addQuad(botL[0], topL[0], topR[0], botR[0])
        let last = samples.count - 1
        addQuad(botR[last], topR[last], topL[last], botL[last])
    }

    @MainActor
    func buildMesh(name: String) -> MeshResource? {
        guard !positions.isEmpty, !indices.isEmpty else { return nil }
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }
}

/// Builds complete RealityKit 3D scene hierarchies for Scalextric Advance circuits.
@MainActor
public enum TrackMeshBuilder {

    // MARK: - Materials

    private static func makeMaterial(
        color: PlatformColor,
        roughness: Float = 0.7,
        metallic: Float = 0.05
    ) -> SimpleMaterial {
        var mat = SimpleMaterial(color: color, isMetallic: metallic > 0.5)
        mat.roughness = .float(roughness)
        mat.metallic = .float(metallic)
        return mat
    }

    private static func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> PlatformColor {
        PlatformColor(red: r, green: g, blue: b, alpha: a)
    }

    // MARK: - Full Circuit Entity

    /// Builds a centered 3D `Entity` containing all track pieces, bridge pillars, room footprint, and gap markers.
    public static func buildCircuitEntity(
        analysis: TrackAnalysis,
        room: RoomConstraints,
        selectedPieceID: UUID?,
        ghostPiece: (kind: TrackPieceKind, isFlipped: Bool)? = nil,
        showRoomBounds: Bool = true
    ) -> Entity {
        let root = Entity()
        root.name = "circuit_root"

        // Center circuit around origin in XZ so orbiting & AR placement are balanced
        let center = analysis.pieces.isEmpty ? SIMD2<Double>(0, 0) : analysis.bounds.centerXZ
        let trackContainer = Entity()
        trackContainer.name = "track_pieces"
        trackContainer.position = SIMD3<Float>(Float(-center.x), 0, Float(-center.y))
        root.addChild(trackContainer)

        // Room / Table footprint plane
        if showRoomBounds {
            let roomEntity = buildRoomBoundsEntity(
                room: room,
                fits: checkFits(bounds: analysis.bounds, room: room)
            )
            root.addChild(roomEntity)
        }

        // Build each track piece
        for piece in analysis.pieces {
            let isSelected = (piece.id == selectedPieceID)
            let pieceEntity = buildPieceEntity(piece: piece, isSelected: isSelected)
            trackContainer.addChild(pieceEntity)

            // Automatic bridge support pillars for elevated pieces
            let midY = piece.midPose.y
            if midY > 0.014 {
                let pillar = buildBridgePillar(at: piece.midPose)
                trackContainer.addChild(pillar)
            }
        }

        // Optional ghost preview of next piece to be placed
        if let ghost = ghostPiece {
            let startPose = analysis.pieces.last?.endPose ?? TrackPose()
            let ghostEntity = buildGhostPieceEntity(
                kind: ghost.kind,
                startPose: startPose,
                isFlipped: ghost.isFlipped
            )
            trackContainer.addChild(ghostEntity)
        }

        // Gap indicator line if layout is open
        if let last = analysis.pieces.last, analysis.closure.status != .closed, analysis.pieces.count >= 2 {
            let gapEntity = buildGapIndicator(from: last.endPose.positionFloat, to: SIMD3<Float>(0, 0, 0), status: analysis.closure.status)
            trackContainer.addChild(gapEntity)
        }

        // Highlight any collision crossings in red
        for crossing in analysis.overpasses where !crossing.isValidOverpass {
            let marker = ModelEntity(
                mesh: .generateSphere(radius: 0.045),
                materials: [makeMaterial(color: rgba(0.95, 0.15, 0.15, 0.85), roughness: 0.3, metallic: 0.1)]
            )
            marker.position = SIMD3<Float>(crossing.location) + SIMD3<Float>(0, 0.04, 0)
            trackContainer.addChild(marker)
        }

        return root
    }

    private static func checkFits(bounds: TrackBounds, room: RoomConstraints) -> Bool {
        let normal = bounds.width <= room.widthMeters + 0.005 && bounds.depth <= room.depthMeters + 0.005
        let rotated = bounds.depth <= room.widthMeters + 0.005 && bounds.width <= room.depthMeters + 0.005
        return normal || rotated
    }

    // MARK: - Single Track Piece

    private static func buildPieceEntity(piece: ComputedPiece, isSelected: Bool) -> Entity {
        let container = Entity()
        container.name = "piece:\(piece.id.uuidString)"

        let samples = TrackGeometry.sampleSeries(
            kind: piece.kind,
            startPose: piece.startPose,
            isFlipped: piece.isFlipped,
            elevationDelta: piece.elevationDelta,
            segments: piece.kind.isCurve ? 18 : 10
        )

        let thickness = SCXConstants.deckThickness

        // 1. Main asphalt roadbed deck
        var roadAcc = ProceduralMeshAccumulator()
        roadAcc.addExtrudedStrip(
            samples: samples,
            latMin: { -$0.leftHalfWidth },
            latMax: { $0.rightHalfWidth },
            yBottom: 0.0,
            yTop: thickness
        )

        let asphaltColor = isSelected
            ? rgba(0.16, 0.36, 0.52, 1.0)
            : rgba(0.15, 0.16, 0.18, 1.0)
        if let roadMesh = roadAcc.buildMesh(name: "road_\(piece.index)") {
            let roadModel = ModelEntity(
                mesh: roadMesh,
                materials: [makeMaterial(color: asphaltColor, roughness: 0.82, metallic: 0.04)]
            )
            roadModel.name = "piece:\(piece.id.uuidString)"
            roadModel.generateCollisionShapes(recursive: false)
            container.addChild(roadModel)
        }

        // 2. Lane slots + metallic SCX conductor rails
        var slotAcc = ProceduralMeshAccumulator()
        var railAcc = ProceduralMeshAccumulator()
        let railOffset: Double = 0.0055
        let railHalfW: Double = 0.0018
        let slotHalfW: Double = 0.0018
        let topY = thickness

        let laneOffsets: [Double] = [-SCXConstants.halfLaneSpacing, SCXConstants.halfLaneSpacing]
        for laneX in laneOffsets {
            slotAcc.addExtrudedStrip(
                samples: samples,
                latMin: { _ in laneX - slotHalfW },
                latMax: { _ in laneX + slotHalfW },
                yBottom: topY - 0.0005,
                yTop: topY + 0.0005
            )
            for sign in [-1.0, 1.0] {
                let rx = laneX + sign * railOffset
                railAcc.addExtrudedStrip(
                    samples: samples,
                    latMin: { _ in rx - railHalfW },
                    latMax: { _ in rx + railHalfW },
                    yBottom: topY,
                    yTop: topY + 0.0009
                )
            }
        }

        // Pit lane third slot on pit pieces
        if piece.kind == .pitLaneBox || piece.kind == .pitLaneEntry || piece.kind == .pitLaneExit {
            var pitSlotL: [SIMD3<Float>] = []
            var pitSlotR: [SIMD3<Float>] = []
            for s in samples {
                let lat = TrackGeometry.laneLateralOffset(
                    kind: piece.kind,
                    isFlipped: piece.isFlipped,
                    fromLane: 1,
                    switchLane: false,
                    enterPit: true,
                    t: s.t
                )
                pitSlotL.append(SIMD3<Float>(s.point(lateralOffset: lat - 0.003, verticalOffset: topY + 0.0009)))
                pitSlotR.append(SIMD3<Float>(s.point(lateralOffset: lat + 0.003, verticalOffset: topY + 0.0009)))
            }
            slotAcc.addRibbon(leftPoints: pitSlotL, rightPoints: pitSlotR, upNormal: true)
        }

        if let slotMesh = slotAcc.buildMesh(name: "slot_\(piece.index)") {
            container.addChild(ModelEntity(
                mesh: slotMesh,
                materials: [makeMaterial(color: rgba(0.03, 0.03, 0.04, 1.0), roughness: 0.9, metallic: 0.0)]
            ))
        }
        if let railMesh = railAcc.buildMesh(name: "rail_\(piece.index)") {
            container.addChild(ModelEntity(
                mesh: railMesh,
                materials: [makeMaterial(color: rgba(0.76, 0.78, 0.82, 1.0), roughness: 0.25, metallic: 0.88)]
            ))
        }

        // 3. Center white dashed lane divider & outer white edge lines
        addLanePaintMarkings(to: container, samples: samples, topY: topY)

        // 4. Red/white FIA apex curbs on curves
        if piece.kind.isCurve {
            addCurveCurbs(to: container, samples: samples, topY: topY)
        }

        // 5. Scalextric Advance Digital Feature details
        addDigitalFeatureDetails(to: container, piece: piece, samples: samples, topY: topY)

        // 6. Selection outline glow bars
        if isSelected {
            var rimAcc = ProceduralMeshAccumulator()
            rimAcc.addExtrudedStrip(
                samples: samples,
                latMin: { -$0.leftHalfWidth - 0.005 },
                latMax: { -$0.leftHalfWidth },
                yBottom: 0.0,
                yTop: topY + 0.003
            )
            rimAcc.addExtrudedStrip(
                samples: samples,
                latMin: { $0.rightHalfWidth },
                latMax: { $0.rightHalfWidth + 0.005 },
                yBottom: 0.0,
                yTop: topY + 0.003
            )
            if let rimMesh = rimAcc.buildMesh(name: "sel_\(piece.index)") {
                container.addChild(ModelEntity(
                    mesh: rimMesh,
                    materials: [makeMaterial(color: rgba(0.15, 0.78, 1.0, 1.0), roughness: 0.2, metallic: 0.2)]
                ))
            }
        }

        return container
    }

    private static func addLanePaintMarkings(to container: Entity, samples: [TrackSample], topY: Double) {
        var whiteAcc = ProceduralMeshAccumulator()
        // Outer thin white track limits
        for side in [-1.0, 1.0] {
            let edge = side * (SCXConstants.halfTrackWidth - 0.007)
            whiteAcc.addExtrudedStrip(
                samples: samples,
                latMin: { _ in edge - 0.002 },
                latMax: { _ in edge + 0.002 },
                yBottom: topY,
                yTop: topY + 0.0007
            )
        }

        // Center dashed line
        for i in stride(from: 0, to: samples.count - 1, by: 2) {
            let seg = [samples[i], samples[min(i + 1, samples.count - 1)]]
            whiteAcc.addExtrudedStrip(
                samples: seg,
                latMin: { _ in -0.0022 },
                latMax: { _ in 0.0022 },
                yBottom: topY,
                yTop: topY + 0.0007
            )
        }

        if let mesh = whiteAcc.buildMesh(name: "paint") {
            container.addChild(ModelEntity(
                mesh: mesh,
                materials: [makeMaterial(color: rgba(0.92, 0.93, 0.95, 1.0), roughness: 0.5, metallic: 0.0)]
            ))
        }
    }

    private static func addCurveCurbs(to container: Entity, samples: [TrackSample], topY: Double) {
        var redAcc = ProceduralMeshAccumulator()
        var whiteAcc = ProceduralMeshAccumulator()

        for i in 0..<(samples.count - 1) {
            let seg = [samples[i], samples[i + 1]]
            let isRed = (i % 2 == 0)
            // Inner & outer curb stripes
            if isRed {
                redAcc.addExtrudedStrip(samples: seg, latMin: { -$0.leftHalfWidth - 0.010 }, latMax: { -$0.leftHalfWidth }, yBottom: 0.002, yTop: topY + 0.0025)
                redAcc.addExtrudedStrip(samples: seg, latMin: { $0.rightHalfWidth }, latMax: { $0.rightHalfWidth + 0.010 }, yBottom: 0.002, yTop: topY + 0.0025)
            } else {
                whiteAcc.addExtrudedStrip(samples: seg, latMin: { -$0.leftHalfWidth - 0.010 }, latMax: { -$0.leftHalfWidth }, yBottom: 0.002, yTop: topY + 0.0025)
                whiteAcc.addExtrudedStrip(samples: seg, latMin: { $0.rightHalfWidth }, latMax: { $0.rightHalfWidth + 0.010 }, yBottom: 0.002, yTop: topY + 0.0025)
            }
        }

        if let rMesh = redAcc.buildMesh(name: "curb_red") {
            container.addChild(ModelEntity(mesh: rMesh, materials: [makeMaterial(color: rgba(0.86, 0.14, 0.14, 1.0), roughness: 0.55)]))
        }
        if let wMesh = whiteAcc.buildMesh(name: "curb_white") {
            container.addChild(ModelEntity(mesh: wMesh, materials: [makeMaterial(color: rgba(0.96, 0.96, 0.96, 1.0), roughness: 0.55)]))
        }
    }

    private static func addDigitalFeatureDetails(to container: Entity, piece: ComputedPiece, samples: [TrackSample], topY: Double) {
        let mid = samples[samples.count / 2]

        switch piece.kind {
        case .powerBase:
            // Checkered Start/Finish bar + Advance red accent pod
            let bar = ModelEntity(
                mesh: .generateBox(size: [0.024, 0.002, Float(SCXConstants.trackWidth - 0.012)]),
                materials: [makeMaterial(color: rgba(0.97, 0.97, 0.97, 1.0), roughness: 0.4)]
            )
            bar.position = SIMD3<Float>(mid.point(lateralOffset: 0, verticalOffset: topY + 0.0012))
            bar.orientation = simd_quatf(angle: Float(-mid.heading), axis: [0, 1, 0])
            container.addChild(bar)

            // Side Power Pod
            let pod = ModelEntity(
                mesh: .generateBox(size: [0.16, 0.024, 0.055], cornerRadius: 0.004),
                materials: [makeMaterial(color: rgba(0.85, 0.12, 0.15, 1.0), roughness: 0.35, metallic: 0.15)]
            )
            pod.position = SIMD3<Float>(mid.point(lateralOffset: -(SCXConstants.halfTrackWidth + 0.032), verticalOffset: 0.012))
            pod.orientation = simd_quatf(angle: Float(-mid.heading), axis: [0, 1, 0])
            container.addChild(pod)

        case .bluetoothTrack:
            // Electric blue Advance Bluetooth telemetry strip & wireless pod
            let strip = ModelEntity(
                mesh: .generateBox(size: [0.032, 0.002, Float(SCXConstants.trackWidth - 0.016)]),
                materials: [makeMaterial(color: rgba(0.08, 0.52, 0.98, 1.0), roughness: 0.25, metallic: 0.2)]
            )
            strip.position = SIMD3<Float>(mid.point(lateralOffset: 0, verticalOffset: topY + 0.0012))
            strip.orientation = simd_quatf(angle: Float(-mid.heading), axis: [0, 1, 0])
            container.addChild(strip)

            let btPod = ModelEntity(
                mesh: .generateBox(size: [0.09, 0.022, 0.042], cornerRadius: 0.005),
                materials: [makeMaterial(color: rgba(0.05, 0.42, 0.92, 1.0), roughness: 0.25, metallic: 0.3)]
            )
            btPod.position = SIMD3<Float>(mid.point(lateralOffset: SCXConstants.halfTrackWidth + 0.024, verticalOffset: 0.011))
            btPod.orientation = simd_quatf(angle: Float(-mid.heading), axis: [0, 1, 0])
            container.addChild(btPod)

        case .laneChangeStraight, .doubleLaneChange, .laneChangeCurveR2:
            // Bright amber/orange digital crossover lanes
            var crossAcc = ProceduralMeshAccumulator()
            let pairs: [(Int, Bool)] = {
                if piece.kind == .laneChangeStraight {
                    return piece.isFlipped ? [(1, true)] : [(0, true)]
                }
                return [(0, true), (1, true)]
            }()

            for (fromLane, doSwitch) in pairs {
                var leftPts: [SIMD3<Float>] = []
                var rightPts: [SIMD3<Float>] = []
                for s in samples {
                    let lat = TrackGeometry.laneLateralOffset(
                        kind: piece.kind,
                        isFlipped: piece.isFlipped,
                        fromLane: fromLane,
                        switchLane: doSwitch,
                        enterPit: false,
                        t: s.t
                    )
                    leftPts.append(SIMD3<Float>(s.point(lateralOffset: lat - 0.005, verticalOffset: topY + 0.0014)))
                    rightPts.append(SIMD3<Float>(s.point(lateralOffset: lat + 0.005, verticalOffset: topY + 0.0014)))
                }
                crossAcc.addRibbon(leftPoints: leftPts, rightPoints: rightPts, upNormal: true)
            }

            if let mesh = crossAcc.buildMesh(name: "lc_\(piece.index)") {
                container.addChild(ModelEntity(
                    mesh: mesh,
                    materials: [makeMaterial(color: rgba(1.0, 0.62, 0.06, 1.0), roughness: 0.3, metallic: 0.15)]
                ))
            }

        case .pitLaneEntry, .pitLaneBox, .pitLaneExit:
            // Yellow pit lane divider line & green refueling pad
            var yellowAcc = ProceduralMeshAccumulator()
            yellowAcc.addExtrudedStrip(
                samples: samples,
                latMin: { _ in SCXConstants.halfTrackWidth - 0.004 },
                latMax: { _ in SCXConstants.halfTrackWidth + 0.004 },
                yBottom: topY,
                yTop: topY + 0.0012
            )
            if let yMesh = yellowAcc.buildMesh(name: "pit_line_\(piece.index)") {
                container.addChild(ModelEntity(
                    mesh: yMesh,
                    materials: [makeMaterial(color: rgba(0.98, 0.82, 0.08, 1.0), roughness: 0.4)]
                ))
            }
            if piece.kind == .pitLaneBox {
                // Pit garage wall on outer right side
                let wall = ModelEntity(
                    mesh: .generateBox(size: [0.32, 0.042, 0.014], cornerRadius: 0.002),
                    materials: [makeMaterial(color: rgba(0.12, 0.68, 0.38, 1.0), roughness: 0.45)]
                )
                wall.position = SIMD3<Float>(mid.point(lateralOffset: SCXConstants.halfTrackWidth + SCXConstants.laneSpacing + 0.010, verticalOffset: 0.021))
                wall.orientation = simd_quatf(angle: Float(-mid.heading), axis: [0, 1, 0])
                container.addChild(wall)
            }

        case .chicane:
            // Yellow hazard chevrons on sides
            let box = ModelEntity(
                mesh: .generateBox(size: [0.16, 0.0025, 0.014]),
                materials: [makeMaterial(color: rgba(0.98, 0.80, 0.05, 1.0), roughness: 0.4)]
            )
            box.position = SIMD3<Float>(mid.point(lateralOffset: 0, verticalOffset: topY + 0.0012))
            box.orientation = simd_quatf(angle: Float(-mid.heading), axis: [0, 1, 0])
            container.addChild(box)

        default:
            break
        }
    }

    // MARK: - Bridge Pillars, Room Bounds, Ghost Piece & Gap Indicator

    private static func buildBridgePillar(at pose: TrackPose) -> Entity {
        let holder = Entity()
        let h = max(Float(pose.y), 0.01)
        let pillarMat = makeMaterial(color: rgba(0.45, 0.48, 0.52, 1.0), roughness: 0.5, metallic: 0.25)

        // Two vertical support legs on left/right outer edges + crossbeam
        let legOffset = Float(SCXConstants.halfTrackWidth - 0.012)
        for sign: Float in [-1, 1] {
            let leg = ModelEntity(mesh: .generateBox(size: [0.018, h, 0.018], cornerRadius: 0.002), materials: [pillarMat])
            leg.position = [0, h / 2.0, sign * legOffset]
            holder.addChild(leg)
        }
        let beam = ModelEntity(mesh: .generateBox(size: [0.022, 0.010, Float(SCXConstants.trackWidth)], cornerRadius: 0.002), materials: [pillarMat])
        beam.position = [0, h - 0.005, 0]
        holder.addChild(beam)

        holder.position = [Float(pose.x), 0, Float(pose.z)]
        holder.orientation = simd_quatf(angle: Float(-pose.heading), axis: [0, 1, 0])
        return holder
    }

    private static func buildRoomBoundsEntity(room: RoomConstraints, fits: Bool) -> Entity {
        let group = Entity()
        let w = Float(room.widthMeters)
        let d = Float(room.depthMeters)

        // Subtle matte tabletop/floor pad
        let pad = ModelEntity(
            mesh: .generatePlane(width: w, depth: d),
            materials: [makeMaterial(color: rgba(0.11, 0.13, 0.16, 0.85), roughness: 0.95, metallic: 0.0)]
        )
        pad.position = [0, -0.003, 0]
        group.addChild(pad)

        // Perimeter border rails (green if layout fits, orange if exceeding)
        let borderColor = fits ? rgba(0.18, 0.78, 0.48, 0.9) : rgba(0.96, 0.48, 0.12, 0.95)
        let borderMat = makeMaterial(color: borderColor, roughness: 0.4)
        let t: Float = 0.014

        let north = ModelEntity(mesh: .generateBox(size: [w + t, 0.004, t]), materials: [borderMat])
        north.position = [0, -0.001, -d / 2]
        let south = ModelEntity(mesh: .generateBox(size: [w + t, 0.004, t]), materials: [borderMat])
        south.position = [0, -0.001, d / 2]
        let west = ModelEntity(mesh: .generateBox(size: [t, 0.004, d]), materials: [borderMat])
        west.position = [-w / 2, -0.001, 0]
        let east = ModelEntity(mesh: .generateBox(size: [t, 0.004, d]), materials: [borderMat])
        east.position = [w / 2, -0.001, 0]

        group.addChild(north)
        group.addChild(south)
        group.addChild(west)
        group.addChild(east)

        // Subtle 0.5m grid lines
        let gridMat = makeMaterial(color: rgba(0.24, 0.27, 0.32, 0.65), roughness: 0.9)
        let step: Float = 0.5
        var x = -w / 2 + step
        while x < w / 2 - 0.05 {
            let line = ModelEntity(mesh: .generateBox(size: [0.004, 0.001, d]), materials: [gridMat])
            line.position = [x, -0.002, 0]
            group.addChild(line)
            x += step
        }
        var z = -d / 2 + step
        while z < d / 2 - 0.05 {
            let line = ModelEntity(mesh: .generateBox(size: [w, 0.001, 0.004]), materials: [gridMat])
            line.position = [0, -0.002, z]
            group.addChild(line)
            z += step
        }

        return group
    }

    private static func buildGhostPieceEntity(kind: TrackPieceKind, startPose: TrackPose, isFlipped: Bool) -> Entity {
        let samples = TrackGeometry.sampleSeries(
            kind: kind,
            startPose: startPose,
            isFlipped: isFlipped,
            elevationDelta: kind.defaultElevationDelta,
            segments: kind.isCurve ? 14 : 6
        )
        var acc = ProceduralMeshAccumulator()
        acc.addExtrudedStrip(
            samples: samples,
            latMin: { -$0.leftHalfWidth },
            latMax: { $0.rightHalfWidth },
            yBottom: 0.001,
            yTop: SCXConstants.deckThickness + 0.002
        )
        guard let mesh = acc.buildMesh(name: "ghost") else { return Entity() }
        return ModelEntity(
            mesh: mesh,
            materials: [makeMaterial(color: rgba(0.16, 0.78, 1.0, 0.38), roughness: 0.3, metallic: 0.1)]
        )
    }

    private static func buildGapIndicator(from a: SIMD3<Float>, to b: SIMD3<Float>, status: LoopClosureStatus) -> Entity {
        let delta = b - a
        let dist = simd_length(delta)
        guard dist > 0.005 else { return Entity() }

        let color: PlatformColor = (status == .closeable)
            ? rgba(0.98, 0.78, 0.12, 0.9)
            : rgba(0.95, 0.32, 0.28, 0.75)

        let rod = ModelEntity(
            mesh: .generateBox(size: [dist, 0.008, 0.012], cornerRadius: 0.003),
            materials: [makeMaterial(color: color, roughness: 0.3)]
        )
        rod.position = (a + b) * 0.5 + [0, 0.016, 0]
        let yaw = atan2(delta.z, delta.x)
        rod.orientation = simd_quatf(angle: -yaw, axis: [0, 1, 0])
        return rod
    }

    // MARK: - Stylized 1:32 GT Slot Cars

    public static func buildSlotCarEntity(name: String, primaryColor: PlatformColor) -> Entity {
        let car = Entity()
        car.name = name

        // 1:32 GT dimensions: ~142mm long (X), 60mm wide (Z), 38mm tall (Y)
        let bodyMat = makeMaterial(color: primaryColor, roughness: 0.22, metallic: 0.45)
        let glassMat = makeMaterial(color: rgba(0.08, 0.12, 0.18, 0.95), roughness: 0.1, metallic: 0.8)
        let darkMat = makeMaterial(color: rgba(0.08, 0.08, 0.09, 1.0), roughness: 0.85, metallic: 0.05)
        let lightMat = makeMaterial(color: rgba(1.0, 0.96, 0.75, 1.0), roughness: 0.1, metallic: 0.0)
        let brakeMat = makeMaterial(color: rgba(0.98, 0.12, 0.10, 1.0), roughness: 0.2, metallic: 0.0)

        let chassis = ModelEntity(mesh: .generateBox(size: [0.142, 0.018, 0.058], cornerRadius: 0.006), materials: [bodyMat])
        chassis.position = [0, 0.014, 0]
        car.addChild(chassis)

        let cabin = ModelEntity(mesh: .generateBox(size: [0.064, 0.016, 0.044], cornerRadius: 0.006), materials: [glassMat])
        cabin.position = [-0.006, 0.029, 0]
        car.addChild(cabin)

        // Rear GT wing
        let wing = ModelEntity(mesh: .generateBox(size: [0.016, 0.004, 0.062], cornerRadius: 0.001), materials: [darkMat])
        wing.position = [-0.064, 0.032, 0]
        car.addChild(wing)

        // Headlights & tail strip
        for side: Float in [-0.020, 0.020] {
            let hl = ModelEntity(mesh: .generateBox(size: [0.006, 0.006, 0.012]), materials: [lightMat])
            hl.position = [0.070, 0.015, side]
            car.addChild(hl)
        }
        let tail = ModelEntity(mesh: .generateBox(size: [0.005, 0.006, 0.046]), materials: [brakeMat])
        tail.position = [-0.070, 0.016, 0]
        car.addChild(tail)

        // Four wheels
        for x: Float in [-0.044, 0.044] {
            for z: Float in [-0.029, 0.029] {
                let wheel = ModelEntity(mesh: .generateBox(size: [0.022, 0.022, 0.010], cornerRadius: 0.005), materials: [darkMat])
                wheel.position = [x, 0.011, z]
                car.addChild(wheel)
            }
        }

        return car
    }
}
