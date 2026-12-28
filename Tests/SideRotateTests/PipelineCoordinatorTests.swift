import CoreGraphics
import Testing
@testable import SideRotateCore

@Suite("PipelineCoordinator Tests")
struct PipelineCoordinatorTests {

    @Test("PipelineConfiguration uses expected defaults")
    func testPipelineConfigurationDefaults() {
        let config = PipelineConfiguration()

        #expect(config.preset == .fhdPortrait)
        #expect(config.rotationAngle == .clockwise90)
        #expect(config.scalingMode == .aspectFit)
        #expect(config.targetDisplayID == nil)
        #expect(config.targetFPS == 60)
        #expect(config.showsCursor == true)
    }

    @MainActor
    @Test("SidecarWindowManager.show throws screenNotFound for unknown display ID")
    func testSidecarWindowManagerThrowsForUnknownDisplay() throws {
        let windowManager = SidecarWindowManager()
        let renderer = try RotationRenderer()

        do {
            try windowManager.show(onDisplayID: 999_999, renderer: renderer)
            Issue.record("Expected SidecarWindowError.screenNotFound(999_999) to be thrown")
        } catch SidecarWindowError.screenNotFound(let displayID) {
            #expect(displayID == 999_999)
        } catch {
            Issue.record("Unexpected error thrown: \(error)")
        }
    }

    @MainActor
    @Test("PipelineCoordinator starts idle and restoreDefaults keeps idle state")
    func testPipelineCoordinatorInitialStateAndRestore() async {
        let coordinator = PipelineCoordinator()

        #expect(coordinator.state == .idle)
        #expect(coordinator.activeConfiguration == nil)

        await coordinator.restoreDefaults()

        #expect(coordinator.state == .idle)
    }

    @MainActor
    @Test("PipelineCoordinator rolls back cleanly when targetDisplayID is invalid")
    func testPipelineCoordinatorFailsCleanlyForInvalidTargetDisplay() async {
        let coordinator = PipelineCoordinator()
        let config = PipelineConfiguration(preset: .fhdPortrait, targetDisplayID: 999_999)

        do {
            try await coordinator.start(configuration: config)
            Issue.record("Expected PipelineCoordinator.start to throw for invalid targetDisplayID 999_999")
        } catch {
            #expect(coordinator.virtualDisplayManager.isActive == false)
            #expect(coordinator.windowManager.isShowing == false)
            #expect(coordinator.captureManager.isCapturing == false)

            if case .failed = coordinator.state {
                // Expected failed state after rollback
            } else {
                Issue.record("Expected coordinator.state to be .failed(...), got \(coordinator.state)")
            }
        }
    }
}
