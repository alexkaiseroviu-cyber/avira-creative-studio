import XCTest
@testable import AVIRAStudioCore

/// Phase 12 photo effects coverage: new adjustment keys, the ordered
/// non-destructive effect stack, the filter library, and backward-compatible
/// persistence. Rendered-pixel tests live in AVIRAPhotoRenderEngineTests and
/// run wherever Core Image can actually execute (CI runners), not on headless
/// build machines.
final class AVIRAPhotoEffectsTests: XCTestCase {

    // MARK: - Adjustment keys

    func testNewAdjustmentKeysClampAndReadBack() {
        var adjustments = AVIRAPhotoAdjustments()
        adjustments.set(.tint, to: 400)
        adjustments.set(.highlights, to: -400)
        adjustments.set(.shadows, to: 50)
        adjustments.set(.vibrance, to: -30)
        adjustments.set(.sharpness, to: 25)
        adjustments.set(.clarity, to: 10)
        XCTAssertEqual(adjustments.tint, 100)
        XCTAssertEqual(adjustments.highlights, -100)
        XCTAssertEqual(adjustments.shadows, 50)
        XCTAssertEqual(adjustments.vibrance, -30)
        XCTAssertEqual(adjustments.sharpness, 25)
        XCTAssertEqual(adjustments.clarity, 10)
        XCTAssertEqual(AVIRAPhotoAdjustmentKey.allCases.count, 11)
    }

    func testOldAdjustmentJSONDecodesWithNeutralNewKeys() throws {
        // A document's adjustments object saved before the Phase 12 keys.
        let legacy = #"{"brightness":5,"contrast":10,"exposure":-3,"saturation":7,"warmth":4}"#
        let decoded = try JSONDecoder().decode(AVIRAPhotoAdjustments.self, from: Data(legacy.utf8))
        XCTAssertEqual(decoded.exposure, -3)
        XCTAssertEqual(decoded.tint, 0)
        XCTAssertEqual(decoded.highlights, 0)
        XCTAssertEqual(decoded.shadows, 0)
        XCTAssertEqual(decoded.vibrance, 0)
        XCTAssertEqual(decoded.sharpness, 0)
        XCTAssertEqual(decoded.clarity, 0)
    }

    func testAdjustmentGroupsCoverEveryKeyOnce() {
        let grouped = AVIRAPhotoAdjustmentGroup.allCases.flatMap(\.keys)
        XCTAssertEqual(Set(grouped), Set(AVIRAPhotoAdjustmentKey.allCases))
        XCTAssertEqual(grouped.count, AVIRAPhotoAdjustmentKey.allCases.count)
    }

    func testRenderParamsMapNewKeys() {
        let params = AVIRAPhotoRenderParams.from(adjustments: AVIRAPhotoAdjustments(
            tint: 10, highlights: -50, shadows: 50, vibrance: 25, sharpness: 50, clarity: 100
        ))
        XCTAssertEqual(params.highlights, -50)
        XCTAssertEqual(params.shadows, 50)
        XCTAssertEqual(params.vibrance, 25)
        XCTAssertEqual(params.sharpness, 1.0, accuracy: 0.0001)
        XCTAssertEqual(params.clarity, 2.0, accuracy: 0.0001)
        XCTAssertEqual(params.tintDelta, 200, accuracy: 0.0001)
        XCTAssertFalse(params.isIdentity)
    }

    // MARK: - Effect stack

    func testEffectStackMutationsAndOrdering() {
        var document = AVIRAPhotoDocument()
        document.addEffect(.vignette, intensity: 40)
        document.addEffect(.filmGrain, intensity: 30)
        document.addEffect(.bloom, intensity: 20)
        XCTAssertEqual(document.effects.map(\.kind), [.vignette, .filmGrain, .bloom])

        let grainID = try! XCTUnwrap(document.effects.first { $0.kind == .filmGrain }).id
        document.moveEffect(id: grainID, deltaSteps: -1)
        XCTAssertEqual(document.effects.map(\.kind), [.filmGrain, .vignette, .bloom])

        document.setEffectIntensity(id: grainID, to: 90)
        XCTAssertEqual(document.effects.first { $0.id == grainID }?.intensity, 90)

        document.setEffectEnabled(id: grainID, isEnabled: false)
        XCTAssertFalse(document.effects.first { $0.id == grainID }!.isEnabled)

        document.removeEffect(id: grainID)
        XCTAssertEqual(document.effects.map(\.kind), [.vignette, .bloom])
    }

    func testEffectSnapshotRoundTripAndUndo() {
        var document = AVIRAPhotoDocument()
        var history = AVIRAPhotoEditHistory(maxDepth: 10)
        history.record(document.editSnapshot)
        document.addEffect(.vignette, intensity: 60)
        XCTAssertEqual(document.effects.count, 1)

        let previous = try! XCTUnwrap(history.undo(current: document.editSnapshot))
        document.applySnapshot(previous)
        XCTAssertTrue(document.effects.isEmpty, "Undo must restore the effect stack")
        XCTAssertEqual(history.redoCount, 1)
        let restored = try! XCTUnwrap(history.redo(current: document.editSnapshot))
        document.applySnapshot(restored)
        XCTAssertEqual(document.effects.count, 1)
    }

    func testEffectDecodingDefaultsForLegacyDocuments() throws {
        let legacy = #"{"id":"p","title":"t","adjustments":{},"crop":{"preset":"original","rotation":0,"zoom":1.0},"activePreset":"original","revision":1}"#
        let decoded = try JSONDecoder().decode(AVIRAPhotoDocument.self, from: Data(legacy.utf8))
        XCTAssertTrue(decoded.effects.isEmpty)
        XCTAssertNil(decoded.activeFilterPresetID)
        XCTAssertEqual(decoded.filterIntensity, 100)
    }

    // MARK: - Filter library

    func testFilterLibraryStructure() {
        // Every category carries at least one preset; ids are unique.
        let all = AVIRAFilterLibrary.all
        XCTAssertGreaterThanOrEqual(all.count, 20)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        for category in AVIRAFilterCategory.allCases {
            XCTAssertFalse(AVIRAFilterLibrary.presets(in: category).isEmpty, "\(category) has no presets")
        }
    }

    func testPresetsAreVisuallyDistinct() {
        // Distinctness guard: no two presets may share an identical
        // adjustments+effects recipe.
        struct Recipe: Hashable {
            let adjustments: AVIRAPhotoAdjustments
            let effectKinds: [String]
            init(_ adjustments: AVIRAPhotoAdjustments, _ effects: [AVIRAPhotoEffect]) {
                self.adjustments = adjustments
                self.effectKinds = effects.map { $0.kind.rawValue }
            }
            static func == (lhs: Recipe, rhs: Recipe) -> Bool {
                lhs.effectKinds == rhs.effectKinds && lhs.adjustments == rhs.adjustments
            }
            func hash(into hasher: inout Hasher) {
                hasher.combine(effectKinds)
                hasher.combine(adjustments.exposure)
                hasher.combine(adjustments.brightness)
                hasher.combine(adjustments.contrast)
                hasher.combine(adjustments.saturation)
                hasher.combine(adjustments.warmth)
                hasher.combine(adjustments.tint)
                hasher.combine(adjustments.highlights)
                hasher.combine(adjustments.shadows)
                hasher.combine(adjustments.vibrance)
                hasher.combine(adjustments.sharpness)
                hasher.combine(adjustments.clarity)
            }
        }
        var seen = Set<Recipe>()
        for preset in AVIRAFilterLibrary.all {
            let recipe = Recipe(preset.adjustments, preset.effects)
            XCTAssertFalse(seen.contains(recipe), "Preset \(preset.id) duplicates another preset's recipe")
            seen.insert(recipe)
        }
    }

    func testApplyPresetWritesEditableParametersAndIntensityScales() {
        var document = AVIRAPhotoDocument()
        let preset = try! XCTUnwrap(AVIRAFilterLibrary.preset(id: "bw-documentary"))
        document.applyFilterPreset(preset)
        XCTAssertEqual(document.activeFilterPresetID, "bw-documentary")
        XCTAssertEqual(document.filterIntensity, 100)
        XCTAssertEqual(document.adjustments.saturation, -100)
        XCTAssertEqual(document.effects.first?.kind, .monochrome)

        document.setFilterIntensity(to: 50)
        XCTAssertEqual(document.adjustments.saturation, -50)
        XCTAssertEqual(document.effects.first?.intensity, 50)
        XCTAssertEqual(document.filterIntensity, 50)

        // Editing afterwards is free: parameters diverge from the preset
        // while the id remembers the starting look.
        document.setAdjustment(.contrast, to: 30)
        XCTAssertEqual(document.adjustments.contrast, 30)
        XCTAssertEqual(document.activeFilterPresetID, "bw-documentary")

        document.reset()
        XCTAssertTrue(document.adjustments.isIdentity)
        XCTAssertTrue(document.effects.isEmpty)
        XCTAssertNil(document.activeFilterPresetID)
        XCTAssertEqual(document.filterIntensity, 100)
    }

    func testScaledAdjustmentsApproachNeutral() {
        let full = AVIRAPhotoAdjustments(exposure: -60, contrast: 40, saturation: -80, warmth: 30, shadows: 50)
        let half = full.scaled(by: 0.5)
        XCTAssertEqual(half.exposure, -30)
        XCTAssertEqual(half.contrast, 20)
        XCTAssertEqual(half.saturation, -40)
        XCTAssertEqual(half.warmth, 15)
        XCTAssertEqual(half.shadows, 25)
        XCTAssertTrue(full.scaled(by: 0).isIdentity)
    }

    // MARK: - Order stability (render contract)

    func testEffectApplicationOrderIsDocumentOrder() {
        // The render engine applies effects in array order; this test pins
        // the contract that reordering changes the stored order and thus the
        // pipeline order (pixel-level verification runs with Core Image on
        // the CI runners).
        var document = AVIRAPhotoDocument()
        document.addEffect(.monochrome, intensity: 100)
        document.addEffect(.vignette, intensity: 50)
        XCTAssertEqual(document.effects.map(\.kind), [.monochrome, .vignette])
        let vignetteID = try! XCTUnwrap(document.effects.first).id
        document.moveEffect(id: vignetteID, deltaSteps: 1)
        XCTAssertEqual(document.effects.map(\.kind), [.vignette, .monochrome])
    }
}
