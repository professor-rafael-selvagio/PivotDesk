import Foundation
import CoreGraphics
import CoreVideo
import Metal
import MetalKit

private struct RotationUniforms {
    var scale: SIMD2<Float>
    var mode: UInt32
    var padding: UInt32 = 0
}

public final class RotationRenderer: NSObject, MTKViewDelegate, @unchecked Sendable {
    public let device: MTLDevice

    private let commandQueue: MTLCommandQueue
    private let textureCache: CVMetalTextureCache
    private let pipelineState: MTLRenderPipelineState
    private let samplerState: MTLSamplerState

    private let stateLock = NSLock()
    private var _rotationAngle: RotationAngle = .clockwise90
    private var _scalingMode: ScalingMode = .aspectFit
    private var latestPixelBuffer: CVPixelBuffer?
    private var _lastRenderDurationMs: Double = 0
    private var renderedFrameCount: Int = 0

    public var lastRenderDurationMs: Double {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _lastRenderDurationMs
    }

    public var rotationAngle: RotationAngle {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _rotationAngle
        }
        set {
            stateLock.lock()
            _rotationAngle = newValue
            stateLock.unlock()
        }
    }

    public var scalingMode: ScalingMode {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _scalingMode
        }
        set {
            stateLock.lock()
            _scalingMode = newValue
            stateLock.unlock()
        }
    }

    private static let clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

    private static let metalShaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct RotationUniforms {
        float2 scale;
        uint mode;
        uint padding;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 outUV;
    };

    vertex VertexOut rotationVertex(
        uint vertexID [[vertex_id]],
        constant RotationUniforms &uniforms [[buffer(0)]]
    ) {
        constexpr float2 quadCorners[4] = {
            float2(-1.0, -1.0),
            float2( 1.0, -1.0),
            float2(-1.0,  1.0),
            float2( 1.0,  1.0)
        };

        float2 ndc = quadCorners[vertexID];

        VertexOut out;
        out.outUV = float2((ndc.x + 1.0) * 0.5, (1.0 - ndc.y) * 0.5);
        out.position = float4(ndc.x * uniforms.scale.x, ndc.y * uniforms.scale.y, 0.0, 1.0);
        return out;
    }

    fragment float4 rotationFragment(
        VertexOut in [[stage_in]],
        texture2d<float> sourceTexture [[texture(0)]],
        sampler textureSampler [[sampler(0)]],
        constant RotationUniforms &uniforms [[buffer(0)]]
    ) {
        float2 outUV = in.outUV;
        float2 srcUV;
        if (uniforms.mode == 0u) {
            // clockwise90
            srcUV = float2(outUV.y, 1.0 - outUV.x);
        } else {
            // clockwise270
            srcUV = float2(1.0 - outUV.y, outUV.x);
        }
        return sourceTexture.sample(textureSampler, srcUV);
    }
    """

    public init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) throws {
        guard let device else {
            throw RotationRendererError.metalDeviceUnavailable
        }
        self.device = device

        guard let commandQueue = device.makeCommandQueue() else {
            throw RotationRendererError.commandQueueCreationFailed
        }
        self.commandQueue = commandQueue

        var cache: CVMetalTextureCache?
        let cacheStatus = CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        guard cacheStatus == kCVReturnSuccess, let textureCache = cache else {
            throw RotationRendererError.textureCacheCreationFailed(cacheStatus)
        }
        self.textureCache = textureCache

        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: Self.metalShaderSource, options: nil)
        } catch {
            throw RotationRendererError.shaderCompilationFailed(error.localizedDescription)
        }

        guard let vertexFunction = library.makeFunction(name: "rotationVertex"),
              let fragmentFunction = library.makeFunction(name: "rotationFragment") else {
            throw RotationRendererError.shaderCompilationFailed("Missing rotationVertex or rotationFragment function.")
        }

        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = vertexFunction
        pipelineDescriptor.fragmentFunction = fragmentFunction
        pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm

        do {
            self.pipelineState = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
        } catch {
            throw RotationRendererError.pipelineCreationFailed(error.localizedDescription)
        }

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge

        guard let samplerState = device.makeSamplerState(descriptor: samplerDescriptor) else {
            throw RotationRendererError.pipelineCreationFailed("Failed to create MTLSamplerState.")
        }
        self.samplerState = samplerState

        super.init()
    }

    public func updateFrame(_ pixelBuffer: CVPixelBuffer) {
        stateLock.lock()
        latestPixelBuffer = pixelBuffer
        stateLock.unlock()
    }

    public func clearFrame() {
        stateLock.lock()
        latestPixelBuffer = nil
        _lastRenderDurationMs = 0
        renderedFrameCount = 0
        stateLock.unlock()
        CVMetalTextureCacheFlush(textureCache, 0)
    }

    public func makeTexture(from pixelBuffer: CVPixelBuffer) -> MTLTexture? {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        guard width > 0, height > 0 else {
            return nil
        }

        var cvTextureOut: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            textureCache,
            pixelBuffer,
            nil,
            .bgra8Unorm,
            width,
            height,
            0,
            &cvTextureOut
        )
        guard status == kCVReturnSuccess, let cvTexture = cvTextureOut else {
            return nil
        }
        return CVMetalTextureGetTexture(cvTexture)
    }

    public func renderOffscreen(
        sourceTexture: MTLTexture,
        targetTexture: MTLTexture,
        angle: RotationAngle? = nil,
        scalingMode: ScalingMode? = nil
    ) throws {
        let startTime = CFAbsoluteTimeGetCurrent()
        let (currentAngle, currentScaling) = currentConfigSnapshot()
        let effectiveAngle = angle ?? currentAngle
        let effectiveScaling = scalingMode ?? currentScaling

        let renderPassDescriptor = MTLRenderPassDescriptor()
        renderPassDescriptor.colorAttachments[0].texture = targetTexture
        renderPassDescriptor.colorAttachments[0].loadAction = .clear
        renderPassDescriptor.colorAttachments[0].storeAction = .store
        renderPassDescriptor.colorAttachments[0].clearColor = Self.clearColor

        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            throw RotationRendererError.commandQueueCreationFailed
        }

        encodeRotationDraw(
            encoder: encoder,
            sourceTexture: sourceTexture,
            targetWidth: targetTexture.width,
            targetHeight: targetTexture.height,
            angle: effectiveAngle,
            scalingMode: effectiveScaling
        )

        encoder.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        let durationMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
        recordRenderedFrame(durationMs: durationMs)
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // Aspect scaling is computed dynamically per draw call from drawable dimensions.
    }

    public func draw(in view: MTKView) {
        guard let renderPassDescriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable else {
            return
        }

        let startTime = CFAbsoluteTimeGetCurrent()
        renderPassDescriptor.colorAttachments[0].loadAction = .clear
        renderPassDescriptor.colorAttachments[0].storeAction = .store
        renderPassDescriptor.colorAttachments[0].clearColor = Self.clearColor

        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            return
        }

        let (pixelBuffer, angle, scaling) = currentDrawSnapshot()
        var didRenderFrame = false
        if let pixelBuffer, let sourceTexture = makeTexture(from: pixelBuffer) {
            let targetWidth = max(Int(view.drawableSize.width), drawable.texture.width)
            let targetHeight = max(Int(view.drawableSize.height), drawable.texture.height)
            encodeRotationDraw(
                encoder: encoder,
                sourceTexture: sourceTexture,
                targetWidth: targetWidth,
                targetHeight: targetHeight,
                angle: angle,
                scalingMode: scaling
            )
            didRenderFrame = true
        }

        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()

        if didRenderFrame {
            let durationMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
            recordRenderedFrame(durationMs: durationMs)
        }
    }

    private func recordRenderedFrame(durationMs: Double) {
        stateLock.lock()
        _lastRenderDurationMs = durationMs
        renderedFrameCount += 1
        let shouldFlush = renderedFrameCount >= 120
        if shouldFlush {
            renderedFrameCount = 0
        }
        stateLock.unlock()

        if shouldFlush {
            CVMetalTextureCacheFlush(textureCache, 0)
        }
    }

    private func currentConfigSnapshot() -> (RotationAngle, ScalingMode) {
        stateLock.lock()
        let angle = _rotationAngle
        let scaling = _scalingMode
        stateLock.unlock()
        return (angle, scaling)
    }

    private func currentDrawSnapshot() -> (CVPixelBuffer?, RotationAngle, ScalingMode) {
        stateLock.lock()
        let buffer = latestPixelBuffer
        let angle = _rotationAngle
        let scaling = _scalingMode
        stateLock.unlock()
        return (buffer, angle, scaling)
    }

    private func encodeRotationDraw(
        encoder: MTLRenderCommandEncoder,
        sourceTexture: MTLTexture,
        targetWidth: Int,
        targetHeight: Int,
        angle: RotationAngle,
        scalingMode: ScalingMode
    ) {
        let aspectScale = RotationMath.computeNDCScale(
            sourceWidth: sourceTexture.width,
            sourceHeight: sourceTexture.height,
            targetWidth: targetWidth,
            targetHeight: targetHeight,
            angle: angle,
            scalingMode: scalingMode
        )

        var uniforms = RotationUniforms(
            scale: SIMD2<Float>(aspectScale.scaleX, aspectScale.scaleY),
            mode: angle.shaderMode
        )

        encoder.setRenderPipelineState(pipelineState)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<RotationUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<RotationUniforms>.stride, index: 0)
        encoder.setFragmentTexture(sourceTexture, index: 0)
        encoder.setFragmentSamplerState(samplerState, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }
}
