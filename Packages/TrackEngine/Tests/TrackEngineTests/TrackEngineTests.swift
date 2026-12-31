import Testing
import Foundation
@testable import TrackEngine

@Suite("TrackEngine Geometry & Closure")
struct TrackEngineTests {

    @Test("Concentric curve radii match 156 mm SCX track width")
    func concentricRadii() {
        let w = SCXConstants.trackWidth
        #expect(abs((SCXConstants.radiusR2 - SCXConstants.radiusR1) - w) < 1e-9)
        #expect(abs((SCXConstants.radiusR3 - SCXConstants.radiusR2) - w) < 1e-9)
        #expect(abs((SCXConstants.radiusR4 - SCXConstants.radiusR3) - w) < 1e-9)
    }

    @Test("All preset circuits close with sub-millimeter precision and zero errors")
    func presetCircuitsCloseCleanly() {
        for preset in PresetCircuits.all {
            let analysis = preset.layout.analyze()
            #expect(analysis.closure.status == .closed, "Preset \(preset.title) failed to close: gap=\(analysis.closure.gapMM)mm, ang=\(analysis.closure.angleErrorDegrees)°")
            #expect(analysis.closure.gapMM < 0.5, "Preset \(preset.title) gap too large: \(analysis.closure.gapMM)mm")
            #expect(analysis.closure.angleErrorDegrees < 0.05)
            #expect(analysis.closure.elevationErrorMM < 0.5)

            let errors = analysis.issues.filter { $0.severity == .error }
            #expect(errors.isEmpty, "Preset \(preset.title) had errors: \(errors.map(\.title))")
        }
    }

    @Test("Advance GP Overpass detects valid 72mm bridge crossing")
    func overpassBridgeClearance() {
        let analysis = PresetCircuits.advanceGPOverpass.layout.analyze()
        #expect(analysis.maxElevationMM >= 70.0)
        #expect(!analysis.overpasses.isEmpty)
        for crossing in analysis.overpasses {
            #expect(crossing.isValidOverpass, "Expected valid overpass, got \(crossing.clearanceMM) mm")
            #expect(crossing.clearanceMM >= 68.0)
        }
    }

    @Test("Flat crossing without bridge ramps is flagged as collision error")
    func flatCrossingCollisionDetected() {
        // Take the GP Overpass layout and flatten the ramps to 0 elevation
        var flatLayout = PresetCircuits.advanceGPOverpass.layout
        for i in flatLayout.pieces.indices {
            flatLayout.pieces[i].elevationDelta = 0
        }
        let analysis = flatLayout.analyze()
        let invalidCrossings = analysis.overpasses.filter { !$0.isValidOverpass }
        #expect(!invalidCrossings.isEmpty)
        let errors = analysis.issues.filter { $0.severity == .error }
        #expect(!errors.isEmpty)
    }

    @Test("LoopClosureSolver solves missing last 2 pieces of oval")
    func solverClosesOpenOval() {
        var openOval = PresetCircuits.classicAdvanceOval.layout
        openOval.pieces.removeLast(2)
        let suggestions = LoopClosureSolver.suggestClosures(for: openOval, maxPieces: 3)
        #expect(!suggestions.isEmpty)
        #expect(suggestions[0].pieces.count == 2)
        #expect(suggestions[0].residualGapMM < 1.0)
    }

    @Test("All 24 F1 2026 JSON circuit files import cleanly with zero closure error and zero issues")
    func f12026CircuitsAllValid() throws {
        // Resolve repo root relative to this test file:
        // .../scalextric_advance_studio/Packages/TrackEngine/Tests/TrackEngineTests/TrackEngineTests.swift
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let dir = repoRoot.appendingPathComponent("Circuits/F1_2026")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        #expect(files.count == 24, "Expected 24 F1 2026 circuit JSON files, found \(files.count)")

        for file in files {
            let data = try Data(contentsOf: file)
            let layout = try JSONDecoder().decode(TrackLayout.self, from: data)
            let analysis = layout.analyze()
            let label = file.lastPathComponent

            #expect(analysis.closure.status == .closed, "\(label) not closed: gap=\(analysis.closure.gapMM)mm")
            #expect(analysis.closure.gapMM < 0.5, "\(label) gap too large: \(analysis.closure.gapMM)mm")
            #expect(analysis.closure.angleErrorDegrees < 0.05, "\(label) angle error: \(analysis.closure.angleErrorDegrees)°")
            #expect(analysis.closure.elevationErrorMM < 0.5, "\(label) elev error: \(analysis.closure.elevationErrorMM)mm")
            #expect(analysis.issues.isEmpty, "\(label) had validation issues: \(analysis.issues.map { "\($0.title): \($0.detail)" })")
            for crossing in analysis.overpasses {
                #expect(crossing.isValidOverpass, "\(label) invalid overpass: \(crossing.clearanceMM)mm")
            }
        }
    }

    @Test("TrackLayout JSON round-trip preserves exact layout")
    func jsonPersistenceRoundTrip() throws {
        let original = PresetCircuits.advanceGPOverpass.layout
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(TrackLayout.self, from: data)
        #expect(decoded == original)
    }
}
