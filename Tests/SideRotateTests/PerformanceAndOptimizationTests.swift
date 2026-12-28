import CoreGraphics
import Metal
import Testing
@testable import SideRotateCore

@Suite("Performance and Optimization Tests")
struct PerformanceAndOptimizationTests {

    @Test("VirtualDisplayPreset.recommended matches Sidecar aspect ratio and falls back to FHD portrait")
    func testRecommendedPresetMatchesSidecarAspectRatio() {
        #expect(VirtualDisplayPreset.recommended(forSidecarWidth: 1321, height: 918) == .iPad109Portrait)
        #expect(VirtualDisplayPreset.recommended(forSidecarWidth: 1194, height: 834) == .iPad11Portrait)
        #expect(VirtualDisplayPreset.recommended(forSidecarWidth: 1920, height: 1080) == .fhdPortrait)
        #expect(VirtualDisplayPreset.recommended(forSidecarWidth: 0, height: 0) == .fhdPortrait)
    }

    @Test("Offscreen Metal renderer sustains 60 FPS (< 16.6 ms/frame) across 60 consecutive frames")
    func testOffscreenMetal60FrameBenchmark() throws {
        let renderer = try RotationRenderer()
        let device = renderer.device

        let srcDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: 540,
            height: 960,
            mipmapped: false
        )
        srcDescriptor.usage = [.shaderRead]
        srcDescriptor.storageMode = .shared
        let src = try #require(device.makeTexture(descriptor: srcDescriptor))

        let dstDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: 960,
            height: 540,
            mipmapped: false
        )
        dstDescriptor.usage = [.renderTarget, .shaderRead]
        dstDescriptor.storageMode = .shared
        let dst = try #require(device.makeTexture(descriptor: dstDescriptor))

        let frameCount = 60
        let clock = ContinuousClock()
        let start = clock.now

        for _ in 0..<frameCount {
            try renderer.renderOffscreen(
                sourceTexture: src,
                targetTexture: dst,
                angle: .clockwise90,
                scalingMode: .aspectFit
            )
        }

        let elapsed = clock.now - start
        let totalMs = Double(elapsed.components.seconds) * 1000.0 + Double(elapsed.components.attoseconds) / 1e15
        let averageFrameMs = totalMs / Double(frameCount)

        #expect(averageFrameMs < 16.6)
        #expect(renderer.lastRenderDurationMs >= 0)
    }

    @MainActor
    @Test("SideRotateViewModel dismissError clears errorMessage and errorDetails")
    func testViewModelDismissErrorAndRecommendedPreset() {
        let viewModel = SideRotateViewModel(observeScreenChanges: false)
        viewModel.errorMessage = "Test error"
        viewModel.errorDetails = "Detailed trace"

        viewModel.dismissError()

        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.errorDetails == nil)
    }

    @Test("VirtualDisplayPreset.nativeMatch uses Sidecar Retina backing pixels in portrait")
    func testNativeMatchPresetUsesSidecarRetinaPixels() {
        let info = DisplayInfo(
            id: 4,
            name: "Sidecar Display (AirPlay)",
            pixelWidth: 1321,
            pixelHeight: 918,
            frame: CGRect(x: 0, y: 0, width: 1321, height: 918),
            backingScaleFactor: 2.0,
            isBuiltIn: false,
            isVirtual: false,
            isLikelySidecar: true,
            vendorNumber: 0x6161706c,
            modelNumber: 0x69506164,
            serialNumber: 1,
            backingPixelWidth: 2642,
            backingPixelHeight: 1836
        )

        let preset = VirtualDisplayPreset.nativeMatch(forSidecar: info)

        #expect(preset.width == 1836)
        #expect(preset.height == 2642)
        #expect(preset.hiDPI == true)
        #expect(preset.isPortrait == true)
    }
}
