import AppKit
import CoreGraphics
import Foundation
import IOKit
import IOKit.graphics

/// Discovers active macOS displays and identifies Sidecar / virtual displays.
public final class DisplayManager: Sendable {
    private static let appleVendorIDs: Set<UInt32> = [0x0610, 0x05ac]

    /// Creates a new display manager.
    public init() {}

    /// Determines whether a display is likely an iPad connected via Sidecar.
    ///
    /// - Parameters:
    ///   - name: Localized or IOKit display name.
    ///   - isBuiltIn: Whether CoreGraphics reports the display as built-in.
    ///   - isVirtual: Whether the display is a SideRotate virtual display.
    ///   - vendorNumber: CoreGraphics vendor identifier.
    /// - Returns: `true` if the display matches Sidecar heuristics.
    public static func detectLikelySidecar(
        name: String,
        isBuiltIn: Bool,
        isVirtual: Bool,
        vendorNumber: UInt32
    ) -> Bool {
        guard !isBuiltIn, !isVirtual else {
            return false
        }

        let lowercased = name.lowercased()
        let hasSidecarName = lowercased.contains("ipad") || lowercased.contains("sidecar")
        if hasSidecarName {
            return true
        }

        // Apple vendor displays with iPad/Sidecar naming are already covered above;
        // retain explicit vendor check for clarity if future heuristics diverge.
        _ = appleVendorIDs.contains(vendorNumber)
        return false
    }

    /// Enumerates all active displays using `CGGetActiveDisplayList`, enriched with `NSScreen` metadata when available.
    ///
    /// - Parameter excludingVirtualDisplayID: Optional virtual display ID to mark as virtual.
    /// - Returns: Array of `DisplayInfo` for all active displays.
    public func connectedDisplays(excludingVirtualDisplayID: CGDirectDisplayID? = nil) -> [DisplayInfo] {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return []
        }

        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &displayIDs, &displayCount) == .success else {
            return []
        }

        let activeIDs = displayIDs.prefix(Int(displayCount))
        let screensByID = Self.mapScreensByDisplayID()

        return activeIDs.map { id in
            let screen = screensByID[id]
            let pixelWidth = Int(CGDisplayPixelsWide(id))
            let pixelHeight = Int(CGDisplayPixelsHigh(id))
            let bounds = CGDisplayBounds(id)
            let frame = screen?.frame ?? bounds

            let backingScaleFactor: CGFloat
            if let screen {
                backingScaleFactor = screen.backingScaleFactor
            } else if bounds.width > 0 {
                backingScaleFactor = CGFloat(pixelWidth) / bounds.width
            } else {
                backingScaleFactor = 1.0
            }

            let mode = CGDisplayCopyDisplayMode(id)
            let backingPixelWidth = mode.map { Int($0.pixelWidth) }
                ?? Int((CGFloat(pixelWidth) * backingScaleFactor).rounded())
            let backingPixelHeight = mode.map { Int($0.pixelHeight) }
                ?? Int((CGFloat(pixelHeight) * backingScaleFactor).rounded())

            let name = screen?.localizedName
                ?? Self.displayNameFromIOKit(displayID: id)
                ?? "Display \(id)"

            let isBuiltIn = CGDisplayIsBuiltin(id) != 0
            let isVirtual = (excludingVirtualDisplayID == id) || name.lowercased().contains("siderotate")
            let vendorNumber = CGDisplayVendorNumber(id)
            let modelNumber = CGDisplayModelNumber(id)
            let serialNumber = CGDisplaySerialNumber(id)
            let isLikelySidecar = Self.detectLikelySidecar(
                name: name,
                isBuiltIn: isBuiltIn,
                isVirtual: isVirtual,
                vendorNumber: vendorNumber
            )

            return DisplayInfo(
                id: id,
                name: name,
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight,
                frame: frame,
                backingScaleFactor: backingScaleFactor,
                isBuiltIn: isBuiltIn,
                isVirtual: isVirtual,
                isLikelySidecar: isLikelySidecar,
                vendorNumber: vendorNumber,
                modelNumber: modelNumber,
                serialNumber: serialNumber,
                backingPixelWidth: backingPixelWidth,
                backingPixelHeight: backingPixelHeight
            )
        }
    }

    /// Returns the first active display likely to be an iPad connected via Sidecar.
    ///
    /// - Parameter excludingVirtualDisplayID: Optional virtual display ID to mark as virtual.
    /// - Returns: The matching `DisplayInfo`, or `nil` if no Sidecar display is found.
    public func findSidecarDisplay(excludingVirtualDisplayID: CGDirectDisplayID? = nil) -> DisplayInfo? {
        connectedDisplays(excludingVirtualDisplayID: excludingVirtualDisplayID)
            .first { $0.isLikelySidecar }
    }

    /// Returns the `DisplayInfo` matching the given CoreGraphics display ID.
    ///
    /// - Parameter displayID: The CoreGraphics display identifier to look up.
    /// - Returns: The matching `DisplayInfo`, or `nil` if the display is not active.
    public func display(for displayID: CGDirectDisplayID) -> DisplayInfo? {
        connectedDisplays().first { $0.id == displayID }
    }

    // MARK: - Private Helpers

    private static func mapScreensByDisplayID() -> [CGDirectDisplayID: NSScreen] {
        var result: [CGDirectDisplayID: NSScreen] = [:]
        let screenNumberKey = NSDeviceDescriptionKey("NSScreenNumber")
        for screen in NSScreen.screens {
            if let number = screen.deviceDescription[screenNumberKey] as? NSNumber {
                result[CGDirectDisplayID(number.uint32Value)] = screen
            }
        }
        return result
    }

    private static func displayNameFromIOKit(displayID: CGDirectDisplayID) -> String? {
        let vendor = CGDisplayVendorNumber(displayID)
        let model = CGDisplayModelNumber(displayID)

        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(0, IOServiceMatching("IODisplayConnect"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }

            guard let info = IODisplayCreateInfoDictionary(
                service,
                IOOptionBits(kIODisplayOnlyPreferredName)
            )?.takeRetainedValue() as? [String: Any] else {
                continue
            }

            let infoVendor = (info[kDisplayVendorID as String] as? NSNumber)?.uint32Value
            let infoModel = (info[kDisplayProductID as String] as? NSNumber)?.uint32Value
            guard infoVendor == vendor, infoModel == model else {
                continue
            }

            if let names = info[kDisplayProductName as String] as? [String: String],
               let preferredName = names.values.first,
               !preferredName.isEmpty {
                return preferredName
            }
        }

        return nil
    }
}
