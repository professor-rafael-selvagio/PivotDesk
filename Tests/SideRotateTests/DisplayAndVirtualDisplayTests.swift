import CoreGraphics
import Testing
@testable import SideRotateCore
import CGVirtualDisplayBridge

@Suite("Display and VirtualDisplay Tests")
struct DisplayAndVirtualDisplayTests {

    @Test("All presets are portrait and have valid physical dimensions")
    func allPresetsArePortraitAndValid() {
        #expect(!VirtualDisplayPreset.allPresets.isEmpty)
        for preset in VirtualDisplayPreset.allPresets {
            #expect(preset.isPortrait, "Preset \(preset.id) should be portrait")
            #expect(preset.width > 0)
            #expect(preset.height > preset.width)
            #expect(preset.refreshRate > 0)
            let mm = preset.sizeInMillimeters
            #expect(mm.width > 0)
            #expect(mm.height > mm.width)
        }
    }

    @Test("CGVirtualDisplay runtime is supported on this macOS host")
    func virtualDisplayRuntimeSupported() {
        #expect(SRVirtualDisplayHandle.isSupported())
        #expect(VirtualDisplayManager.isRuntimeSupported)
    }

    @Test("VirtualDisplayManager rejects landscape and zero dimensions")
    func virtualDisplayRejectsInvalidDimensions() {
        let manager = VirtualDisplayManager()

        let landscapePreset = VirtualDisplayPreset(
            id: "invalid-landscape",
            name: "Invalid Landscape",
            width: 1920,
            height: 1080,
            refreshRate: 60.0,
            hiDPI: true
        )
        #expect(throws: VirtualDisplayError.invalidDimensions) {
            try manager.createDisplay(preset: landscapePreset)
        }

        let zeroPreset = VirtualDisplayPreset(
            id: "invalid-zero",
            name: "Invalid Zero",
            width: 0,
            height: 100,
            refreshRate: 60.0,
            hiDPI: false
        )
        #expect(throws: VirtualDisplayError.invalidDimensions) {
            try manager.createDisplay(preset: zeroPreset)
        }
    }

    @Test("Sidecar detection heuristic identifies iPad/Sidecar and excludes built-in/virtual/generic displays")
    func detectLikelySidecarHeuristic() {
        #expect(DisplayManager.detectLikelySidecar(name: "iPad (2)", isBuiltIn: false, isVirtual: false, vendorNumber: 0x0610))
        #expect(DisplayManager.detectLikelySidecar(name: "Sidecar Display", isBuiltIn: false, isVirtual: false, vendorNumber: 0x05ac))
        #expect(!DisplayManager.detectLikelySidecar(name: "Color LCD", isBuiltIn: true, isVirtual: false, vendorNumber: 0x0610))
        #expect(!DisplayManager.detectLikelySidecar(name: "SideRotate Virtual", isBuiltIn: false, isVirtual: true, vendorNumber: 0x5352))
        #expect(!DisplayManager.detectLikelySidecar(name: "DELL U2720Q", isBuiltIn: false, isVirtual: false, vendorNumber: 0x10ac))
    }
}
