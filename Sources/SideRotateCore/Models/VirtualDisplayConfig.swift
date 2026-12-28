import CoreGraphics
import Foundation

/// Defines the resolution, refresh rate, and HiDPI configuration for a portrait
/// virtual display used by SideRotate.
public struct VirtualDisplayPreset: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let width: Int
    public let height: Int
    public let refreshRate: Double
    public let hiDPI: Bool

    public init(
        id: String,
        name: String,
        width: Int,
        height: Int,
        refreshRate: Double,
        hiDPI: Bool
    ) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
        self.refreshRate = refreshRate
        self.hiDPI = hiDPI
    }

    public static let iPad11Portrait = VirtualDisplayPreset(
        id: "ipad-11-portrait",
        name: "iPad Pro 11\" (1668×2388)",
        width: 1668,
        height: 2388,
        refreshRate: 60.0,
        hiDPI: true
    )

    public static let iPad109Portrait = VirtualDisplayPreset(
        id: "ipad-109-portrait",
        name: "iPad Air 10.9\" (1640×2360)",
        width: 1640,
        height: 2360,
        refreshRate: 60.0,
        hiDPI: true
    )

    public static let iPad13Portrait = VirtualDisplayPreset(
        id: "ipad-13-portrait",
        name: "iPad Pro 13\" (2048×2732)",
        width: 2048,
        height: 2732,
        refreshRate: 60.0,
        hiDPI: true
    )

    public static let fhdPortrait = VirtualDisplayPreset(
        id: "fhd-portrait",
        name: "Full HD Retrato (1080×1920)",
        width: 1080,
        height: 1920,
        refreshRate: 60.0,
        hiDPI: true
    )

    public static let hdPortrait = VirtualDisplayPreset(
        id: "hd-portrait",
        name: "HD Retrato (720×1280)",
        width: 720,
        height: 1280,
        refreshRate: 60.0,
        hiDPI: false
    )

    public static let allPresets: [VirtualDisplayPreset] = [
        .iPad11Portrait,
        .iPad109Portrait,
        .iPad13Portrait,
        .fhdPortrait,
        .hdPortrait
    ]

    /// Selects the preset whose portrait aspect ratio best matches the given Sidecar display dimensions.
    public static func recommended(forSidecarWidth width: Int, height: Int) -> VirtualDisplayPreset {
        guard width > 0, height > 0 else {
            return .fhdPortrait
        }

        let landscapeAspect = Double(max(width, height)) / Double(min(width, height))
        return allPresets.min { lhs, rhs in
            let lhsAspect = Double(lhs.height) / Double(lhs.width)
            let rhsAspect = Double(rhs.height) / Double(rhs.width)
            return abs(lhsAspect - landscapeAspect) < abs(rhsAspect - landscapeAspect)
        } ?? .fhdPortrait
    }

    /// Creates a portrait preset matching the native backing pixel dimensions of a Sidecar display.
    public static func nativeMatch(forSidecar display: DisplayInfo) -> VirtualDisplayPreset {
        let rawW = (min(display.backingPixelWidth, display.backingPixelHeight) / 2) * 2
        let rawH = (max(display.backingPixelWidth, display.backingPixelHeight) / 2) * 2
        if rawW >= 400 && rawH > rawW {
            return VirtualDisplayPreset(
                id: "sidecar-native-portrait",
                name: "Nativa do iPad (\(rawW)×\(rawH) Retina)",
                width: rawW,
                height: rawH,
                refreshRate: 60.0,
                hiDPI: display.backingScaleFactor >= 1.5
            )
        }
        return recommended(forSidecarWidth: display.pixelWidth, height: display.pixelHeight)
    }

    /// Returns `true` when height exceeds width (portrait orientation).
    public var isPortrait: Bool {
        height > width
    }

    /// Physical display size in millimeters, derived proportionally at ~264 PPI
    /// for HiDPI presets or ~132 PPI for standard-DPI presets.
    public var sizeInMillimeters: CGSize {
        let ppi = hiDPI ? 264.0 : 132.0
        let widthMM = (Double(width) / ppi) * 25.4
        let heightMM = (Double(height) / ppi) * 25.4
        return CGSize(width: widthMM, height: heightMM)
    }
}

/// Errors raised during virtual display lifecycle management.
public enum VirtualDisplayError: Error, LocalizedError, Equatable {
    case unsupportedOS
    case invalidDimensions
    case creationFailed(String)
    case settingsUpdateFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedOS:
            return "CGVirtualDisplay is not supported on this macOS version."
        case .invalidDimensions:
            return "Virtual display dimensions must be positive and in portrait orientation (height > width) with a positive refresh rate."
        case .creationFailed(let reason):
            return "Failed to create virtual display: \(reason)"
        case .settingsUpdateFailed(let reason):
            return "Failed to update virtual display settings: \(reason)"
        }
    }
}
