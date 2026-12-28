import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit

/// Captures frames from a target display using `ScreenCaptureKit`.
public final class ScreenCaptureManager: NSObject, @unchecked Sendable, SCStreamOutput, SCStreamDelegate {
    private let stateLock = NSLock()
    private let captureQueue = DispatchQueue(label: "com.siderotate.screencapture", qos: .userInteractive)
    private let fpsCounter = FPSCounter()

    private var stream: SCStream?
    private var activeDisplayID: CGDirectDisplayID?
    private var _isCapturing = false
    private var framesReceived = 0
    private var skippedFrames = 0
    private var lastFrameWidth = 0
    private var lastFrameHeight = 0
    private var lastStatsEmitTime: CFAbsoluteTime = 0

    private var _onFrame: ((CapturedFrame) -> Void)?
    private var _onError: ((Error) -> Void)?
    private var _onStatsUpdate: ((CaptureStats) -> Void)?

    public var onFrame: ((CapturedFrame) -> Void)? {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _onFrame
        }
        set {
            stateLock.lock()
            defer { stateLock.unlock() }
            _onFrame = newValue
        }
    }

    public var onError: ((Error) -> Void)? {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _onError
        }
        set {
            stateLock.lock()
            defer { stateLock.unlock() }
            _onError = newValue
        }
    }

    public var onStatsUpdate: ((CaptureStats) -> Void)? {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _onStatsUpdate
        }
        set {
            stateLock.lock()
            defer { stateLock.unlock() }
            _onStatsUpdate = newValue
        }
    }

    public var isCapturing: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _isCapturing
    }

    public override init() {
        super.init()
    }

    public static func hasScreenRecordingPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    public static func requestScreenRecordingPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public func currentStats() -> CaptureStats {
        stateLock.lock()
        let frames = framesReceived
        let skipped = skippedFrames
        let width = lastFrameWidth
        let height = lastFrameHeight
        stateLock.unlock()

        return CaptureStats(
            framesReceived: frames,
            skippedFrames: skipped,
            currentFPS: fpsCounter.currentFPS(),
            lastFrameWidth: width,
            lastFrameHeight: height
        )
    }

    public func startCapture(
        displayID: CGDirectDisplayID,
        config: ScreenCaptureConfig,
        maxDisplayLookupAttempts: Int = 10,
        lookupIntervalNanoseconds: UInt64 = 150_000_000
    ) async throws {
        guard config.width > 0, config.height > 0, config.targetFPS > 0, config.queueDepth > 0 else {
            throw ScreenCaptureError.invalidConfiguration(
                "width, height, targetFPS, and queueDepth must all be greater than 0."
            )
        }

        let alreadyRunning = withStateLock { _isCapturing }

        if alreadyRunning {
            throw ScreenCaptureError.alreadyRunning
        }

        let targetDisplay = try await findDisplay(
            displayID: displayID,
            maxAttempts: max(1, maxDisplayLookupAttempts),
            intervalNanoseconds: lookupIntervalNanoseconds
        )

        let streamConfig = SCStreamConfiguration()
        if let mode = CGDisplayCopyDisplayMode(displayID),
           mode.pixelWidth > 0,
           mode.pixelHeight > 0 {
            streamConfig.width = max(config.width, mode.pixelWidth)
            streamConfig.height = max(config.height, mode.pixelHeight)
        } else {
            streamConfig.width = config.width
            streamConfig.height = config.height
        }
        streamConfig.minimumFrameInterval = config.minimumFrameInterval
        streamConfig.pixelFormat = config.pixelFormat
        streamConfig.showsCursor = config.showsCursor
        streamConfig.queueDepth = config.queueDepth
        streamConfig.scalesToFit = true

        let filter = SCContentFilter(display: targetDisplay, excludingWindows: [])
        let newStream = SCStream(filter: filter, configuration: streamConfig, delegate: self)

        do {
            try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)
        } catch {
            throw ScreenCaptureError.streamFailed(error.localizedDescription)
        }

        fpsCounter.reset()

        let didAcquireStart = withStateLock { () -> Bool in
            if _isCapturing {
                return false
            }
            stream = newStream
            activeDisplayID = displayID
            _isCapturing = true
            framesReceived = 0
            skippedFrames = 0
            lastFrameWidth = 0
            lastFrameHeight = 0
            lastStatsEmitTime = 0
            return true
        }
        if !didAcquireStart {
            try? newStream.removeStreamOutput(self, type: .screen)
            throw ScreenCaptureError.alreadyRunning
        }

        do {
            try await newStream.startCapture()
        } catch {
            withStateLock {
                if stream === newStream {
                    stream = nil
                    activeDisplayID = nil
                    _isCapturing = false
                }
            }
            try? newStream.removeStreamOutput(self, type: .screen)
            throw ScreenCaptureError.streamFailed(error.localizedDescription)
        }
    }

    public func stopCapture() async {
        let activeStream = withStateLock { () -> SCStream? in
            let active = stream
            stream = nil
            activeDisplayID = nil
            _isCapturing = false
            return active
        }

        guard let activeStream else { return }
        try? await activeStream.stopCapture()
        try? activeStream.removeStreamOutput(self, type: .screen)
    }

    // MARK: - SCStreamOutput

    public func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        autoreleasepool {
            guard type == .screen, CMSampleBufferIsValid(sampleBuffer) else {
                return
            }

            guard let attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(
                sampleBuffer,
                createIfNecessary: false
            ) as? [[SCStreamFrameInfo: Any]],
                let attachments = attachmentsArray.first,
                let statusRaw = attachments[.status] as? Int,
                let status = SCFrameStatus(rawValue: statusRaw)
            else {
                recordSkippedFrame()
                return
            }

            guard status == .complete else {
                recordSkippedFrame()
                return
            }

            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                recordSkippedFrame()
                return
            }

            let width = CVPixelBufferGetWidth(pixelBuffer)
            let height = CVPixelBufferGetHeight(pixelBuffer)
            let hasIOSurface = CVPixelBufferGetIOSurface(pixelBuffer) != nil
            let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let fps = fpsCounter.recordFrame()
            let now = CFAbsoluteTimeGetCurrent()

            stateLock.lock()
            framesReceived += 1
            lastFrameWidth = width
            lastFrameHeight = height
            let shouldEmitStats = framesReceived == 1 || (now - lastStatsEmitTime) >= 0.25
            if shouldEmitStats {
                lastStatsEmitTime = now
            }
            let stats = shouldEmitStats ? CaptureStats(
                framesReceived: framesReceived,
                skippedFrames: skippedFrames,
                currentFPS: fps,
                lastFrameWidth: width,
                lastFrameHeight: height
            ) : nil
            let displayID = activeDisplayID ?? kCGNullDirectDisplay
            let frameHandler = _onFrame
            let statsHandler = shouldEmitStats ? _onStatsUpdate : nil
            stateLock.unlock()

            let frame = CapturedFrame(
                pixelBuffer: pixelBuffer,
                width: width,
                height: height,
                hasIOSurface: hasIOSurface,
                presentationTime: presentationTime,
                displayID: displayID
            )

            frameHandler?(frame)
            if let stats {
                statsHandler?(stats)
            }
        }
    }

    // MARK: - SCStreamDelegate

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        stateLock.lock()
        if self.stream === stream {
            self.stream = nil
            self.activeDisplayID = nil
            self._isCapturing = false
        }
        let errorHandler = _onError
        stateLock.unlock()

        errorHandler?(error)
    }

    // MARK: - Private Helpers

    private func withStateLock<T>(_ body: () -> T) -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body()
    }

    private func findDisplay(
        displayID: CGDirectDisplayID,
        maxAttempts: Int,
        intervalNanoseconds: UInt64
    ) async throws -> SCDisplay {
        for attempt in 0..<maxAttempts {
            let content: SCShareableContent
            do {
                content = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: false
                )
            } catch {
                let nsError = error as NSError
                let lowered = error.localizedDescription.lowercased()
                if nsError.code == SCStreamError.userDeclined.rawValue
                    || lowered.contains("declined")
                    || lowered.contains("tcc")
                    || lowered.contains("permission") {
                    _ = Self.requestScreenRecordingPermission()
                    throw ScreenCaptureError.permissionDenied
                }
                throw ScreenCaptureError.streamFailed(error.localizedDescription)
            }

            if let matched = content.displays.first(where: { $0.displayID == displayID }) {
                return matched
            }

            if attempt < maxAttempts - 1 {
                try await Task.sleep(nanoseconds: intervalNanoseconds)
            }
        }

        throw ScreenCaptureError.displayNotFound(displayID)
    }

    private func recordSkippedFrame() {
        stateLock.lock()
        skippedFrames += 1
        let stats = CaptureStats(
            framesReceived: framesReceived,
            skippedFrames: skippedFrames,
            currentFPS: fpsCounter.currentFPS(),
            lastFrameWidth: lastFrameWidth,
            lastFrameHeight: lastFrameHeight
        )
        let statsHandler = _onStatsUpdate
        stateLock.unlock()

        statsHandler?(stats)
    }
}
