import CoreGraphics
import SwiftUI
import SideRotateCore

public struct MainView: View {
    @ObservedObject private var viewModel: SideRotateViewModel

    public init(viewModel: SideRotateViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            displayStage
                .padding(.top, 10)
                .padding(.horizontal, 20)
                .padding(.bottom, 6)

            Form {
                connectionSection
                verticalDisplaySection
                activitySection
                aboutAndUpdatesSection
            }
            .formStyle(.grouped)
            .scrollDisabled(true)

            if let errorMessage = viewModel.errorMessage {
                errorRow(message: errorMessage)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            }

            Divider()

            footerBar
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .frame(width: 460)
        .toolbar {
            if viewModel.availableUpdate != nil {
                ToolbarItem(placement: .automatic) {
                    Button {
                        viewModel.showUpdateAvailableDialog()
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.accentColor)
                                .frame(width: 7, height: 7)
                            Image(systemName: "arrow.down.circle")
                        }
                    }
                    .help("Nova atualização disponível — clique para ver detalhes")
                }
            }
            ToolbarItem(placement: .automatic) {
                statusBadge
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    viewModel.refreshDisplays()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Atualizar telas conectadas (⌘R)")
            }
        }
    }

    // MARK: - Display Stage (System Settings > Displays inspired)

    private var displayStage: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 14) {
                // MacBook silhouette
                VStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.secondary.opacity(0.22), Color.secondary.opacity(0.10)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 82, height: 52)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(Color.secondary.opacity(0.45), lineWidth: 1.2)
                        )
                        .overlay(
                            Image(systemName: "laptopcomputer")
                                .font(.system(size: 16, weight: .regular))
                                .foregroundStyle(.secondary)
                        )

                    Capsule()
                        .fill(Color.secondary.opacity(0.35))
                        .frame(width: 94, height: 3)
                }

                // Portrait iPad silhouette
                ipadPreviewBezel
            }
            .frame(maxWidth: .infinity)
            .frame(height: 108)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )

            Text(stageCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var ipadPreviewBezel: some View {
        let isClockwise90 = viewModel.selectedRotation == .clockwise90
        let isFit = viewModel.selectedScalingMode == .aspectFit

        return ZStack {
            // Outer iPad frame
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .frame(width: 62, height: 88)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            viewModel.isRunning ? Color.accentColor : Color.secondary.opacity(0.55),
                            lineWidth: viewModel.isRunning ? 1.8 : 1.2
                        )
                )
                .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)

            // Active wallpaper / screen area
            RoundedRectangle(cornerRadius: isFit ? 2 : 5, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: viewModel.isRunning
                            ? [Color.accentColor.opacity(0.85), Color.blue.opacity(0.55)]
                            : [Color.accentColor.opacity(0.28), Color.indigo.opacity(0.18)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(
                    width: isFit ? 48 : 54,
                    height: isFit ? 68 : 80
                )
                .overlay {
                    Image(systemName: isClockwise90 ? "rotate.right" : "rotate.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(viewModel.isRunning ? .white : .accentColor)
                }

            // Camera edge indicator
            HStack {
                if isClockwise90 {
                    Circle()
                        .fill(Color.secondary.opacity(0.65))
                        .frame(width: 3, height: 3)
                        .padding(.leading, 3)
                    Spacer()
                } else {
                    Spacer()
                    Circle()
                        .fill(Color.secondary.opacity(0.65))
                        .frame(width: 3, height: 3)
                        .padding(.trailing, 3)
                }
            }
            .frame(width: 62, height: 88)
        }
        .animation(.easeInOut(duration: 0.18), value: viewModel.selectedRotation)
        .animation(.easeInOut(duration: 0.18), value: viewModel.selectedScalingMode)
        .animation(.easeInOut(duration: 0.18), value: viewModel.isRunning)
    }

    private var stageCaption: String {
        let direction = viewModel.selectedRotation == .clockwise90 ? "90° Horário" : "270° Anti-horário"
        let preset = viewModel.selectedPreset
        return "iPad em pé · \(direction) · \(preset.width) × \(preset.height)"
    }

    // MARK: - Form Sections

    private var connectionSection: some View {
        Section("Conexão") {
            LabeledContent("Apple Sidecar") {
                HStack(spacing: 6) {
                    Circle()
                        .fill(viewModel.sidecarDisplay != nil ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    if let sidecar = viewModel.sidecarDisplay {
                        Text("\(sidecar.name) (\(sidecar.pixelWidth)×\(sidecar.pixelHeight))")
                            .foregroundStyle(.primary)
                    } else {
                        Text("Conecte o iPad via Sidecar")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            LabeledContent("Gravação de Tela") {
                if viewModel.hasScreenRecordingPermission {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text("Permitida")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button("Abrir Ajustes…") {
                        viewModel.openScreenRecordingSettings()
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private var verticalDisplaySection: some View {
        Section("Tela Vertical") {
            Picker(
                "Rotação",
                selection: Binding(
                    get: { viewModel.selectedRotation },
                    set: { viewModel.updateRotation($0) }
                )
            ) {
                ForEach(RotationAngle.allCases) { angle in
                    Text(angle.displayName).tag(angle)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .trailing, spacing: 4) {
                Picker("Resolução", selection: $viewModel.selectedPreset) {
                    ForEach(viewModel.availablePresets) { preset in
                        Text(preset.name).tag(preset)
                    }
                }
                .disabled(viewModel.isRunning)

                if let recommended = viewModel.recommendedPreset,
                   recommended != viewModel.selectedPreset,
                   !viewModel.isRunning {
                    Button("Usar recomendada (\(recommended.width)×\(recommended.height))") {
                        viewModel.applyRecommendedPreset()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }

            Picker(
                "Enquadramento",
                selection: Binding(
                    get: { viewModel.selectedScalingMode },
                    set: { viewModel.updateScalingMode($0) }
                )
            ) {
                Text("Ajustar").tag(ScalingMode.aspectFit)
                Text("Preencher").tag(ScalingMode.aspectFill)
            }
            .pickerStyle(.segmented)

            Picker("Monitor de Destino", selection: $viewModel.selectedTargetDisplayID) {
                if viewModel.availableTargetDisplays.isEmpty {
                    Text("Nenhum monitor disponível").tag(Optional<CGDirectDisplayID>.none)
                } else {
                    ForEach(viewModel.availableTargetDisplays) { display in
                        Text(display.isLikelySidecar ? "\(display.name) (Sidecar)" : display.name)
                            .tag(Optional(display.id))
                    }
                }
            }
            .disabled(viewModel.isRunning)
        }
    }

    private var activitySection: some View {
        Section("Atividade") {
            HStack(spacing: 0) {
                metricColumn(title: "FPS", value: viewModel.fpsText)
                Divider().frame(height: 26)
                metricColumn(title: "Resolução", value: viewModel.currentResolutionText)
                Divider().frame(height: 26)
                metricColumn(title: "GPU", value: String(format: "%.1f ms", viewModel.renderLatencyMs))
            }
            .padding(.vertical, 2)
        }
    }

    private var aboutAndUpdatesSection: some View {
        Section("Sobre & Atualizações") {
            LabeledContent("Autor") {
                Text("Rafael Selvagio")
                    .foregroundStyle(.secondary)
            }

            LabeledContent("Versão \(viewModel.appVersionText)") {
                switch viewModel.updateStatus {
                case .idle:
                    Button("Verificar…") {
                        Task {
                            await viewModel.checkForUpdates()
                        }
                    }
                    .controlSize(.small)
                case .checking:
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Verificando…")
                            .foregroundStyle(.secondary)
                    }
                case .upToDate:
                    HStack(spacing: 6) {
                        Text("Atualizado")
                            .foregroundStyle(.green)
                        Button("Verificar") {
                            Task {
                                await viewModel.checkForUpdates()
                            }
                        }
                        .controlSize(.small)
                    }
                case .updateAvailable(let release):
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 7, height: 7)
                        Text("v\(release.version.stringValue) disponível")
                            .foregroundStyle(Color.accentColor)
                        Button("Detalhes…") {
                            viewModel.showUpdateAvailableDialog(for: release)
                        }
                        .controlSize(.small)
                        Button("Atualizar") {
                            Task {
                                await viewModel.installAvailableUpdate()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                case .downloading:
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Baixando…")
                            .foregroundStyle(.secondary)
                    }
                case .installing:
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Instalando…")
                            .foregroundStyle(.secondary)
                    }
                case .failed:
                    HStack(spacing: 6) {
                        Text("Falha ao verificar")
                            .foregroundStyle(.red)
                        Button("Tentar") {
                            Task {
                                await viewModel.checkForUpdates()
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }

            if viewModel.availableUpdate != nil {
                Text("Nota: por usar assinatura ad-hoc, após atualizar pode ser necessário reautorizar Gravação de Tela.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func metricColumn(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.medium).monospacedDigit())
        }
        .frame(maxWidth: .infinity)
    }

    private func errorRow(message: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Button {
                viewModel.showErrorWindow()
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(message)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        Text("Clique para abrir os detalhes do erro")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                viewModel.dismissError()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Dispensar erro")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.red.opacity(0.28), lineWidth: 1)
        )
    }

    // MARK: - Toolbar Status & Footer

    private var statusBadge: some View {
        let info = statusInfo
        let badge = HStack(spacing: 5) {
            Circle()
                .fill(info.color)
                .frame(width: 7, height: 7)
            Text(info.title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(0.06), in: Capsule())

        return Group {
            if viewModel.errorMessage != nil {
                Button {
                    viewModel.showErrorWindow()
                } label: {
                    badge
                }
                .buttonStyle(.plain)
                .help("Clique para ver detalhes do erro")
            } else {
                badge
            }
        }
    }

    private var statusInfo: (title: String, color: Color) {
        if viewModel.isBusy {
            return viewModel.isRunning ? ("Parando…", .orange) : ("Iniciando…", .orange)
        }
        if viewModel.isRunning {
            return ("Ativo", .green)
        }
        if viewModel.errorMessage != nil {
            return ("Erro", .red)
        }
        if viewModel.sidecarDisplay != nil || viewModel.selectedTargetDisplayID != nil {
            return ("Pronto", .secondary)
        }
        return ("Aguardando iPad", .orange)
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            Button("Ajustes de Tela…") {
                viewModel.openDisplaySettings()
            }

            Button("Restaurar") {
                Task {
                    await viewModel.restoreDefaults()
                }
            }

            Spacer()

            if viewModel.isRunning || viewModel.isBusy {
                Button {
                    Task {
                        await viewModel.stop()
                    }
                } label: {
                    Text(viewModel.isBusy ? "Parando…" : "Parar")
                        .frame(minWidth: 84)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(viewModel.isBusy)
                .keyboardShortcut(.defaultAction)
            } else {
                Button {
                    Task {
                        await viewModel.start()
                    }
                } label: {
                    Text("Iniciar")
                        .frame(minWidth: 84)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!viewModel.canStart)
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}
