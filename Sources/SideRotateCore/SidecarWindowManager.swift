import AppKit
import CoreGraphics
import Metal
import MetalKit

/// Errors raised when presenting or managing the Sidecar output window.
public enum SidecarWindowError: Error, LocalizedError, Equatable {
    case screenNotFound(CGDirectDisplayID)

    public var errorDescription: String? {
        switch self {
        case .screenNotFound(let displayID):
            return "NSScreen for display \(displayID) was not found."
        }
    }
}

/// Borderless window that resists AppKit's menu-bar frame constraining on secondary displays.
private final class SidecarFullscreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages a borderless fullscreen Metal window on the target Sidecar display.
@MainActor
public final class SidecarWindowManager {
    public private(set) var targetDisplayID: CGDirectDisplayID?

    public var isShowing: Bool {
        window != nil
    }

    public var onTargetDisplayDisconnected: (() -> Void)?

    private var window: NSWindow?
    private var mtkView: MTKView?
    private var screenObserver: NSObjectProtocol?

    public init() {}

    /// Presents a borderless fullscreen `MTKView` window on the specified display.
    public func show(onDisplayID displayID: CGDirectDisplayID, renderer: RotationRenderer) throws {
        guard let screen = Self.screen(for: displayID) else {
            throw SidecarWindowError.screenNotFound(displayID)
        }

        closeWindow()

        let window = SidecarFullscreenWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true

        let mtkView = MTKView(
            frame: NSRect(origin: .zero, size: screen.frame.size),
            device: renderer.device
        )
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        mtkView.framebufferOnly = true
        mtkView.isPaused = true
        mtkView.enableSetNeedsDisplay = true
        mtkView.delegate = renderer
        mtkView.autoresizingMask = [.width, .height]
        mtkView.wantsLayer = true
        mtkView.layer?.contentsScale = screen.backingScaleFactor
        mtkView.drawableSize = CGSize(
            width: screen.frame.width * screen.backingScaleFactor,
            height: screen.frame.height * screen.backingScaleFactor
        )

        window.contentView = mtkView
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()

        self.window = window
        self.mtkView = mtkView
        self.targetDisplayID = displayID

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let trackedDisplayID = self.targetDisplayID else {
                    return
                }
                if let updatedScreen = Self.screen(for: trackedDisplayID) {
                    self.window?.setFrame(updatedScreen.frame, display: true)
                    self.mtkView?.layer?.contentsScale = updatedScreen.backingScaleFactor
                    self.mtkView?.drawableSize = CGSize(
                        width: updatedScreen.frame.width * updatedScreen.backingScaleFactor,
                        height: updatedScreen.frame.height * updatedScreen.backingScaleFactor
                    )
                } else {
                    self.closeWindow()
                    self.onTargetDisplayDisconnected?()
                }
            }
        }
    }

    /// Marks the `MTKView` as needing a redraw on the next display cycle.
    public func requestRedraw() {
        guard let mtkView else { return }
        mtkView.setNeedsDisplay(mtkView.bounds)
    }

    /// Closes the Sidecar window, removes screen observers, and clears references.
    public func closeWindow() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }

        mtkView?.delegate = nil
        window?.close()
        window = nil
        mtkView = nil
        targetDisplayID = nil
    }

    private static func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return NSScreen.screens.first { screen in
            if let directID = screen.deviceDescription[key] as? CGDirectDisplayID {
                return directID == displayID
            }
            if let number = screen.deviceDescription[key] as? NSNumber {
                return CGDirectDisplayID(number.uint32Value) == displayID
            }
            return false
        }
    }
}
