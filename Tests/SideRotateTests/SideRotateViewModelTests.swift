import CoreGraphics
import Testing
@testable import SideRotateCore

@Suite("SideRotateViewModel Tests")
struct SideRotateViewModelTests {

    @MainActor
    @Test("ViewModel initializes with expected defaults")
    func testViewModelInitialDefaults() {
        let viewModel = SideRotateViewModel(observeScreenChanges: false)

        #expect(viewModel.selectedPreset == (viewModel.recommendedPreset ?? .fhdPortrait))
        #expect(viewModel.selectedRotation == .clockwise90)
        #expect(viewModel.selectedScalingMode == .aspectFit)
        #expect(viewModel.pipelineState == .idle)
        #expect(viewModel.isRunning == false)
        #expect(viewModel.fpsText == "0.0 FPS")
        #expect(viewModel.currentResolutionText == "—")
    }

    @MainActor
    @Test("updateRotation and updateScalingMode update selection properties")
    func testUpdateRotationAndScalingUpdatesProperties() {
        let viewModel = SideRotateViewModel(observeScreenChanges: false)

        viewModel.updateRotation(.clockwise270)
        viewModel.updateScalingMode(.aspectFill)

        #expect(viewModel.selectedRotation == .clockwise270)
        #expect(viewModel.selectedScalingMode == .aspectFill)
    }

    @MainActor
    @Test("restoreDefaults resets selection properties and keeps idle state")
    func testRestoreDefaultsResetsSelection() async {
        let viewModel = SideRotateViewModel(observeScreenChanges: false)

        viewModel.selectedPreset = .iPad13Portrait
        viewModel.updateRotation(.clockwise270)
        viewModel.updateScalingMode(.aspectFill)

        await viewModel.restoreDefaults()

        #expect(viewModel.selectedPreset == (viewModel.recommendedPreset ?? .fhdPortrait))
        #expect(viewModel.selectedRotation == .clockwise90)
        #expect(viewModel.selectedScalingMode == .aspectFit)
        #expect(viewModel.pipelineState == .idle)
    }
}
