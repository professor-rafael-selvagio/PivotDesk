import CoreGraphics
import Foundation

/// Orientation of a display derived from its pixel dimensions.
public enum DisplayOrientation: String, Equatable, Sendable {
    case portrait
    case landscape
    case square
}

/// Metadata describing an active macOS display.
public struct DisplayInfo: Identifiable, Equatable, Sendable {
    /// CoreGraphics display identifier.
    public let id: CGDirectDisplayID

    /// Human-readable display name.
    public let name: String

    /// Width of the display in pixels.
    public let pixelWidth: Int

    /// Height of the display in pixels.
    public let pixelHeight: Int

    /// Backing pixel width reported by the active display mode.
    public let backingPixelWidth: Int

    /// Backing pixel height reported by the active display mode.
    public let backingPixelHeight: Int

    /// Display bounds in global screen coordinates (points).
    public let frame: CGRect

    /// Backing scale factor (e.g. `2.0` for Retina displays).
    public let backingScaleFactor: CGFloat

    /// Whether this is a built-in display (e.g. MacBook internal panel).
    public let isBuiltIn: Bool

    /// Whether this display is a SideRotate virtual display.
    public let isVirtual: Bool

    /// Heuristic flag indicating whether this display is likely an iPad connected via Sidecar.
    public let isLikelySidecar: Bool

    /// Hardware vendor identifier from CoreGraphics.
    public let vendorNumber: UInt32

    /// Hardware model identifier from CoreGraphics.
    public let modelNumber: UInt32

    /// Hardware serial number from CoreGraphics.
    public let serialNumber: UInt32

    /// Current orientation computed from `pixelWidth` and `pixelHeight`.
    public var orientation: DisplayOrientation {
        if pixelHeight > pixelWidth {
            return .portrait
        } else if pixelWidth > pixelHeight {
            return .landscape
        } else {
            return .square
        }
    }

    /// Creates a new `DisplayInfo` value.
    public init(
        id: CGDirectDisplayID,
        name: String,
        pixelWidth: Int,
        pixelHeight: Int,
        frame: CGRect,
        backingScaleFactor: CGFloat,
        isBuiltIn: Bool,
        isVirtual: Bool,
        isLikelySidecar: Bool,
        vendorNumber: UInt32,
        modelNumber: UInt32,
        serialNumber: UInt32,
        backingPixelWidth: Int? = nil,
        backingPixelHeight: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.backingPixelWidth = backingPixelWidth ?? pixelWidth
        self.backingPixelHeight = backingPixelHeight ?? pixelHeight
        self.frame = frame
        self.backingScaleFactor = backingScaleFactor
        self.isBuiltIn = isBuiltIn
        self.isVirtual = isVirtual
        self.isLikelySidecar = isLikelySidecar
        self.vendorNumber = vendorNumber
        self.modelNumber = modelNumber
        self.serialNumber = serialNumber
    }
}
