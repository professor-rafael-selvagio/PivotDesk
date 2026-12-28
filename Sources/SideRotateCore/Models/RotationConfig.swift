import Foundation
import CoreGraphics

public enum RotationAngle: Int, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case clockwise90 = 90
    case clockwise270 = 270

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .clockwise90:
            return "90°"
        case .clockwise270:
            return "270°"
        }
    }

    public var shaderMode: UInt32 {
        switch self {
        case .clockwise90:
            return 0
        case .clockwise270:
            return 1
        }
    }
}

public enum ScalingMode: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case aspectFit
    case aspectFill

    public var id: String { rawValue }
}

public struct AspectScale: Equatable, Sendable {
    public let scaleX: Float
    public let scaleY: Float

    public init(scaleX: Float, scaleY: Float) {
        self.scaleX = scaleX
        self.scaleY = scaleY
    }
}

public enum RotationMath {
    public static func rotatedSize(sourceWidth: Int, sourceHeight: Int, angle: RotationAngle) -> CGSize {
        CGSize(width: sourceHeight, height: sourceWidth)
    }

    public static func computeNDCScale(
        sourceWidth: Int,
        sourceHeight: Int,
        targetWidth: Int,
        targetHeight: Int,
        angle: RotationAngle,
        scalingMode: ScalingMode = .aspectFit
    ) -> AspectScale {
        guard sourceWidth > 0, sourceHeight > 0, targetWidth > 0, targetHeight > 0 else {
            return AspectScale(scaleX: 1.0, scaleY: 1.0)
        }

        let rot = rotatedSize(sourceWidth: sourceWidth, sourceHeight: sourceHeight, angle: angle)
        let contentAspect = rot.width / rot.height
        let targetAspect = CGFloat(targetWidth) / CGFloat(targetHeight)

        switch scalingMode {
        case .aspectFit:
            if contentAspect > targetAspect {
                return AspectScale(scaleX: 1.0, scaleY: Float(targetAspect / contentAspect))
            } else {
                return AspectScale(scaleX: Float(contentAspect / targetAspect), scaleY: 1.0)
            }
        case .aspectFill:
            if contentAspect > targetAspect {
                return AspectScale(scaleX: Float(contentAspect / targetAspect), scaleY: 1.0)
            } else {
                return AspectScale(scaleX: 1.0, scaleY: Float(targetAspect / contentAspect))
            }
        }
    }
}

public enum RotationRendererError: Error, LocalizedError, Equatable {
    case metalDeviceUnavailable
    case commandQueueCreationFailed
    case textureCacheCreationFailed(Int32)
    case shaderCompilationFailed(String)
    case pipelineCreationFailed(String)
    case textureCreationFailed

    public var errorDescription: String? {
        switch self {
        case .metalDeviceUnavailable:
            return "Metal device is unavailable."
        case .commandQueueCreationFailed:
            return "Failed to create Metal command queue."
        case .textureCacheCreationFailed(let status):
            return "Failed to create CVMetalTextureCache (status: \(status))."
        case .shaderCompilationFailed(let message):
            return "Failed to compile Metal shaders: \(message)"
        case .pipelineCreationFailed(let message):
            return "Failed to create Metal render pipeline state: \(message)"
        case .textureCreationFailed:
            return "Failed to create Metal texture from pixel buffer."
        }
    }
}
