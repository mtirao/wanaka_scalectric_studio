import SwiftUI
import TrackEngine

#if os(iOS)
import ARKit
import RealityKit
import Combine
import UIKit

/// Native iOS & iPadOS ARKit + RealityKit experience: places the Scalextric Advance circuit
/// at 1:1 physical scale (or 1:4 tabletop scale) on your real floor or table with racing 3D slot cars.
struct TrackARView: View {
    @Bindable var store: StudioStore

    var body: some View {
        ZStack(alignment: .bottom) {
            TrackARViewContainer(store: store)
                .ignoresSafeArea(edges: .bottom)

            VStack(spacing: 10) {
                Text(store.arPlacementStatus)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 12) {
                    Picker("Scale", selection: $store.arRealScale) {
                        Text("1:1 Real Floor").tag(true)
                        Text("1:4 Tabletop").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 230)

                    Button {
                        store.arRotationDegrees = (store.arRotationDegrees + 45).truncatingRemainder(dividingBy: 360)
                    } label: {
                        Label("Rotate 45°", systemImage: "rotate.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        store.arResetToken += 1
                    } label: {
                        Label("Re-Place", systemImage: "scope")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding()
        }
    }
}

private struct TrackARViewContainer: UIViewRepresentable {
    var store: StudioStore

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store)
    }

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero)
        arView.automaticallyConfigureSession = false

        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal]
        config.environmentTexturing = .automatic
        arView.session.run(config)

        // Built-in Apple AR Coaching Overlay for horizontal surface scanning
        let coaching = ARCoachingOverlayView()
        coaching.session = arView.session
        coaching.goal = .horizontalPlane
        coaching.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        arView.addSubview(coaching)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        arView.addGestureRecognizer(tap)

        context.coordinator.attach(to: arView)
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.store = store
        context.coordinator.syncFromStore()
    }

    @MainActor
    final class Coordinator: NSObject {
        var store: StudioStore
        private weak var arView: ARView?
        private var placedAnchor: AnchorEntity?
        private var trackPivot: Entity?
        private var car1: Entity?
        private var car2: Entity?
        private let simulator = SlotCarSimulator()
        private var updateSub: Cancellable?
        private var lastRevision: Int = -1
        private var lastResetToken: Int = 0

        init(store: StudioStore) {
            self.store = store
            self.lastResetToken = store.arResetToken
        }

        func attach(to arView: ARView) {
            self.arView = arView
            updateSub = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
                guard let self, self.placedAnchor != nil, self.store.isSimulatingCars else { return }
                self.simulator.step(
                    dt: min(event.deltaTime, 0.05),
                    speedMultiplier: self.store.carSpeed,
                    analysis: self.store.analysis,
                    car1Entity: self.car1,
                    car2Entity: self.car2
                )
            }
        }

        func syncFromStore() {
            if store.arResetToken != lastResetToken {
                lastResetToken = store.arResetToken
                if let anchor = placedAnchor {
                    arView?.scene.removeAnchor(anchor)
                }
                placedAnchor = nil
                trackPivot = nil
                store.arPlacementStatus = "Tap any detected floor or table surface to place your circuit."
                return
            }

            guard let pivot = trackPivot else { return }

            let scale: Float = store.arRealScale ? 1.0 : 0.25
            pivot.scale = [scale, scale, scale]
            let rad = Float(store.arRotationDegrees * .pi / 180.0)
            pivot.orientation = simd_quatf(angle: rad, axis: [0, 1, 0])

            if store.revision != lastRevision {
                lastRevision = store.revision
                rebuildMesh(into: pivot)
            }
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let arView else { return }
            let location = recognizer.location(in: arView)
            let results = arView.raycast(from: location, allowing: .estimatedPlane, alignment: .horizontal)
            guard let first = results.first else {
                store.arPlacementStatus = "No flat surface found there yet — pan slowly over your floor or table."
                return
            }

            if let existing = placedAnchor {
                arView.scene.removeAnchor(existing)
            }

            let anchor = AnchorEntity(world: first.worldTransform)
            let pivot = Entity()
            anchor.addChild(pivot)
            arView.scene.addAnchor(anchor)

            placedAnchor = anchor
            trackPivot = pivot
            lastRevision = store.revision
            rebuildMesh(into: pivot)
            syncFromStore()

            let scaleLabel = store.arRealScale ? "1:1 physical scale" : "1:4 tabletop scale"
            store.arPlacementStatus = String(
                format: "Placed at %@ (%.2f m × %.2f m). Tap elsewhere to move.",
                scaleLabel, store.analysis.bounds.width, store.analysis.bounds.depth
            )
        }

        private func rebuildMesh(into pivot: Entity) {
            pivot.children.removeAll()
            let circuit = TrackMeshBuilder.buildCircuitEntity(
                analysis: store.analysis,
                room: store.layout.room,
                selectedPieceID: store.selectedPieceID,
                ghostPiece: nil,
                showRoomBounds: false
            )
            pivot.addChild(circuit)

            let c1 = TrackMeshBuilder.buildSlotCarEntity(name: "ar_car1", primaryColor: UIColor(red: 0.88, green: 0.12, blue: 0.14, alpha: 1))
            let c2 = TrackMeshBuilder.buildSlotCarEntity(name: "ar_car2", primaryColor: UIColor(red: 0.10, green: 0.45, blue: 0.92, alpha: 1))
            pivot.addChild(c1)
            pivot.addChild(c2)
            car1 = c1
            car2 = c2
            simulator.step(dt: 0, speedMultiplier: 0, analysis: store.analysis, car1Entity: c1, car2Entity: c2)
        }
    }
}

#else

/// macOS companion placeholder directing users to run on iPhone/iPad for live ARKit floor projection.
struct TrackARView: View {
    @Bindable var store: StudioStore

    var body: some View {
        ContentUnavailableView {
            Label("AR Room Preview", systemImage: "arkit")
        } description: {
            Text(
                """
                Live 1:1 physical-scale AR placement runs on iPhone and iPad using ARKit & RealityKit.
                Your current circuit (\(String(format: "%.2f m × %.2f m", store.analysis.bounds.width, store.analysis.bounds.depth))) is ready to deploy directly to your iPhone or iPad from this same Xcode project.
                """
            )
        } actions: {
            Button("Return to 3D Studio") {
                store.viewMode = .studio3D
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#endif
