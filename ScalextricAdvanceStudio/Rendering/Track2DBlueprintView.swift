import SwiftUI
import TrackEngine

/// Crisp top-down 2D CAD Blueprint view with metric grid, room footprint, lane slots,
/// digital markings, elevation tags, and tap-to-select piece hit-testing.
struct Track2DBlueprintView: View {
    @Bindable var store: StudioStore

    @State private var zoom: CGFloat = 1.0
    @State private var pan: CGSize = .zero
    @State private var dragStartPan: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                Canvas { ctx, size in
                    let transform = makeTransform(canvasSize: size)

                    // 1. Subtle blueprint background & 0.5m metric grid
                    drawGrid(ctx: &ctx, size: size, transform: transform)

                    // 2. Room / Table bounds rectangle
                    if store.showRoomBounds {
                        drawRoomBounds(ctx: &ctx, transform: transform)
                    }

                    // 3. Track pieces sorted by elevation so bridges draw cleanly ON TOP
                    let sortedPieces = store.analysis.pieces.sorted { $0.midPose.y < $1.midPose.y }
                    for piece in sortedPieces {
                        drawPiece(ctx: &ctx, piece: piece, isSelected: piece.id == store.selectedPieceID, transform: transform)
                    }

                    // 4. Ghost preview piece
                    if store.showGhostPreview && store.analysis.closure.status != .closed {
                        let startPose = store.analysis.pieces.last?.endPose ?? TrackPose()
                        drawGhostPiece(ctx: &ctx, kind: store.activeCatalogKind, startPose: startPose, isFlipped: store.flipNewPieces, transform: transform)
                    }

                    // 5. Loop closure gap dashed line
                    if let last = store.analysis.pieces.last, store.analysis.closure.status != .closed, store.analysis.pieces.count >= 2 {
                        let p1 = transform.toScreen(x: last.endPose.x, z: last.endPose.z)
                        let p2 = transform.toScreen(x: 0, z: 0)
                        var gapPath = Path()
                        gapPath.move(to: p1)
                        gapPath.addLine(to: p2)
                        let color: Color = (store.analysis.closure.status == .closeable) ? .yellow : .red
                        ctx.stroke(gapPath, with: .color(color.opacity(0.85)), style: StrokeStyle(lineWidth: 2.5, dash: [6, 5]))
                    }
                }
                .background(Color(red: 0.07, green: 0.10, blue: 0.15))
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            let transform = makeTransform(canvasSize: geo.size)
                            selectPiece(near: value.location, transform: transform)
                        }
                )
                .gesture(
                    DragGesture(minimumDistance: 3)
                        .onChanged { value in
                            pan = CGSize(
                                width: dragStartPan.width + value.translation.width,
                                height: dragStartPan.height + value.translation.height
                            )
                        }
                        .onEnded { _ in
                            dragStartPan = pan
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            zoom = min(max(value.magnification, 0.35), 4.0)
                        }
                )

                // Zoom / Fit Controls
                HStack(spacing: 6) {
                    Button { zoom = min(zoom * 1.25, 4.0) } label: { Image(systemName: "plus.magnifyingglass") }
                        .buttonStyle(.bordered).controlSize(.small)
                    Button { zoom = max(zoom * 0.8, 0.35) } label: { Image(systemName: "minus.magnifyingglass") }
                        .buttonStyle(.bordered).controlSize(.small)
                    Button {
                        zoom = 1.0
                        pan = .zero
                        dragStartPan = .zero
                    } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                        .buttonStyle(.bordered).controlSize(.small)
                        .help("Fit Circuit")
                }
                .padding(10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding(14)
            }
        }
    }

    private struct BlueprintTransform {
        let scale: CGFloat
        let centerWorldX: Double
        let centerWorldZ: Double
        let canvasCenter: CGPoint

        func toScreen(x: Double, z: Double) -> CGPoint {
            CGPoint(
                x: canvasCenter.x + CGFloat(x - centerWorldX) * scale,
                y: canvasCenter.y + CGFloat(z - centerWorldZ) * scale
            )
        }
    }

    private func makeTransform(canvasSize: CGSize) -> BlueprintTransform {
        let b = store.analysis.bounds
        let spanX = max(b.width, store.layout.room.widthMeters, 1.5) + 0.5
        let spanZ = max(b.depth, store.layout.room.depthMeters, 1.2) + 0.5
        let baseScale = min(canvasSize.width / CGFloat(spanX), canvasSize.height / CGFloat(spanZ)) * 0.86
        let center = store.analysis.pieces.isEmpty ? SIMD2<Double>(0, 0) : b.centerXZ
        return BlueprintTransform(
            scale: baseScale * zoom,
            centerWorldX: center.x,
            centerWorldZ: center.y,
            canvasCenter: CGPoint(x: canvasSize.width / 2 + pan.width, y: canvasSize.height / 2 + pan.height)
        )
    }

    private func drawGrid(ctx: inout GraphicsContext, size: CGSize, transform: BlueprintTransform) {
        let stepMeters = 0.5
        let halfW = Double(size.width / transform.scale) * 0.7
        let halfH = Double(size.height / transform.scale) * 0.7
        let startX = floor((transform.centerWorldX - halfW) / stepMeters) * stepMeters
        let endX = ceil((transform.centerWorldX + halfW) / stepMeters) * stepMeters
        let startZ = floor((transform.centerWorldZ - halfH) / stepMeters) * stepMeters
        let endZ = ceil((transform.centerWorldZ + halfH) / stepMeters) * stepMeters

        var gridPath = Path()
        var x = startX
        while x <= endX {
            gridPath.move(to: transform.toScreen(x: x, z: startZ))
            gridPath.addLine(to: transform.toScreen(x: x, z: endZ))
            x += stepMeters
        }
        var z = startZ
        while z <= endZ {
            gridPath.move(to: transform.toScreen(x: startX, z: z))
            gridPath.addLine(to: transform.toScreen(x: endX, z: z))
            z += stepMeters
        }
        ctx.stroke(gridPath, with: .color(.white.opacity(0.06)), lineWidth: 1)
    }

    private func drawRoomBounds(ctx: inout GraphicsContext, transform: BlueprintTransform) {
        let w = store.layout.room.widthMeters
        let d = store.layout.room.depthMeters
        let tl = transform.toScreen(x: transform.centerWorldX - w / 2, z: transform.centerWorldZ - d / 2)
        let br = transform.toScreen(x: transform.centerWorldX + w / 2, z: transform.centerWorldZ + d / 2)
        let rect = CGRect(x: tl.x, y: tl.y, width: br.x - tl.x, height: br.y - tl.y)

        let fits = (store.analysis.bounds.width <= w + 0.005 && store.analysis.bounds.depth <= d + 0.005)
            || (store.analysis.bounds.depth <= w + 0.005 && store.analysis.bounds.width <= d + 0.005)

        let strokeColor: Color = fits ? .green.opacity(0.55) : .orange.opacity(0.85)
        ctx.fill(Path(rect), with: .color(strokeColor.opacity(0.05)))
        ctx.stroke(Path(rect), with: .color(strokeColor), style: StrokeStyle(lineWidth: 1.5, dash: [8, 4]))

        let label = Text(String(format: "Room %.2f m × %.2f m", w, d))
            .font(.caption2.monospaced())
            .foregroundColor(strokeColor)
        ctx.draw(label, at: CGPoint(x: rect.minX + 68, y: rect.minY + 12))
    }

    private func drawPiece(ctx: inout GraphicsContext, piece: ComputedPiece, isSelected: Bool, transform: BlueprintTransform) {
        let samples = piece.samples
        guard samples.count >= 2 else { return }

        // Road polygon
        var poly = Path()
        for (i, s) in samples.enumerated() {
            let pt = s.point(lateralOffset: -s.leftHalfWidth)
            let p = transform.toScreen(x: pt.x, z: pt.z)
            if i == 0 { poly.move(to: p) } else { poly.addLine(to: p) }
        }
        for s in samples.reversed() {
            let pt = s.point(lateralOffset: s.rightHalfWidth)
            poly.addLine(to: transform.toScreen(x: pt.x, z: pt.z))
        }
        poly.closeSubpath()

        let elevated = piece.midPose.y > 0.015
        let baseFill: Color = isSelected
            ? Color.cyan.opacity(0.45)
            : (elevated ? Color(red: 0.25, green: 0.29, blue: 0.36) : Color(red: 0.18, green: 0.20, blue: 0.24))

        ctx.fill(poly, with: .color(baseFill))
        ctx.stroke(poly, with: .color(isSelected ? .cyan : .white.opacity(0.35)), lineWidth: isSelected ? 2.5 : 1.0)

        // Lane 1 & Lane 2 slots
        for laneOffset in [-SCXConstants.halfLaneSpacing, SCXConstants.halfLaneSpacing] {
            var lanePath = Path()
            for (i, s) in samples.enumerated() {
                let pt = s.point(lateralOffset: laneOffset)
                let p = transform.toScreen(x: pt.x, z: pt.z)
                if i == 0 { lanePath.move(to: p) } else { lanePath.addLine(to: p) }
            }
            ctx.stroke(lanePath, with: .color(.white.opacity(0.45)), lineWidth: 1.0)
        }

        // Digital highlights
        switch piece.kind {
        case .laneChangeStraight, .doubleLaneChange, .laneChangeCurveR2:
            var crossPath = Path()
            let l0 = samples.first!.point(lateralOffset: -SCXConstants.halfLaneSpacing)
            let r1 = samples.last!.point(lateralOffset: SCXConstants.halfLaneSpacing)
            crossPath.move(to: transform.toScreen(x: l0.x, z: l0.z))
            crossPath.addLine(to: transform.toScreen(x: r1.x, z: r1.z))
            if piece.kind != .laneChangeStraight {
                let r0 = samples.first!.point(lateralOffset: SCXConstants.halfLaneSpacing)
                let l1 = samples.last!.point(lateralOffset: -SCXConstants.halfLaneSpacing)
                crossPath.move(to: transform.toScreen(x: r0.x, z: r0.z))
                crossPath.addLine(to: transform.toScreen(x: l1.x, z: l1.z))
            }
            ctx.stroke(crossPath, with: .color(.orange), lineWidth: 2.0)

        case .powerBase:
            let mid = samples[samples.count / 2]
            let a = mid.point(lateralOffset: -mid.leftHalfWidth)
            let b = mid.point(lateralOffset: mid.rightHalfWidth)
            var sf = Path()
            sf.move(to: transform.toScreen(x: a.x, z: a.z))
            sf.addLine(to: transform.toScreen(x: b.x, z: b.z))
            ctx.stroke(sf, with: .color(.red), lineWidth: 4.0)

        case .bluetoothTrack:
            let mid = samples[samples.count / 2]
            let a = mid.point(lateralOffset: -mid.leftHalfWidth)
            let b = mid.point(lateralOffset: mid.rightHalfWidth)
            var bt = Path()
            bt.move(to: transform.toScreen(x: a.x, z: a.z))
            bt.addLine(to: transform.toScreen(x: b.x, z: b.z))
            ctx.stroke(bt, with: .color(.blue), lineWidth: 3.5)

        case .pitLaneEntry, .pitLaneBox, .pitLaneExit:
            var pitPath = Path()
            for (i, s) in samples.enumerated() {
                let lat = TrackGeometry.laneLateralOffset(kind: piece.kind, isFlipped: false, fromLane: 1, switchLane: false, enterPit: true, t: s.t)
                let pt = s.point(lateralOffset: lat)
                let p = transform.toScreen(x: pt.x, z: pt.z)
                if i == 0 { pitPath.move(to: p) } else { pitPath.addLine(to: p) }
            }
            ctx.stroke(pitPath, with: .color(.yellow), lineWidth: 2.0)

        default:
            break
        }

        // Piece short label + elevation badge
        let midPt = transform.toScreen(x: piece.midPose.x, z: piece.midPose.z)
        let elevTag = piece.midPose.y > 0.01 ? " +\(Int((piece.midPose.y * 1000).rounded()))" : ""
        let text = Text("\(piece.kind.shortCode)\(elevTag)")
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .foregroundColor(isSelected ? .white : .white.opacity(0.75))
        ctx.draw(text, at: midPt)
    }

    private func drawGhostPiece(ctx: inout GraphicsContext, kind: TrackPieceKind, startPose: TrackPose, isFlipped: Bool, transform: BlueprintTransform) {
        let samples = TrackGeometry.sampleSeries(kind: kind, startPose: startPose, isFlipped: isFlipped, elevationDelta: kind.defaultElevationDelta, segments: 10)
        var poly = Path()
        for (i, s) in samples.enumerated() {
            let pt = s.point(lateralOffset: -s.leftHalfWidth)
            let p = transform.toScreen(x: pt.x, z: pt.z)
            if i == 0 { poly.move(to: p) } else { poly.addLine(to: p) }
        }
        for s in samples.reversed() {
            let pt = s.point(lateralOffset: s.rightHalfWidth)
            poly.addLine(to: transform.toScreen(x: pt.x, z: pt.z))
        }
        poly.closeSubpath()
        ctx.fill(poly, with: .color(.cyan.opacity(0.22)))
        ctx.stroke(poly, with: .color(.cyan.opacity(0.75)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
    }

    private func selectPiece(near point: CGPoint, transform: BlueprintTransform) {
        var bestID: UUID?
        var bestDist: CGFloat = 28
        for piece in store.analysis.pieces {
            let p = transform.toScreen(x: piece.midPose.x, z: piece.midPose.z)
            let d = hypot(p.x - point.x, p.y - point.y)
            if d < bestDist {
                bestDist = d
                bestID = piece.id
            }
        }
        store.selectedPieceID = bestID
    }
}
