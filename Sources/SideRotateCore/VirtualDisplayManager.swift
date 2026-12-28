import CGVirtualDisplayBridge
import CoreGraphics
import Foundation

/// Manages the lifecycle of a single SideRotate virtual portrait display.
public final class VirtualDisplayManager {
    public private(set) var currentDisplayID: CGDirectDisplayID?
    public private(set) var currentPreset: VirtualDisplayPreset?

    private var handle: SRVirtualDisplayHandle?

    /// Returns `true` when a virtual display is currently created and active.
    public var isActive: Bool {
        handle?.isActive ?? false
    }

    /// Returns `true` when the macOS runtime exposes the `CGVirtualDisplay` APIs.
    public static var isRuntimeSupported: Bool {
        SRVirtualDisplayHandle.isSupported()
    }

    public init() {}

    deinit {
        destroyDisplay()
    }

    /// Creates and activates a new virtual portrait display using the given preset.
    /// Any previously active virtual display is destroyed first.
    @discardableResult
    public func createDisplay(
        preset: VirtualDisplayPreset,
        name: String = "SideRotate Virtual"
    ) throws -> CGDirectDisplayID {
        guard Self.isRuntimeSupported else {
            throw VirtualDisplayError.unsupportedOS
        }

        try validate(preset: preset)

        destroyDisplay()

        do {
            let newHandle = try SRVirtualDisplayHandle(
                name: name,
                width: UInt(preset.width),
                height: UInt(preset.height),
                refreshRate: preset.refreshRate,
                hiDPI: preset.hiDPI,
                sizeInMillimeters: preset.sizeInMillimeters,
                vendorID: 0x5352,   // 'SR'
                productID: 0x0001,
                serialNumber: 0x0001
            )

            self.handle = newHandle
            self.currentDisplayID = newHandle.displayID
            self.currentPreset = preset
            return newHandle.displayID
        } catch {
            throw VirtualDisplayError.creationFailed(error.localizedDescription)
        }
    }

    /// Updates the resolution, refresh rate, and HiDPI mode of the currently
    /// active virtual display.
    public func updatePreset(_ preset: VirtualDisplayPreset) throws {
        try validate(preset: preset)

        guard let handle, handle.isActive else {
            throw VirtualDisplayError.settingsUpdateFailed("No active virtual display.")
        }

        do {
            try handle.applyWidth(
                UInt(preset.width),
                height: UInt(preset.height),
                refreshRate: preset.refreshRate,
                hiDPI: preset.hiDPI
            )
            self.currentPreset = preset
        } catch {
            throw VirtualDisplayError.settingsUpdateFailed(error.localizedDescription)
        }
    }

    /// Tears down the active virtual display and clears all state.
    public func destroyDisplay() {
        handle?.invalidate()
        handle = nil
        currentDisplayID = nil
        currentPreset = nil
    }

    private func validate(preset: VirtualDisplayPreset) throws {
        guard preset.width > 0,
              preset.height > 0,
              preset.isPortrait,
              preset.refreshRate > 0 else {
            throw VirtualDisplayError.invalidDimensions
        }
    }
}
