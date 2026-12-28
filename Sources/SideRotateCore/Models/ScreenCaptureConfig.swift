import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation

/// Configuration for ScreenCaptureKit display capture.
public struct ScreenCaptureConfig: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let targetFPS: Int
    public let showsCursor: Bool
    public let queueDepth: Int
    public let pixelFormat: OSType

    public var minimumFrameInterval: CMTime {
        CMTime(value: 1, timescale: CMTimeScale(max(1, targetFPS)))
    }

    public init(
        width: Int,
        height: Int,
        targetFPS: Int = 60,
        showsCursor: Bool = true,
        queueDepth: Int = 3,
        pixelFormat: OSType = kCVPixelFormatType_32BGRA
    ) {
        self.width = width
        self.height = height
        self.targetFPS = targetFPS
        self.showsCursor = showsCursor
        self.queueDepth = queueDepth
        self.pixelFormat = pixelFormat
    }

    /// Creates a capture configuration matching a `VirtualDisplayPreset`.
    public static func from(
        preset: VirtualDisplayPreset,
        showsCursor: Bool = true,
        queueDepth: Int = 3
    ) -> ScreenCaptureConfig {
        ScreenCaptureConfig(
            width: preset.width,
            height: preset.height,
            targetFPS: Int(preset.refreshRate.rounded()),
            showsCursor: showsCursor,
            queueDepth: queueDepth
        )
    }
}

/// A single video frame captured from ScreenCaptureKit.
public struct CapturedFrame: @unchecked Sendable {
    public let pixelBuffer: CVPixelBuffer
    public let width: Int
    public let height: Int
    public let hasIOSurface: Bool
    public let presentationTime: CMTime
    public let displayID: CGDirectDisplayID

    public init(
        pixelBuffer: CVPixelBuffer,
        width: Int,
        height: Int,
        hasIOSurface: Bool,
        presentationTime: CMTime,
        displayID: CGDirectDisplayID
    ) {
        self.pixelBuffer = pixelBuffer
        self.width = width
        self.height = height
        self.hasIOSurface = hasIOSurface
        self.presentationTime = presentationTime
        self.displayID = displayID
    }
}

/// Live statistics for an active or completed screen capture session.
public struct CaptureStats: Equatable, Sendable {
    public let framesReceived: Int
    public let skippedFrames: Int
    public let currentFPS: Double
    public let lastFrameWidth: Int
    public let lastFrameHeight: Int

    public init(
        framesReceived: Int = 0,
        skippedFrames: Int = 0,
        currentFPS: Double = 0,
        lastFrameWidth: Int = 0,
        lastFrameHeight: Int = 0
    ) {
        self.framesReceived = framesReceived
        self.skippedFrames = skippedFrames
        self.currentFPS = currentFPS
        self.lastFrameWidth = lastFrameWidth
        self.lastFrameHeight = lastFrameHeight
    }
}

/// Errors raised during ScreenCaptureKit setup and streaming.
public enum ScreenCaptureError: Error, LocalizedError, Equatable {
    case permissionDenied
    case displayNotFound(CGDirectDisplayID)
    case invalidConfiguration(String)
    case alreadyRunning
    case streamFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is not granted."
        case .displayNotFound(let displayID):
            return "Display \(displayID) was not found in shareable content."
        case .invalidConfiguration(let reason):
            return "Invalid screen capture configuration: \(reason)"
        case .alreadyRunning:
            return "Screen capture is already running."
        case .streamFailed(let reason):
            return "Screen capture stream failed: \(reason)"
        }
    }
}

/// Thread-safe sliding-window FPS counter.
public final class FPSCounter: @unchecked Sendable {
    private let lock = NSLock()
    private let windowSeconds: TimeInterval
    private var timestamps: [TimeInterval] = []
    private var _totalFrames: Int = 0

    public init(windowSeconds: TimeInterval = 1.0) {
        self.windowSeconds = windowSeconds > 0 ? windowSeconds : 1.0
    }

    @discardableResult
    public func recordFrame(at timestamp: TimeInterval = CFAbsoluteTimeGetCurrent()) -> Double {
        lock.lock()
        defer { lock.unlock() }

        _totalFrames += 1
        timestamps.append(timestamp)
        pruneTimestamps(at: timestamp)
        return Double(timestamps.count) / windowSeconds
    }

    public func currentFPS(at timestamp: TimeInterval = CFAbsoluteTimeGetCurrent()) -> Double {
        lock.lock()
        defer { lock.unlock() }

        pruneTimestamps(at: timestamp)
        return Double(timestamps.count) / windowSeconds
    }

    public var totalFrames: Int {
        lock.lock()
        defer { lock.unlock() }
        return _totalFrames
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        timestamps.removeAll()
        _totalFrames = 0
    }

    private func pruneTimestamps(at timestamp: TimeInterval) {
        let cutoff = timestamp - windowSeconds
        timestamps.removeAll { $0 <= cutoff }
    }
}
