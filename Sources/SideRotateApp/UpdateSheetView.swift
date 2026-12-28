import AppKit
import SwiftUI
import SideRotateCore

/// Native macOS sheet modal displaying PivotDesk update status, release notes, and actions.
public struct UpdateSheetView: View {
    @ObservedObject private var viewModel: SideRotateViewModel

    public init(viewModel: SideRotateViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerSection
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 16)

            contentSection
                .padding(.horizontal, 20)

            Spacer(minLength: 12)

            Divider()

            footerSection
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 480, height: 380)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 14) {
            headerIcon
                .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text("Atualizações do PivotDesk")
                    .font(.headline)
                Text("Versão Instalada: \(viewModel.appVersionText) · por Rafael Selvagio")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer()
        }
    }

    @ViewBuilder
    private var headerIcon: some View {
        switch viewModel.updateStatus {
        case .upToDate, .readyToInstall:
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 30))
                .foregroundStyle(.green)
        case .updateAvailable:
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 30))
                .foregroundStyle(Color.accentColor)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 28))
                .foregroundStyle(.red)
        case .checking, .downloading, .installing:
            ProgressView()
                .controlSize(.regular)
        case .idle:
            Image(systemName: "checkmark.seal")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var contentSection: some View {
        switch viewModel.updateStatus {
        case .idle:
            statusCard(
                icon: "arrow.clockwise.circle",
                iconColor: .secondary,
                text: "Clique em \"Verificar Novamente\" para buscar novas versões no GitHub.",
                tint: .secondary
            )

        case .checking:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Verificando atualizações no GitHub…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(12)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )

        case .upToDate(let currentVersion):
            statusCard(
                icon: "checkmark.circle.fill",
                iconColor: .green,
                text: "Você já está na versão mais recente (v\(currentVersion)).",
                tint: .green
            )

        case .updateAvailable(let release):
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                    Text("Nova versão disponível: \(release.tagName)")
                        .font(.callout.weight(.semibold))
                    Spacer()
                    Button("Ver no GitHub") {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 1)
                )

                ScrollView {
                    Text(formattedNotes(release.releaseNotes))
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(height: 110)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )

                Text("Obs.: como o PivotDesk usa assinatura ad-hoc, após atualizar pode ser necessário reautorizar Gravação de Tela se o macOS solicitar.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

        case .downloading:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Baixando atualização e validando integridade SHA-256…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(12)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

        case .readyToInstall(let release, _):
            VStack(alignment: .leading, spacing: 10) {
                statusCard(
                    icon: "checkmark.circle.fill",
                    iconColor: .green,
                    text: "PivotDesk \(release.tagName) baixado e verificado (SHA-256)! Deseja fechar e reabrir o PivotDesk agora para concluir a instalação?",
                    tint: .green
                )

                Text("Obs.: como o PivotDesk usa assinatura ad-hoc, após atualizar pode ser necessário reautorizar Gravação de Tela em Ajustes do Sistema caso o macOS solicite.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

        case .installing:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Instalando atualização e preparando reabertura…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(12)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

        case .failed(let message):
            statusCard(
                icon: "exclamationmark.triangle.fill",
                iconColor: .red,
                text: message,
                tint: .red
            )
        }
    }

    private func statusCard(icon: String, iconColor: Color, text: String, tint: Color) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(iconColor)
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(tint.opacity(0.25), lineWidth: 1)
        )
    }

    private func formattedNotes(_ notes: String) -> String {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Melhorias de desempenho, estabilidade e correções." : trimmed
    }

    // MARK: - Footer

    private var isBusyUpdating: Bool {
        switch viewModel.updateStatus {
        case .checking, .downloading, .installing:
            return true
        case .idle, .upToDate, .updateAvailable, .readyToInstall, .failed:
            return false
        }
    }

    private var footerSection: some View {
        HStack(spacing: 8) {
            if case .readyToInstall = viewModel.updateStatus {
                Button {
                    Task {
                        await viewModel.confirmAndApplyPreparedUpdate()
                    }
                } label: {
                    Label("Fechar e Reabrir Agora", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                }
                .buttonStyle(.borderedProminent)

                Spacer()

                Button("Agora Não") {
                    viewModel.cancelPreparedUpdate()
                }
                .keyboardShortcut(.cancelAction)
            } else {
                if case .updateAvailable = viewModel.updateStatus {
                    Button {
                        Task {
                            await viewModel.installAvailableUpdate()
                        }
                    } label: {
                        Label("Atualizar Agora", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button {
                    Task {
                        await viewModel.checkForUpdates(silent: false)
                    }
                } label: {
                    Label("Verificar Novamente", systemImage: "arrow.clockwise")
                }
                .disabled(isBusyUpdating)

                Spacer()

                Button("Fechar") {
                    viewModel.isShowingUpdateSheet = false
                }
                .keyboardShortcut(.cancelAction)
            }
        }
    }
}
