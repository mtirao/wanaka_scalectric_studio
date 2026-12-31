import SwiftUI
import RealityKit
import Combine
import simd
import TrackEngine

/// Interactive universal 3D RealityKit studio viewport for macOS, iPadOS, and iOS.
struct Track3DView: View {
    @Bindable var store: StudioStore

    @State private var yaw: Float = 0.65
    @State private var pitch: Float = 0.68
    @State private var distance: Float = 3.2
    @State private var target: SIMD3<Float> = [0, 0.03, 0]

    @State private var dragStartYaw: Float = 0.65
    @State private var dragStartPitch: Float = 0.68
    @State private var pinchStartDistance: Float = 3.2

    @State private var sceneRig = Studio3DRig()

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RealityView { content in
                #if os(iOS)
                content.camera = .virtual
                #endif

                let root = Entity()
                root.name = "studio_root"
                content.add(root)

                // Lighting rig (sun key light + cool rim fill)
                let keyLight = DirectionalLight()
                keyLight.light.intensity = 2200
                keyLight.light.color = .white
                keyLight.shadow = DirectionalLightComponent.Shadow(maximumDistance: 8, depthBias: 1.5)
                keyLight.look(at: [0, 0, 0], from: [2.5, 4.5, 2.2], relativeTo: nil)
                root.addChild(keyLight)

                let fillLight = DirectionalLight()
                fillLight.light.intensity = 900
                fillLight.light.color = PlatformColor(red: 0.82, green: 0.90, blue: 1.0, alpha: 1.0)
                fillLight.look(at: [0, 0, 0], from: [-3.0, 2.5, -2.5], relativeTo: nil)
                root.addChild(fillLight)

                // Virtual orbital camera
                let camera = PerspectiveCamera()
                camera.camera.fieldOfViewInDegrees = 48
                root.addChild(camera)

                // Circuit container + 3D GT slot cars
                let circuitHolder = Entity()
                circuitHolder.name = "circuit_holder"
                root.addChild(circuitHolder)

                let car1 = TrackMeshBuilder.buildSlotCarEntity(
                    name: "car_red",
                    primaryColor: PlatformColor(red: 0.88, green: 0.12, blue: 0.14, alpha: 1.0)
                )
                let car2 = TrackMeshBuilder.buildSlotCarEntity(
                    name: "car_blue",
                    primaryColor: PlatformColor(red: 0.10, green: 0.45, blue: 0.92, alpha: 1.0)
                )
                root.addChild(car1)
                root.addChild(car2)

                sceneRig.camera = camera
                sceneRig.circuitHolder = circuitHolder
                sceneRig.car1 = car1
                sceneRig.car2 = car2
                sceneRig.rebuildCircuit(store: store)
                sceneRig.updateCamera(yaw: yaw, pitch: pitch, distance: distance, target: target)

                // Live 60 fps slot-car simulation tick
                sceneRig.updateSubscription = content.subscribe(to: SceneEvents.Update.self) { [weak rig = sceneRig] event in
                    guard let rig else { return }
                    rig.tick(dt: event.deltaTime, store: store)
                }
            } update: { _ in
                sceneRig.syncIfNeeded(store: store)
                sceneRig.updateCamera(yaw: yaw, pitch: pitch, distance: distance, target: target)
            }
            .gesture(
                SpatialTapGesture()
                    .targetedToAnyEntity()
                    .onEnded { value in
                        if let uuid = extractPieceID(from: value.entity) {
                            store.selectedPieceID = (store.selectedPieceID == uuid) ? nil : uuid
                        }
                    }
            )
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { value in
                        let sens: Float = 0.0085
                        yaw = dragStartYaw + Float(value.translation.width) * sens
                        pitch = min(max(dragStartPitch + Float(value.translation.height) * sens, 0.12), 1.52)
                        sceneRig.updateCamera(yaw: yaw, pitch: pitch, distance: distance, target: target)
                    }
                    .onEnded { _ in
                        dragStartYaw = yaw
                        dragStartPitch = pitch
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        let scaled = pinchStartDistance / Float(max(value.magnification, 0.2))
                        distance = min(max(scaled, 0.7), 10.0)
                        sceneRig.updateCamera(yaw: yaw, pitch: pitch, distance: distance, target: target)
                    }
                    .onEnded { _ in
                        pinchStartDistance = distance
                    }
            )
            .background(
                LinearGradient(
                    colors: [Color(red: 0.07, green: 0.09, blue: 0.13), Color(red: 0.12, green: 0.15, blue: 0.20)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .onChange(of: store.cameraResetToken) { _, _ in
                applyPreset(store.cameraPreset)
            }
            .onAppear {
                applyPreset(store.cameraPreset)
            }

            // Floating 3D Camera & Zoom Controls
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    ForEach(CameraPreset.allCases) { preset in
                        Button(preset.rawValue) {
                            store.setCameraPreset(preset)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(store.cameraPreset == preset ? .accentColor : .secondary)
                    }
                }
                HStack(spacing: 6) {
                    Button {
                        distance = max(0.7, distance * 0.82)
                        pinchStartDistance = distance
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        distance = min(10.0, distance * 1.22)
                        pinchStartDistance = distance
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        applyPreset(.isometric)
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Reset 3D Camera")
                }
            }
            .padding(10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding(14)
        }
    }

    private func applyPreset(_ preset: CameraPreset) {
        let span = Float(max(store.analysis.bounds.width, store.analysis.bounds.depth, 1.5))
        switch preset {
        case .isometric:
            yaw = 0.62
            pitch = 0.68
            distance = max(span * 1.25, 2.0)
            target = [0, 0.03, 0]
        case .topDown:
            yaw = 0.0
            pitch = 1.50
            distance = max(span * 1.38, 2.2)
            target = [0, 0, 0]
        case .trackside:
            yaw = 0.35
            pitch = 0.24
            distance = max(span * 0.85, 1.4)
            target = [0, 0.05, 0]
        }
        dragStartYaw = yaw
        dragStartPitch = pitch
        pinchStartDistance = distance
        sceneRig.updateCamera(yaw: yaw, pitch: pitch, distance: distance, target: target)
    }

    private func extractPieceID(from entity: Entity) -> UUID? {
        var current: Entity? = entity
        while let e = current {
            if e.name.hasPrefix("piece:") {
                let raw = String(e.name.dropFirst("piece:".count))
                return UUID(uuidString: raw)
            }
            current = e.parent
        }
        return nil
    }
}

/// Holds live RealityKit entities and drives slot-car animation cleanly on the MainActor.
@MainActor
private final class Studio3DRig {
    var camera: PerspectiveCamera?
    var circuitHolder: Entity?
    var car1: Entity?
    var car2: Entity?
    var updateSubscription: EventSubscription?

    private let simulator = SlotCarSimulator()
    private var lastSyncedKey: String = ""

    func syncIfNeeded(store: StudioStore) {
        let key = "\(store.revision)|\(store.selectedPieceID?.uuidString ?? "none")|\(store.activeCatalogKind.rawValue)|\(store.flipNewPieces)|\(store.showGhostPreview)|\(store.showRoomBounds)"
        guard key != lastSyncedKey else { return }
        lastSyncedKey = key
        rebuildCircuit(store: store)
    }

    func rebuildCircuit(store: StudioStore) {
        guard let holder = circuitHolder else { return }
        holder.children.removeAll()

        let ghost: (TrackPieceKind, Bool)? = (store.showGhostPreview && store.analysis.closure.status != .closed)
            ? (store.activeCatalogKind, store.flipNewPieces)
            : nil

        let built = TrackMeshBuilder.buildCircuitEntity(
            analysis: store.analysis,
            room: store.layout.room,
            selectedPieceID: store.selectedPieceID,
            ghostPiece: ghost,
            showRoomBounds: store.showRoomBounds
        )
        holder.addChild(built)

        let hasPieces = !store.analysis.pieces.isEmpty
        car1?.isEnabled = hasPieces
        car2?.isEnabled = hasPieces
        if hasPieces {
            simulator.step(dt: 0, speedMultiplier: 0, analysis: store.analysis, car1Entity: car1, car2Entity: car2)
        }
    }

    func updateCamera(yaw: Float, pitch: Float, distance: Float, target: SIMD3<Float>) {
        guard let camera else { return }
        let horizontal = distance * cos(pitch)
        let eye = SIMD3<Float>(
            target.x + horizontal * sin(yaw),
            target.y + distance * sin(pitch),
            target.z + horizontal * cos(yaw)
        )
        camera.look(at: target, from: eye, relativeTo: nil)
    }

    func tick(dt: Double, store: StudioStore) {
        guard store.isSimulatingCars, !store.analysis.pieces.isEmpty else { return }
        simulator.step(
            dt: min(dt, 0.05),
            speedMultiplier: store.carSpeed,
            analysis: store.analysis,
            car1Entity: car1,
            car2Entity: car2
        )
    }
}
