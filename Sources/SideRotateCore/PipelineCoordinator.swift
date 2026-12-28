import CoreGraphics
import Foundation

/// Represents the lifecycle state of the SideRotate end-to-end pipeline.
public enum PipelineState: Equatable, Sendable {
    case idle
    case starting
    case running(virtualDisplayID: CGDirectDisplayID, targetDisplayID: CGDirectDisplayID)
    case stopping
    case failed(String)
}

/// Configuration for starting the SideRotate capture-and-rotation pipeline.
public struct PipelineConfiguration: Equatable, Sendable {
    public var preset: VirtualDisplayPreset
    public var rotationAngle: RotationAngle
    public var scalingMode: ScalingMode
    public var targetDisplayID: CGDirectDisplayID?
    public var targetFPS: Int
    public var showsCursor: Bool

    public init(
        preset: VirtualDisplayPreset = .fhdPortrait,
        rotationAngle: RotationAngle = .clockwise90,
        scalingMode: ScalingMode = .aspectFit,
        targetDisplayID: CGDirectDisplayID? = nil,
        targetFPS: Int = 60,
        showsCursor: Bool = true
    ) {
        self.preset = preset
        self.rotationAngle = rotationAngle
        self.scalingMode = scalingMode
        self.targetDisplayID = targetDisplayID
        self.targetFPS = targetFPS
        self.showsCursor = showsCursor
    }
}

/// Errors raised by `PipelineCoordinator` during startup or state transitions.
public enum PipelineError: Error, LocalizedError, Equatable {
    case sidecarDisplayNotFound
    case alreadyRunning

    public var errorDescription: String? {
        switch self {
        case .sidecarDisplayNotFound:
            return "No Sidecar target display was found."
        case .alreadyRunning:
            return "The SideRotate pipeline is already running or starting."
        }
    }
}

/// Coordinates virtual display creation, ScreenCaptureKit capture, Metal rotation rendering,
/// and Sidecar window presentation.
@MainActor
public final class PipelineCoordinator {
    public let displayManager: DisplayManager
    public let virtualDisplayManager: VirtualDisplayManager
    public let captureManager: ScreenCaptureManager
    public let windowManager: SidecarWindowManager

    public private(set) var renderer: RotationRenderer?
    public private(set) var state: PipelineState = .idle
    public private(set) var activeConfiguration: PipelineConfiguration?

    public var lastRenderDurationMs: Double {
        renderer?.lastRenderDurationMs ?? 0
    }

    public var onStateChange: ((PipelineState) -> Void)?
    public var onStatsUpdate: ((CaptureStats) -> Void)?

    private nonisolated let redrawLock = NSLock()
    private nonisolated(unsafe) var hasPendingRedraw = false

    public init(
        displayManager: DisplayManager = DisplayManager(),
        virtualDisplayManager: VirtualDisplayManager = VirtualDisplayManager(),
        captureManager: ScreenCaptureManager = ScreenCaptureManager(),
        windowManager: SidecarWindowManager? = nil
    ) {
        self.displayManager = displayManager
        self.virtualDisplayManager = virtualDisplayManager
        self.captureManager = captureManager
        self.windowManager = windowManager ?? SidecarWindowManager()
    }

    /// Starts the end-to-end virtual display, capture, rotation, and Sidecar window pipeline.
    public func start(configuration: PipelineConfiguration) async throws {
        switch state {
        case .running, .starting:
            throw PipelineError.alreadyRunning
        case .idle, .stopping, .failed:
            break
        }

        setState(.starting)

        guard let targetID = configuration.targetDisplayID ?? displayManager.findSidecarDisplay()?.id else {
            let error = PipelineError.sidecarDisplayNotFound
            setState(.failed(error.localizedDescription))
            throw error
        }

        do {
            let activeRenderer: RotationRenderer
            if let existingRenderer = renderer {
                activeRenderer = existingRenderer
            } else {
                let newRenderer = try RotationRenderer()
                renderer = newRenderer
                activeRenderer = newRenderer
            }

            activeRenderer.rotationAngle = configuration.rotationAngle
            activeRenderer.scalingMode = configuration.scalingMode

            let virtualID = try virtualDisplayManager.createDisplay(preset: configuration.preset)
            try windowManager.show(onDisplayID: targetID, renderer: activeRenderer)

            captureManager.onFrame = { [weak self, weak activeRenderer] frame in
                activeRenderer?.updateFrame(frame.pixelBuffer)
                self?.scheduleRedraw()
            }

            captureManager.onStatsUpdate = { [weak self] stats in
                Task { @MainActor in
                    self?.onStatsUpdate?(stats)
                }
            }

            windowManager.onTargetDisplayDisconnected = { [weak self] in
                Task { @MainActor in
                    await self?.stop()
                }
            }

            let captureConfig = ScreenCaptureConfig(
                width: configuration.preset.width,
                height: configuration.preset.height,
                targetFPS: configuration.targetFPS,
                showsCursor: configuration.showsCursor
            )
            try await captureManager.startCapture(displayID: virtualID, config: captureConfig)

            activeConfiguration = configuration
            setState(.running(virtualDisplayID: virtualID, targetDisplayID: targetID))
        } catch {
            await rollback()
            setState(.failed(error.localizedDescription))
            throw error
        }
    }

    /// Stops capture, closes the Sidecar window, clears renderer state, and destroys the virtual display.
    public func stop() async {
        setState(.stopping)
        await rollback()
        setState(.idle)
    }

    /// Updates the active rotation angle and requests a redraw.
    public func setRotationAngle(_ angle: RotationAngle) {
        renderer?.rotationAngle = angle
        activeConfiguration?.rotationAngle = angle
        windowManager.requestRedraw()
    }

    /// Updates the active scaling mode and requests a redraw.
    public func setScalingMode(_ mode: ScalingMode) {
        renderer?.scalingMode = mode
        activeConfiguration?.scalingMode = mode
        windowManager.requestRedraw()
    }

    /// Stops the pipeline and resets the active configuration to `nil`.
    public func restoreDefaults() async {
        await stop()
        activeConfiguration = nil
    }

    private nonisolated func withRedrawLock<T>(_ body: () -> T) -> T {
        redrawLock.lock()
        defer { redrawLock.unlock() }
        return body()
    }

    private func rollback() async {
        captureManager.onFrame = nil
        captureManager.onStatsUpdate = nil
        windowManager.onTargetDisplayDisconnected = nil
        withRedrawLock {
            hasPendingRedraw = false
        }
        await captureManager.stopCapture()
        windowManager.closeWindow()
        renderer?.clearFrame()
        virtualDisplayManager.destroyDisplay()
    }

    private nonisolated func scheduleRedraw() {
        let shouldDispatch = withRedrawLock { () -> Bool in
            guard !hasPendingRedraw else { return false }
            hasPendingRedraw = true
            return true
        }

        guard shouldDispatch else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.withRedrawLock {
                self.hasPendingRedraw = false
            }
            self.windowManager.requestRedraw()
        }
    }

    private func setState(_ newState: PipelineState) {
        state = newState
        onStateChange?(newState)
    }
}
