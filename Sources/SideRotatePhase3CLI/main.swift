import CoreGraphics
import Foundation
import SideRotateCore

/// Phase 3 diagnostic CLI for verifying ScreenCaptureKit capture of a
/// SideRotate portrait virtual display.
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
    case checkPermission
    case capture(presetID: String, duration: TimeInterval)
    case help
}

private func printUsage() {
    let presets = VirtualDisplayPreset.allPresets
        .map { "  - \($0.id) (\($0.width)x\($0.height) @ \(Int($0.refreshRate))Hz)" }
        .joined(separator: "\n")

    print(
        """
        SideRotatePhase3CLI — Phase 3 Virtual Display & ScreenCaptureKit Diagnostic Tool

        USAGE:
          SideRotatePhase3CLI --check-permission
          SideRotatePhase3CLI [--preset <id>] [--duration <seconds>]
          SideRotatePhase3CLI --help

        OPTIONS:
          --check-permission      Print Screen Recording permission status and exit (0=granted, 1=denied).
          --preset <id>           Virtual display preset ID (default: \(VirtualDisplayPreset.fhdPortrait.id)).
          --duration <seconds>    Seconds to capture frames (default: 3.0).
          --help, -h              Show this help message.

        AVAILABLE PRESETS:
        \(presets)
        """
    )
}

private func parseArguments(_ args: [String]) throws -> Command {
    let arguments = Array(args.dropFirst())
    var presetID = VirtualDisplayPreset.fhdPortrait.id
    var duration: TimeInterval = 3.0

    var index = 0
    while index < arguments.count {
        let arg = arguments[index]
        switch arg {
        case "--help", "-h":
            return .help
        case "--check-permission":
            return .checkPermission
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

    return .capture(presetID: presetID, duration: duration)
}

private func runCapture(presetID: String, duration: TimeInterval) async throws -> Int32 {
    guard VirtualDisplayManager.isRuntimeSupported else {
        throw CLIError.runtimeUnsupported
    }

    guard let preset = VirtualDisplayPreset.allPresets.first(where: { $0.id == presetID }) else {
        throw CLIError.invalidPreset(presetID)
    }

    let virtualDisplayManager = VirtualDisplayManager()
    let captureManager = ScreenCaptureManager()
    let displayManager = DisplayManager()

    defer {
        virtualDisplayManager.destroyDisplay()
    }

    signal(SIGINT, SIG_IGN)
    let sigintQueue = DispatchQueue(label: "com.siderotate.phase3cli.sigint")
    let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: sigintQueue)
    sigintSource.setEventHandler {
        fputs("\nReceived SIGINT, stopping capture and destroying virtual display...\n", stderr)
        Task {
            await captureManager.stopCapture()
            virtualDisplayManager.destroyDisplay()
            exit(130)
        }
    }
    sigintSource.resume()
    defer {
        sigintSource.cancel()
    }

    print("Creating virtual display with preset '\(preset.id)' (\(preset.width)x\(preset.height))...")
    let displayID = try virtualDisplayManager.createDisplay(preset: preset, name: "SideRotate Virtual")
    print("Created virtual display with displayID: \(displayID)")

    // Give WindowServer a brief moment to register the new display before SCShareableContent queries it.
    try await Task.sleep(nanoseconds: 250_000_000)

    let firstFrameLock = NSLock()
    var loggedFirstFrame = false
    captureManager.onFrame = { frame in
        firstFrameLock.lock()
        let shouldLog = !loggedFirstFrame
        if shouldLog {
            loggedFirstFrame = true
        }
        firstFrameLock.unlock()

        if shouldLog {
            print("First frame received: \(frame.width) x \(frame.height), hasIOSurface=\(frame.hasIOSurface)")
        }
    }

    let config = ScreenCaptureConfig.from(preset: preset)
    print("Starting capture for \(String(format: "%.2f", duration))s (target \(config.width)x\(config.height) @ \(config.targetFPS)fps)...")

    do {
        try await captureManager.startCapture(displayID: displayID, config: config)
    } catch ScreenCaptureError.permissionDenied {
        fputs(
            """
            Error: Screen Recording permission denied.
            Grant Screen Recording permission in System Settings > Privacy & Security > Screen Recording and try again.\n
            """,
            stderr
        )
        virtualDisplayManager.destroyDisplay()
        return 2
    }

    try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))

    print("Stopping capture...")
    await captureManager.stopCapture()

    let stats = captureManager.currentStats()
    print(
        """
        CaptureStats:
          framesReceived : \(stats.framesReceived)
          skippedFrames  : \(stats.skippedFrames)
          currentFPS     : \(String(format: "%.2f", stats.currentFPS))
          lastFrameSize  : \(stats.lastFrameWidth) x \(stats.lastFrameHeight)
        """
    )

    print("Destroying virtual display \(displayID)...")
    virtualDisplayManager.destroyDisplay()
    try await Task.sleep(nanoseconds: 300_000_000)

    let remaining = displayManager.connectedDisplays().contains(where: { $0.id == displayID })
    if remaining {
        throw CLIError.verificationFailed("Virtual display \(displayID) is still present after destroyDisplay().")
    }

    print("Confirmed virtual display \(displayID) removed from connectedDisplays().")
    return 0
}

let semaphore = DispatchSemaphore(value: 0)
var exitCode: Int32 = 0

Task {
    defer { semaphore.signal() }
    do {
        let command = try parseArguments(CommandLine.arguments)
        switch command {
        case .checkPermission:
            let granted = ScreenCaptureManager.hasScreenRecordingPermission()
            print(granted)
            exitCode = granted ? 0 : 1
        case .capture(let presetID, let duration):
            exitCode = try await runCapture(presetID: presetID, duration: duration)
        case .help:
            printUsage()
            exitCode = 0
        }
    } catch let error as CLIError {
        fputs("Error: \(error.description)\n\n", stderr)
        printUsage()
        exitCode = 1
    } catch {
        fputs("Error: \(error.localizedDescription)\n", stderr)
        exitCode = 1
    }
}

semaphore.wait()
exit(exitCode)
