import AppKit
import Combine
import CoreGraphics
import Foundation

/// ViewModel managing UI state, display discovery, and pipeline lifecycle for SideRotate.
@MainActor
public final class SideRotateViewModel: ObservableObject {
    public let coordinator: PipelineCoordinator
    public let updateManager: UpdateManager

    @Published public var connectedDisplays: [DisplayInfo] = []
    @Published public var sidecarDisplay: DisplayInfo?
    @Published public var selectedTargetDisplayID: CGDirectDisplayID?
    @Published public var selectedPreset: VirtualDisplayPreset = .fhdPortrait {
        didSet {
            if !isUpdatingPresetInternally {
                hasUserSelectedPreset = true
            }
        }
    }
    @Published public var selectedRotation: RotationAngle = .clockwise90
    @Published public var selectedScalingMode: ScalingMode = .aspectFit
    @Published public var pipelineState: PipelineState = .idle
    @Published public var stats: CaptureStats = CaptureStats(
        framesReceived: 0,
        skippedFrames: 0,
        currentFPS: 0,
        lastFrameWidth: 0,
        lastFrameHeight: 0
    )
    @Published public var renderLatencyMs: Double = 0
    @Published public var hasScreenRecordingPermission: Bool = false
    @Published public var errorMessage: String?
    @Published public var errorDetails: String?
    @Published public var updateStatus: UpdateStatus = .idle

    public var appVersionText: String {
        "v\(UpdateManager.currentAppVersion())"
    }

    public var availableUpdate: ReleaseInfo? {
        if case .updateAvailable(let release) = updateStatus {
            return release
        }
        return nil
    }

    private var screenObserver: NSObjectProtocol?
    private var hasUserSelectedPreset = false
    private var isUpdatingPresetInternally = false
    private var hasPerformedInitialUpdateCheck = false

    public var isRunning: Bool {
        if case .running = pipelineState {
            return true
        }
        return false
    }

    public var isBusy: Bool {
        switch pipelineState {
        case .starting, .stopping:
            return true
        case .idle, .running, .failed:
            return false
        }
    }

    public var canStart: Bool {
        !isRunning && !isBusy && (selectedTargetDisplayID != nil || sidecarDisplay != nil)
    }

    public var currentResolutionText: String {
        if stats.lastFrameWidth > 0 && stats.lastFrameHeight > 0 {
            return "\(stats.lastFrameWidth) × \(stats.lastFrameHeight)"
        }
        if isRunning {
            return "\(selectedPreset.width) × \(selectedPreset.height)"
        }
        return "—"
    }

    public var fpsText: String {
        if isRunning {
            return String(format: "%.1f FPS", stats.currentFPS)
        }
        return "0.0 FPS"
    }

    public var sidecarStatusText: String {
        if let sidecar = sidecarDisplay {
            return "\(sidecar.name) (\(sidecar.pixelWidth) × \(sidecar.pixelHeight))"
        }
        return "Not Detected"
    }

    public var virtualDisplayStatusText: String {
        switch pipelineState {
        case .idle:
            return "Inactive"
        case .starting:
            return "Starting…"
        case .running(let virtualDisplayID, _):
            return "Active (ID \(virtualDisplayID))"
        case .stopping:
            return "Stopping…"
        case .failed(let message):
            return "Error: \(message)"
        }
    }

    public var availableTargetDisplays: [DisplayInfo] {
        connectedDisplays.filter { !$0.isVirtual }
    }

    public var availablePresets: [VirtualDisplayPreset] {
        if let sidecar = sidecarDisplay {
            return [VirtualDisplayPreset.nativeMatch(forSidecar: sidecar)] + VirtualDisplayPreset.allPresets
        }
        return VirtualDisplayPreset.allPresets
    }

    public var recommendedPreset: VirtualDisplayPreset? {
        sidecarDisplay.map { VirtualDisplayPreset.nativeMatch(forSidecar: $0) }
    }

    public init(
        coordinator: PipelineCoordinator? = nil,
        updateManager: UpdateManager = UpdateManager(),
        observeScreenChanges: Bool = true
    ) {
        self.coordinator = coordinator ?? PipelineCoordinator()
        self.updateManager = updateManager

        self.coordinator.onStateChange = { [weak self] newState in
            self?.pipelineState = newState
        }

        self.coordinator.onStatsUpdate = { [weak self] newStats in
            guard let self else { return }
            self.stats = newStats
            self.renderLatencyMs = self.coordinator.lastRenderDurationMs
        }

        refreshDisplays()

        if observeScreenChanges {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshDisplays()
                }
            }
        }
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    /// Refreshes screen recording permission, active displays, Sidecar detection, and default target selection.
    public func refreshDisplays() {
        hasScreenRecordingPermission = ScreenCaptureManager.hasScreenRecordingPermission()

        let virtualID = coordinator.virtualDisplayManager.currentDisplayID
        connectedDisplays = coordinator.displayManager.connectedDisplays(excludingVirtualDisplayID: virtualID)
        sidecarDisplay = coordinator.displayManager.findSidecarDisplay(excludingVirtualDisplayID: virtualID)

        let isSelectedValid = selectedTargetDisplayID.map { selectedID in
            availableTargetDisplays.contains(where: { $0.id == selectedID })
        } ?? false

        if !isSelectedValid {
            selectedTargetDisplayID = sidecarDisplay?.id
                ?? availableTargetDisplays.first(where: { !$0.isBuiltIn })?.id
        }

        if !hasUserSelectedPreset && !isRunning, let recommended = recommendedPreset {
            isUpdatingPresetInternally = true
            selectedPreset = recommended
            isUpdatingPresetInternally = false
        }
    }

    /// Starts the SideRotate virtual display, capture, rotation, and Sidecar window pipeline.
    public func start() async {
        errorMessage = nil
        errorDetails = nil
        refreshDisplays()

        let config = PipelineConfiguration(
            preset: selectedPreset,
            rotationAngle: selectedRotation,
            scalingMode: selectedScalingMode,
            targetDisplayID: selectedTargetDisplayID ?? sidecarDisplay?.id
        )

        do {
            try await coordinator.start(configuration: config)
            hasScreenRecordingPermission = true
        } catch {
            errorMessage = error.localizedDescription
            errorDetails = buildErrorDetails(for: error)
        }
    }

    /// Stops the active pipeline, clears live capture stats, and refreshes displays.
    public func stop() async {
        await coordinator.stop()
        stats = CaptureStats(
            framesReceived: 0,
            skippedFrames: 0,
            currentFPS: 0,
            lastFrameWidth: 0,
            lastFrameHeight: 0
        )
        renderLatencyMs = 0
        refreshDisplays()
    }

    /// Stops the pipeline and restores all configuration selections and stats to defaults.
    public func restoreDefaults() async {
        await coordinator.restoreDefaults()
        hasUserSelectedPreset = false
        isUpdatingPresetInternally = true
        selectedPreset = .fhdPortrait
        isUpdatingPresetInternally = false
        selectedRotation = .clockwise90
        selectedScalingMode = .aspectFit
        errorMessage = nil
        errorDetails = nil
        stats = CaptureStats(
            framesReceived: 0,
            skippedFrames: 0,
            currentFPS: 0,
            lastFrameWidth: 0,
            lastFrameHeight: 0
        )
        renderLatencyMs = 0
        refreshDisplays()
    }

    /// Applies the Sidecar-recommended virtual display preset when the pipeline is idle.
    public func applyRecommendedPreset() {
        guard !isRunning, let recommended = recommendedPreset else { return }
        selectedPreset = recommended
    }

    /// Clears any displayed error banner message.
    public func dismissError() {
        errorMessage = nil
        errorDetails = nil
    }

    /// Presents a native macOS window/alert with full selectable error details.
    public func showErrorWindow() {
        guard let message = errorMessage else { return }
        let details = errorDetails ?? message

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Erro ao iniciar o PivotDesk"
        alert.informativeText = message

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 170))
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 405, height: 170))
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.string = details
        textView.autoresizingMask = [.width]
        scrollView.documentView = textView

        alert.accessoryView = scrollView
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Copiar Detalhes")

        let isPermissionError = Self.isLikelyPermissionError(message: message, details: details)
        if isPermissionError {
            alert.addButton(withTitle: "Abrir Gravação de Tela…")
        }

        let handleResponse: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            if response == .alertSecondButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(details, forType: .string)
            } else if isPermissionError && response == .alertThirdButtonReturn {
                self?.openScreenRecordingSettings()
            }
        }

        if let hostWindow = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: hostWindow, completionHandler: handleResponse)
        } else {
            let response = alert.runModal()
            handleResponse(response)
        }
    }

    private func buildErrorDetails(for error: Error) -> String {
        let sidecarText = sidecarDisplay.map { "\($0.name) (ID \($0.id), \($0.pixelWidth)×\($0.pixelHeight))" } ?? "Não detectado"
        let permissionText = ScreenCaptureManager.hasScreenRecordingPermission() ? "Concedida" : "Negada"
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let rawDetail = String(reflecting: error)

        var lines: [String] = [
            "Mensagem: \(error.localizedDescription)",
            "Erro técnico: \(rawDetail)",
            "",
            "Diagnóstico do ambiente:",
            "- Sidecar: \(sidecarText)",
            "- Preset: \(selectedPreset.name) (\(selectedPreset.width)×\(selectedPreset.height), hiDPI=\(selectedPreset.hiDPI))",
            "- Rotação: \(selectedRotation.displayName)",
            "- Gravação de Tela (TCC): \(permissionText)",
            "- macOS: \(osVersion)"
        ]

        if Self.isLikelyPermissionError(message: error.localizedDescription, details: rawDetail) {
            lines.append("")
            lines.append("Como corrigir permissão após reinstalar:")
            lines.append("1. Abra Ajustes do Sistema > Privacidade e Segurança > Gravação de Tela.")
            lines.append("2. Remova (-) o PivotDesk antigo da lista e adicione (+) novamente, ou execute no Terminal:")
            lines.append("   tccutil reset ScreenCapture com.pivotdesk.app")
            lines.append("3. Feche e reabra o PivotDesk.")
        }

        return lines.joined(separator: "\n")
    }

    private static func isLikelyPermissionError(message: String, details: String) -> Bool {
        let combined = (message + " " + details).lowercased()
        return combined.contains("permission")
            || combined.contains("permissão")
            || combined.contains("tcc")
            || combined.contains("declined")
            || combined.contains("screen recording")
            || combined.contains("gravação de tela")
    }

    /// Updates the selected rotation angle and applies it live when the pipeline is running.
    public func updateRotation(_ angle: RotationAngle) {
        selectedRotation = angle
        if isRunning {
            coordinator.setRotationAngle(angle)
        }
    }

    /// Updates the selected scaling mode and applies it live when the pipeline is running.
    public func updateScalingMode(_ mode: ScalingMode) {
        selectedScalingMode = mode
        if isRunning {
            coordinator.setScalingMode(mode)
        }
    }

    /// Opens macOS System Settings to the Screen Recording privacy pane.
    public func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Opens macOS System Settings to the Displays pane.
    public func openDisplaySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Synchronously closes the output window and destroys the virtual display on app termination or sleep.
    public func cleanupForTermination() {
        coordinator.windowManager.closeWindow()
        coordinator.virtualDisplayManager.destroyDisplay()
    }

    /// Performs a single silent update check when the app launches.
    public func performInitialUpdateCheckIfNeeded() async {
        guard !hasPerformedInitialUpdateCheck else { return }
        hasPerformedInitialUpdateCheck = true
        await checkForUpdates(silent: true)
    }

    /// Checks GitHub Releases for a newer PivotDesk version.
    public func checkForUpdates(silent: Bool = false) async {
        if !silent {
            updateStatus = .checking
        }

        let result = await updateManager.checkForUpdates()
        if silent {
            if case .updateAvailable = result {
                updateStatus = result
            }
            return
        }

        updateStatus = result
        if case .updateAvailable(let release) = result {
            showUpdateAvailableDialog(for: release)
        }
    }

    /// Shows a native macOS dialog with release notes and update actions for an available update.
    public func showUpdateAvailableDialog(for release: ReleaseInfo? = nil) {
        guard let targetRelease = release ?? availableUpdate else { return }

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Nova versão disponível: PivotDesk \(targetRelease.tagName)"
        alert.informativeText = """
        Versão atual: \(appVersionText) → Nova versão: \(targetRelease.tagName)

        Obs.: como o PivotDesk usa assinatura ad-hoc, após atualizar pode ser necessário reautorizar Gravação de Tela caso o macOS solicite.
        """

        let notes = targetRelease.releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 405, height: 140))
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = NSFont.systemFont(ofSize: 12)
        textView.string = notes.isEmpty ? "Melhorias de desempenho, estabilidade e correções." : notes
        textView.autoresizingMask = [.width]
        scrollView.documentView = textView
        alert.accessoryView = scrollView

        alert.addButton(withTitle: "Atualizar Agora")
        alert.addButton(withTitle: "Ver no GitHub")
        alert.addButton(withTitle: "Agora Não")

        let handleResponse: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            if response == .alertFirstButtonReturn {
                Task { @MainActor in
                    await self.installAvailableUpdate()
                }
            } else if response == .alertSecondButtonReturn {
                NSWorkspace.shared.open(targetRelease.htmlURL)
            }
        }

        if let hostWindow = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: hostWindow, completionHandler: handleResponse)
        } else {
            let response = alert.runModal()
            handleResponse(response)
        }
    }

    /// Downloads, verifies SHA-256, confirms relaunch, and installs the currently available update.
    public func installAvailableUpdate() async {
        guard case .updateAvailable(let release) = updateStatus else { return }

        if release.downloadAssetURL == nil {
            NSWorkspace.shared.open(release.htmlURL)
            return
        }

        updateStatus = .downloading
        do {
            try await updateManager.downloadAndInstall(
                release: release,
                confirmRelaunch: { [weak self] in
                    self?.confirmUpdateRelaunch(for: release) ?? true
                },
                beforeTerminate: { [weak self] in
                    self?.updateStatus = .installing
                    self?.cleanupForTermination()
                }
            )
            // If the user cancelled the relaunch prompt, restore .updateAvailable state.
            if case .downloading = updateStatus {
                updateStatus = .updateAvailable(release)
            }
        } catch {
            updateStatus = .failed(error.localizedDescription)
            errorMessage = error.localizedDescription
            errorDetails = buildErrorDetails(for: error)
        }
    }

    private func confirmUpdateRelaunch(for release: ReleaseInfo) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Pronto para instalar o PivotDesk \(release.tagName)"
        let integrityLine = release.sha256AssetURL != nil
            ? "Integridade SHA-256 verificada com sucesso."
            : "Arquivo baixado com sucesso."
        alert.informativeText = """
        \(integrityLine)

        Deseja fechar e reabrir o PivotDesk agora para concluir a atualização?

        Obs.: como o aplicativo usa assinatura ad-hoc, após atualizar pode ser necessário reautorizar Gravação de Tela em Ajustes do Sistema caso o macOS solicite.
        """
        alert.addButton(withTitle: "Fechar e Reabrir Agora")
        alert.addButton(withTitle: "Agora Não")
        return alert.runModal() == .alertFirstButtonReturn
    }
}
