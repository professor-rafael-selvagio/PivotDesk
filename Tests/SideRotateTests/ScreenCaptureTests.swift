import CoreGraphics
import CoreMedia
import CoreVideo
import Testing
@testable import SideRotateCore

@Suite("ScreenCapture Tests")
struct ScreenCaptureTests {

    @Test("ScreenCaptureConfig.from(preset:) derives expected portrait configuration")
    func testScreenCaptureConfigFromPreset() {
        let config = ScreenCaptureConfig.from(preset: .iPad11Portrait)

        #expect(config.width == 1668)
        #expect(config.height == 2388)
        #expect(config.targetFPS == 60)
        #expect(config.showsCursor == true)
        #expect(config.queueDepth == 3)
        #expect(config.pixelFormat == kCVPixelFormatType_32BGRA)
        #expect(config.minimumFrameInterval == CMTime(value: 1, timescale: 60))
    }

    @Test("FPSCounter tracks sliding 1.0s window, drops expired frames, and resets")
    func testFPSCounterSlidingWindow() {
        let counter = FPSCounter()

        #expect(counter.currentFPS(at: 10.0) == 0)

        counter.recordFrame(at: 10.0)
        counter.recordFrame(at: 10.2)
        counter.recordFrame(at: 10.5)
        #expect(counter.currentFPS(at: 10.5) == 3.0)

        // At t=11.3, frames at 10.0 and 10.2 are older than 1.0s and should be dropped,
        // leaving only the frame at 10.5.
        #expect(counter.currentFPS(at: 11.3) == 1.0)

        counter.reset()
        #expect(counter.currentFPS(at: 11.3) == 0)
    }

    @Test("ScreenCaptureManager rejects invalid configuration")
    func testScreenCaptureManagerRejectsInvalidConfig() async {
        let manager = ScreenCaptureManager()
        let invalidConfig = ScreenCaptureConfig(width: 0, height: 100)

        do {
            try await manager.startCapture(displayID: 1, config: invalidConfig)
            Issue.record("Expected ScreenCaptureError.invalidConfiguration")
        } catch ScreenCaptureError.invalidConfiguration {
            // Expected
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
