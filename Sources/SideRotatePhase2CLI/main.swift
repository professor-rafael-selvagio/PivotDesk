import CoreGraphics
import Foundation
import SideRotateCore

/// Phase 2 diagnostic CLI for inspecting connected displays and verifying
/// portrait virtual display creation/teardown via `VirtualDisplayManager`.
private enum CLIError: Error, CustomStringConvertible {
    case unknownArgument(String)
    case missingValue(String)
    case invalidPreset(String)
    case invalidDuration(String)
    case runtimeUnsupported
    case verificationFailed(String)

    var description: String {
        switch self {
        case .unknownArgument(let arg):
            return "Unknown argument: \(arg)"
        case .missingValue(let flag):
            return "Missing value for flag: \(flag)"
        case .invalidPreset(let id):
            let available = VirtualDisplayPreset.allPresets.map(\.id).joined(separator: ", ")
            return "Unknown preset '\(id)'. Available presets: \(available)"
        case .invalidDuration(let value):
            return "Invalid duration '\(value)'. Expected a positive number of seconds."
        case .runtimeUnsupported:
            return "CGVirtualDisplay is not supported on this macOS runtime."
        case .verificationFailed(let reason):
            return "Verification failed: \(reason)"
        }
    }
}

private enum Command {
    case list
    case testVirtual(presetID: String?, duration: TimeInterval)
    case help
}

private func printUsage() {
    let presets = VirtualDisplayPreset.allPresets
        .map { "  - \($0.id) (\($0.width)x\($0.height) @ \(Int($0.refreshRate))Hz)" }
        .joined(separator: "\n")

    print(
        """
        SideRotatePhase2CLI — Phase 2 Display & Virtual Display Diagnostic Tool

        USAGE:
          SideRotatePhase2CLI --list
          SideRotatePhase2CLI --test-virtual [--preset <id>] [--duration <seconds>]
          SideRotatePhase2CLI --help

        OPTIONS:
          --list                  List all connected displays and Sidecar heuristics.
          --test-virtual          Create a portrait virtual display, verify it appears,
                                  wait for the specified duration, and destroy it cleanly.
          --preset <id>           Virtual display preset ID (default: \(VirtualDisplayPreset.fhdPortrait.id)).
          --duration <seconds>    Seconds to keep the virtual display active (default: 2.0).
          --help, -h              Show this help message.

        AVAILABLE PRESETS:
        \(presets)
        """
    )
}

private func parseArguments(_ args: [String]) throws -> Command {
    let arguments = Array(args.dropFirst())
    if arguments.isEmpty {
        return .help
    }

    var shouldList = false
    var shouldTestVirtual = false
    var presetID: String?
    var duration: TimeInterval = 2.0

    var index = 0
    while index < arguments.count {
        let arg = arguments[index]
        switch arg {
        case "--help", "-h":
            return .help
        case "--list":
            shouldList = true
        case "--test-virtual":
            shouldTestVirtual = true
        case "--preset":
            index += 1
            guard index < arguments.count else {
                throw CLIError.missingValue("--preset")
            }
            presetID = arguments[index]
        case "--duration":
            index += 1
            guard index < arguments.count else {
                throw CLIError.missingValue("--duration")
            }
            guard let parsed = Double(arguments[index]), parsed > 0 else {
                throw CLIError.invalidDuration(arguments[index])
            }
            duration = parsed
        default:
            throw CLIError.unknownArgument(arg)
        }
        index += 1
    }

    if shouldList && !shouldTestVirtual {
        return .list
    }
    if shouldTestVirtual {
        return .testVirtual(presetID: presetID, duration: duration)
    }
    return .help
}

private func orientationLabel(width: Int, height: Int) -> String {
    if height > width {
        return "portrait"
    } else if width > height {
        return "landscape"
    } else {
        return "square"
    }
}

private func hex(_ value: UInt32) -> String {
    String(format: "0x%04X", value)
}

private func runList() {
    let displays = DisplayManager().connectedDisplays()
    if displays.isEmpty {
        print("No connected displays found.")
        return
    }

    print("Connected displays (\(displays.count)):")
    for display in displays {
        let orientation = orientationLabel(width: display.pixelWidth, height: display.pixelHeight)
        print(
            """
              [\(display.id)] \(display.name)
                Resolution : \(display.pixelWidth) x \(display.pixelHeight) (\(orientation))
                Flags      : isBuiltIn=\(display.isBuiltIn), isVirtual=\(display.isVirtual), isLikelySidecar=\(display.isLikelySidecar)
                Identifiers: vendor=\(hex(display.vendorNumber)), model=\(hex(display.modelNumber)), serial=\(hex(display.serialNumber))
            """
        )
    }
}

private func runTestVirtual(presetID: String?, duration: TimeInterval) throws {
    guard VirtualDisplayManager.isRuntimeSupported else {
        throw CLIError.runtimeUnsupported
    }

    let preset: VirtualDisplayPreset
    if let presetID {
        guard let matched = VirtualDisplayPreset.allPresets.first(where: { $0.id == presetID }) else {
            throw CLIError.invalidPreset(presetID)
        }
        preset = matched
    } else {
        preset = VirtualDisplayPreset.fhdPortrait
    }

    let virtualDisplayManager = VirtualDisplayManager()
    let displayManager = DisplayManager()

    // Ensure the virtual display is always destroyed on normal exit or error.
    defer {
        virtualDisplayManager.destroyDisplay()
    }

    // Install SIGINT handler so Ctrl+C destroys the virtual display cleanly.
    signal(SIGINT, SIG_IGN)
    let sigintQueue = DispatchQueue(label: "com.siderotate.cli.sigint")
    let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: sigintQueue)
    sigintSource.setEventHandler {
        fputs("\nReceived SIGINT, destroying virtual display...\n", stderr)
        virtualDisplayManager.destroyDisplay()
        exit(130)
    }
    sigintSource.resume()
    defer {
        sigintSource.cancel()
    }

    print("Creating virtual display with preset '\(preset.id)' (\(preset.width)x\(preset.height))...")
    let displayID = try virtualDisplayManager.createDisplay(preset: preset, name: "SideRotate Virtual")
    print("Created virtual display with displayID: \(displayID)")

    // Confirm the virtual display appears in DisplayManager with portrait dimensions.
    var detected = displayManager.connectedDisplays().first(where: { $0.id == displayID })
    if detected == nil {
        Thread.sleep(forTimeInterval: 0.2)
        detected = displayManager.connectedDisplays().first(where: { $0.id == displayID })
    }

    guard let createdDisplay = detected else {
        throw CLIError.verificationFailed("Virtual display \(displayID) did not appear in connectedDisplays().")
    }

    guard createdDisplay.pixelHeight > createdDisplay.pixelWidth else {
        throw CLIError.verificationFailed(
            "Expected portrait dimensions (pixelHeight > pixelWidth), got \(createdDisplay.pixelWidth)x\(createdDisplay.pixelHeight)."
        )
    }

    print(
        "Verified virtual display in connectedDisplays(): \(createdDisplay.name) " +
        "(\(createdDisplay.pixelWidth) x \(createdDisplay.pixelHeight), portrait)"
    )

    print("Keeping virtual display active for \(String(format: "%.2f", duration))s...")
    Thread.sleep(forTimeInterval: duration)

    print("Destroying virtual display \(displayID)...")
    virtualDisplayManager.destroyDisplay()
    Thread.sleep(forTimeInterval: 0.3)

    let remaining = displayManager.connectedDisplays().contains(where: { $0.id == displayID })
    if remaining {
        throw CLIError.verificationFailed("Virtual display \(displayID) is still present after destroyDisplay().")
    }

    print("Verified virtual display \(displayID) removed from connectedDisplays().")
}

do {
    let command = try parseArguments(CommandLine.arguments)
    switch command {
    case .list:
        runList()
    case .testVirtual(let presetID, let duration):
        try runTestVirtual(presetID: presetID, duration: duration)
    case .help:
        printUsage()
    }
} catch let error as CLIError {
    fputs("Error: \(error.description)\n\n", stderr)
    printUsage()
    exit(1)
} catch {
    fputs("Error: \(error.localizedDescription)\n", stderr)
    exit(1)
}
