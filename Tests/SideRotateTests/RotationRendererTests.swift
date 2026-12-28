import CoreGraphics
import Metal
import Testing
@testable import SideRotateCore

@Suite("RotationRenderer Tests")
struct RotationRendererTests {

    @Test("RotationMath.rotatedSize swaps dimensions for 90 and 270 degree rotations")
    func testRotatedSizeSwapsDimensions() {
        let size90 = RotationMath.rotatedSize(sourceWidth: 1080, sourceHeight: 1920, angle: .clockwise90)
        let size270 = RotationMath.rotatedSize(sourceWidth: 1080, sourceHeight: 1920, angle: .clockwise270)

        #expect(size90 == CGSize(width: 1920, height: 1080))
        #expect(size270 == CGSize(width: 1920, height: 1080))
    }

    @Test("RotationMath.computeNDCScale computes aspectFit, aspectFill, and zero-dimension fallback")
    func testAspectFitAndFillNDCScale() {
        let exactFit = RotationMath.computeNDCScale(
            sourceWidth: 1080,
            sourceHeight: 1920,
            targetWidth: 1920,
            targetHeight: 1080,
            angle: .clockwise90,
            scalingMode: .aspectFit
        )
        #expect(exactFit.scaleX == 1.0)
        #expect(exactFit.scaleY == 1.0)

        let aspectFit = RotationMath.computeNDCScale(
            sourceWidth: 1080,
            sourceHeight: 1920,
            targetWidth: 2560,
            targetHeight: 1080,
            angle: .clockwise90,
            scalingMode: .aspectFit
        )
        #expect(aspectFit.scaleX < 1.0)
        #expect(aspectFit.scaleY == 1.0)

        let aspectFill = RotationMath.computeNDCScale(
            sourceWidth: 1080,
            sourceHeight: 1920,
            targetWidth: 2560,
            targetHeight: 1080,
            angle: .clockwise90,
            scalingMode: .aspectFill
        )
        #expect(aspectFill.scaleX == 1.0)
        #expect(aspectFill.scaleY > 1.0)

        let zeroSource = RotationMath.computeNDCScale(
            sourceWidth: 0,
            sourceHeight: 1920,
            targetWidth: 1920,
            targetHeight: 1080,
            angle: .clockwise90,
            scalingMode: .aspectFit
        )
        #expect(zeroSource.scaleX == 1.0)
        #expect(zeroSource.scaleY == 1.0)

        let zeroTarget = RotationMath.computeNDCScale(
            sourceWidth: 1080,
            sourceHeight: 1920,
            targetWidth: 0,
            targetHeight: 0,
            angle: .clockwise90,
            scalingMode: .aspectFill
        )
        #expect(zeroTarget.scaleX == 1.0)
        #expect(zeroTarget.scaleY == 1.0)
    }

    @Test("RotationRenderer compiles runtime Metal shaders and sets defaults")
    func testRuntimeMetalShaderCompilation() throws {
        let renderer = try RotationRenderer()
        let device: MTLDevice? = renderer.device

        #expect(device != nil)
        #expect(renderer.rotationAngle == .clockwise90)
        #expect(renderer.scalingMode == .aspectFit)
    }

    @Test("RotationRenderer rotates 2x4 texture corners accurately for 90 and 270 degrees")
    func testOffscreenGPURotation90And270CornerColors() throws {
        let renderer = try RotationRenderer()
        let device = renderer.device

        let red: [UInt8] = [0, 0, 255, 255]
        let green: [UInt8] = [0, 255, 0, 255]
        let blue: [UInt8] = [255, 0, 0, 255]
        let yellow: [UInt8] = [0, 255, 255, 255]
        let black: [UInt8] = [0, 0, 0, 255]

        let srcWidth = 2
        let srcHeight = 4
        let srcDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: srcWidth,
            height: srcHeight,
            mipmapped: false
        )
        srcDescriptor.usage = [.shaderRead]
        srcDescriptor.storageMode = .shared

        let src = try #require(device.makeTexture(descriptor: srcDescriptor))

        // Row 0: (0,0)=Red, (1,0)=Green
        // Row 1..2: Black
        // Row 3: (0,3)=Blue, (1,3)=Yellow
        let srcPixels: [UInt8] =
            red + green +
            black + black +
            black + black +
            blue + yellow

        src.replace(
            region: MTLRegionMake2D(0, 0, srcWidth, srcHeight),
            mipmapLevel: 0,
            withBytes: srcPixels,
            bytesPerRow: srcWidth * 4
        )

        let dstWidth = 4
        let dstHeight = 2
        let dstDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: dstWidth,
            height: dstHeight,
            mipmapped: false
        )
        dstDescriptor.usage = [.renderTarget, .shaderRead]
        dstDescriptor.storageMode = .shared

        let dst = try #require(device.makeTexture(descriptor: dstDescriptor))
        let dstBytesPerRow = dstWidth * 4

        func pixelAt(x: Int, y: Int, in bytes: [UInt8]) -> [UInt8] {
            let offset = (y * dstWidth + x) * 4
            return Array(bytes[offset..<(offset + 4)])
        }

        // 90 degrees clockwise
        try renderer.renderOffscreen(
            sourceTexture: src,
            targetTexture: dst,
            angle: .clockwise90,
            scalingMode: .aspectFit
        )

        var output90 = [UInt8](repeating: 0, count: dstBytesPerRow * dstHeight)
        dst.getBytes(
            &output90,
            bytesPerRow: dstBytesPerRow,
            from: MTLRegionMake2D(0, 0, dstWidth, dstHeight),
            mipmapLevel: 0
        )

        #expect(pixelAt(x: 0, y: 0, in: output90) == blue)
        #expect(pixelAt(x: 3, y: 0, in: output90) == red)
        #expect(pixelAt(x: 0, y: 1, in: output90) == yellow)
        #expect(pixelAt(x: 3, y: 1, in: output90) == green)

        // 270 degrees clockwise
        try renderer.renderOffscreen(
            sourceTexture: src,
            targetTexture: dst,
            angle: .clockwise270,
            scalingMode: .aspectFit
        )

        var output270 = [UInt8](repeating: 0, count: dstBytesPerRow * dstHeight)
        dst.getBytes(
            &output270,
            bytesPerRow: dstBytesPerRow,
            from: MTLRegionMake2D(0, 0, dstWidth, dstHeight),
            mipmapLevel: 0
        )

        #expect(pixelAt(x: 0, y: 0, in: output270) == green)
        #expect(pixelAt(x: 3, y: 0, in: output270) == yellow)
        #expect(pixelAt(x: 0, y: 1, in: output270) == red)
        #expect(pixelAt(x: 3, y: 1, in: output270) == blue)
    }
}
