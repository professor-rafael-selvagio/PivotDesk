// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SideRotate",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SideRotateCore",
            targets: ["SideRotateCore"]
        ),
        .executable(
            name: "SideRotatePhase2CLI",
            targets: ["SideRotatePhase2CLI"]
        ),
        .executable(
            name: "SideRotatePhase3CLI",
            targets: ["SideRotatePhase3CLI"]
        ),
        .executable(
            name: "SideRotatePhase5CLI",
            targets: ["SideRotatePhase5CLI"]
        ),
        .executable(
            name: "SideRotate",
            targets: ["SideRotateApp"]
        )
    ],
    targets: [
        .target(
            name: "CGVirtualDisplayBridge",
            path: "Sources/CGVirtualDisplayBridge",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Foundation")
            ]
        ),
        .target(
            name: "SideRotateCore",
            dependencies: ["CGVirtualDisplayBridge"],
            path: "Sources/SideRotateCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("IOKit"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("ScreenCaptureKit")
            ]
        ),
        .executableTarget(
            name: "SideRotatePhase2CLI",
            dependencies: ["SideRotateCore"],
            path: "Sources/SideRotatePhase2CLI"
        ),
        .executableTarget(
            name: "SideRotatePhase3CLI",
            dependencies: ["SideRotateCore"],
            path: "Sources/SideRotatePhase3CLI"
        ),
        .executableTarget(
            name: "SideRotatePhase5CLI",
            dependencies: ["SideRotateCore"],
            path: "Sources/SideRotatePhase5CLI"
        ),
        .executableTarget(
            name: "SideRotateApp",
            dependencies: ["SideRotateCore"],
            path: "Sources/SideRotateApp",
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit")
            ]
        ),
        .testTarget(
            name: "SideRotateTests",
            dependencies: ["SideRotateCore", "CGVirtualDisplayBridge"],
            path: "Tests/SideRotateTests"
        )
    ]
)
