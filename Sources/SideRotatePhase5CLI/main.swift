import AppKit
import CoreGraphics
import Foundation
import SideRotateCore

/// Phase 5 end-to-end integration CLI for SideRotate.
///
/// Runs the full `PipelineCoordinator` pipeline (virtual portrait display,
/// ScreenCaptureKit capture, Metal rotation, and Sidecar output window) for a
/// configured duration or until `SIGINT`.
private enum CLIError: Error, CustomStringConvertible {
    case unknownArgument(String)
    case missingValue(String)
    case invalidPreset(String)
    case invalidAngle(String)
    case invalidDuration(String)

    var description: String {
        switch self {
        case .unknownArgument(let arg):
            return "Unknown argument: \(arg)"
        case .missingValue(let flag):
            return "Missing value for flag: \(flag)"
        case .invalidPreset(let id):
            let available = VirtualDisplayPreset.allPresets.map(\.id).joined(separator: ", ")
            return "Unknown preset '\(id)'. Available presets: \(available)"
        case .invalidAngle(let value):
            return "Invalid angle '\(value)'. Expected 90 or 270."
        case .invalidDuration(let value):
            return "Invalid duration '\(value)'. Expected a positive number of seconds."
        }
    }
}

private struct CLIOptions {
    let preset: VirtualDisplayPreset
    let angle: RotationAngle
    let duration: TimeInterval
}

private enum Command {
    case run(CLIOptions)
    case help
}

private final class StatsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stats = CaptureStats()

    func update(_ newStats: CaptureStats) {
        lock.lock()
        stats = newStats
        lock.unlock()
    }

    func snapshot() -> CaptureStats {
        lock.lock()
        defer { lock.unlock() }
        return stats
    }
}

private func printUsage() {
    let presets = VirtualDisplayPreset.allPresets
        .map { "  - \($0.id) (\($0.width)x\($0.height) @ \(Int($0.refreshRate))Hz)" }
        .joined(separator: "\n")

    print(
        """
        SideRotatePhase5CLI — Phase 5 End-to-End Pipeline Integration Tool

        USAGE:
          SideRotatePhase5CLI [--preset <id>] [--angle <90|270>] [--duration <seconds>]
          SideRotatePhase5CLI --help

        OPTIONS:
          --preset <id>           Virtual display preset ID (default: \(VirtualDisplayPreset.fhdPortrait.id)).
          --angle <90|270>        Rotation angle in degrees (default: 90).
          --duration <seconds>    Seconds to run the pipeline (default: 5.0).
          --help, -h              Show this help message.

        AVAILABLE PRESETS:
        \(presets)
        """
    )
}

private func parseArguments(_ args: [String]) throws -> Command {
    let arguments = Array(args.dropFirst())
    var presetID = VirtualDisplayPreset.fhdPortrait.id
    var angleValue = 90
    var duration: TimeInterval = 5.0

    var index = 0
    while index < arguments.count {
        let arg = arguments[index]
        switch arg {
        case "--help", "-h":
            return .help
        case "--preset":
            index += 1
            guard index < arguments.count else {
                throw CLIError.missingValue("--preset")
            }
            presetID = arguments[index]
        case "--angle":
            index += 1
            guard index < arguments.count else {
                throw CLIError.missingValue("--angle")
            }
            guard let parsedAngle = Int(arguments[index]),
                  parsedAngle == 90 || parsedAngle == 270 else {
                throw CLIError.invalidAngle(arguments[index])
            }
            angleValue = parsedAngle
        case "--duration":
            index += 1
            guard index < arguments.count else {
                throw CLIError.missingValue("--duration")
            }
            guard let parsedDuration = Double(arguments[index]), parsedDuration > 0 else {
                throw CLIError.invalidDuration(arguments[index])
            }
            duration = parsedDuration
        default:
            throw CLIError.unknownArgument(arg)
        }
        index += 1
    }

    guard let preset = VirtualDisplayPreset.allPresets.first(where: { $0.id == presetID }) else {
        throw CLIError.invalidPreset(presetID)
    }

    guard let angle = RotationAngle(rawValue: angleValue) else {
        throw CLIError.invalidAngle(String(angleValue))
    }

    return .run(CLIOptions(preset: preset, angle: angle, duration: duration))
}

@MainActor
private func runPipeline(options: CLIOptions) async {
    let displayManager = DisplayManager()
    guard let sidecar = displayManager.findSidecarDisplay() else {
        fputs(
            """
            Error: No Sidecar iPad display found.
            Connect an iPad via Sidecar (DisplayManager.findSidecarDisplay()) and try again.\n
            """,
            stderr
        )
        exit(2)
    }

    print(
        "Found Sidecar display '\(sidecar.name)' (ID: \(sidecar.id), \(sidecar.pixelWidth)x\(sidecar.pixelHeight))."
    )

    let coordinator = PipelineCoordinator()
    let statsBox = StatsBox()
    coordinator.onStatsUpdate = { stats in
        statsBox.update(stats)
    }

    let config = PipelineConfiguration(
        preset: options.preset,
        rotationAngle: options.angle,
        scalingMode: .aspectFit,
        targetDisplayID: sidecar.id
    )

    print(
        "Starting SideRotate pipeline (preset: \(options.preset.id), angle: \(options.angle.displayName), duration: \(String(format: "%.2f", options.duration))s)..."
    )

    do {
        try await coordinator.start(configuration: config)
    } catch {
        fputs("Error: Failed to start pipeline: \(error.localizedDescription)\n", stderr)
        await coordinator.stop()
        NSApp.terminate(nil)
        exit(1)
    }

    let virtualDisplayID = coordinator.virtualDisplayManager.currentDisplayID
    if let virtualDisplayID {
        print("Pipeline running (virtual display ID: \(virtualDisplayID) -> Sidecar ID: \(sidecar.id)).")
    } else {
        print("Pipeline running (target Sidecar ID: \(sidecar.id)).")
    }

    signal(SIGINT, SIG_IGN)
    let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)

    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        var resumed = false
        let finish: @MainActor () -> Void = {
            guard !resumed else { return }
            resumed = true
            sigintSource.cancel()
            continuation.resume()
        }

        sigintSource.setEventHandler {
            fputs("\nReceived SIGINT, stopping pipeline...\n", stderr)
            Task { @MainActor in
                finish()
            }
        }
        sigintSource.resume()

        DispatchQueue.main.asyncAfter(deadline: .now() + options.duration) {
            Task { @MainActor in
                finish()
            }
        }
    }

    print("Stopping pipeline...")
    await coordinator.stop()

    let finalStats = statsBox.snapshot()
    print(
        """
        Final CaptureStats:
          framesReceived : \(finalStats.framesReceived)
          skippedFrames  : \(finalStats.skippedFrames)
          currentFPS     : \(String(format: "%.2f", finalStats.currentFPS))
          lastFrameSize  : \(finalStats.lastFrameWidth) x \(finalStats.lastFrameHeight)
        """
    )

    if let virtualDisplayID {
        let stillPresent = displayManager.connectedDisplays().contains(where: { $0.id == virtualDisplayID })
        if stillPresent {
            fputs("Warning: Virtual display \(virtualDisplayID) is still present after stop().\n", stderr)
        } else {
            print("Confirmed virtual display \(virtualDisplayID) was removed.")
        }
    } else if !coordinator.virtualDisplayManager.isActive {
        print("Confirmed virtual display was removed.")
    }

    NSApp.terminate(nil)
    exit(0)
}

private let command: Command
do {
    command = try parseArguments(CommandLine.arguments)
} catch let error as CLIError {
    fputs("Error: \(error.description)\n\n", stderr)
    printUsage()
    exit(1)
} catch {
    fputs("Error: \(error.localizedDescription)\n", stderr)
    exit(1)
}

switch command {
case .help:
    printUsage()
    exit(0)
case .run(let options):
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
        await runPipeline(options: options)
    }
    app.run()
}
