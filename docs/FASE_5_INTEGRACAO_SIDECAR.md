# SideRotate — Fase 5: Integração e Exibição na Tela Sidecar

> **Status:** Fase 5 concluída e validada ponta a ponta no MacBook Air M1 com iPad conectado via Sidecar (`displayID: 4`). Aguardando aprovação para avançar para a **Fase 6 — Desenvolvimento da interface (SwiftUI)**.

---

## 1. Objetivo

Integrar todo o fluxo do **SideRotate** (`VirtualDisplayManager` -> `ScreenCaptureManager` -> `RotationRenderer` -> `SidecarWindowManager`) sob o `PipelineCoordinator`, exibindo o desktop virtual retrato rotacionado em uma janela sem bordas e em tela cheia no iPad via Sidecar, com monitoramento de desconexão e rollback limpo.

---

## 2. Arquivos Envolvidos

| Arquivo | Responsabilidade |
|---|---|
| [Package.swift](../Package.swift) | Adicionado executável `SideRotatePhase5CLI` |
| [SidecarWindowManager.swift](../Sources/SideRotateCore/SidecarWindowManager.swift) | Janela `NSWindow` borderless em tela cheia com `MTKView` no `NSScreen` Sidecar e observação de `didChangeScreenParametersNotification` |
| [PipelineCoordinator.swift](../Sources/SideRotateCore/PipelineCoordinator.swift) | Orquestração ponta a ponta (`PipelineState`, `PipelineConfiguration`, `start`, `stop`, `setRotationAngle`, `setScalingMode`, `restoreDefaults`) com rollback |
| [main.swift](../Sources/SideRotatePhase5CLI/main.swift) | CLI `SideRotatePhase5CLI` para teste real do pipeline completo no Sidecar |
| [PipelineCoordinatorTests.swift](../Tests/SideRotateTests/PipelineCoordinatorTests.swift) | Testes unitários de estado, janela e rollback |

---

## 3. Testes Executados e Saídas Reais

### 3.1 Testes Unitários (`swift test`)
15 testes em 4 suítes executados e aprovados em `0.480s`:
- `Display and VirtualDisplay Tests`: 4/4
- `ScreenCapture Tests`: 3/3
- `RotationRenderer Tests`: 4/4
- `PipelineCoordinator Tests`: 4/4 (`testPipelineConfigurationDefaults`, `testSidecarWindowManagerThrowsForUnknownDisplay`, `testPipelineCoordinatorInitialStateAndRestore`, `testPipelineCoordinatorFailsCleanlyForInvalidTargetDisplay`)

### 3.2 Validação Ponta a Ponta no Sidecar (`SideRotatePhase5CLI --preset fhd-portrait --angle 90 --duration 4`)
```text
Found Sidecar display 'Sidecar Display (AirPlay)' (ID: 4, 1321x918).
Starting SideRotate pipeline (preset: fhd-portrait, angle: 90°, duration: 4.00s)...
Pipeline running (virtual display ID: 11 -> Sidecar ID: 4).
Stopping pipeline...
Final CaptureStats:
  framesReceived : 59
  skippedFrames  : 123
  currentFPS     : 0.00
  lastFrameSize  : 1080 x 1920
```
*(Nota: após o encerramento, `SideRotatePhase2CLI --list` confirmou que apenas os 2 displays físicos permaneceram ativos — `displayID 11` foi removido pelo WindowServer.)*

---

## 4. Critérios de Aprovação

| Critério | Status |
|---|---|
| `SidecarWindowManager` exibe `MTKView` borderless fullscreen no display Sidecar | **Aprovado** |
| `PipelineCoordinator` orquestra criação, captura, rotação e exibição com rollback | **Aprovado** |
| Pipeline executado ao vivo no iPad Sidecar (`ID: 4`) com `59` frames `1080 x 1920` entregues | **Aprovado** |
| Suíte `swift test` (Fases 2, 3, 4 e 5) passando 100% | **Aprovado** (15/15) |
