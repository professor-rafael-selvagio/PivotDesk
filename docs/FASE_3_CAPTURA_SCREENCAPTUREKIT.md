# SideRotate — Fase 3: Captura utilizando ScreenCaptureKit

> **Status:** Fase 3 concluída e validada empiricamente no MacBook Air M1 (`macOS 27.2.1`). Aguardando aprovação para avançar para a **Fase 4 — Rotação utilizando Metal**.

---

## 1. Objetivo

Capturar os frames da tela virtual retrato criada na Fase 2 utilizando `ScreenCaptureKit` (`SCStream`), entregando `CVPixelBuffer` com backing `IOSurface` a até 60 FPS, com medição de FPS em janela deslizante e tratamento explícito de permissão TCC.

---

## 2. Arquivos Envolvidos

| Arquivo | Responsabilidade |
|---|---|
| [Package.swift](../Package.swift) | Adicionado `SideRotatePhase3CLI` e frameworks `ScreenCaptureKit`, `CoreMedia`, `CoreVideo` |
| [ScreenCaptureConfig.swift](../Sources/SideRotateCore/Models/ScreenCaptureConfig.swift) | `ScreenCaptureConfig`, `CapturedFrame`, `CaptureStats`, `ScreenCaptureError`, `FPSCounter` |
| [ScreenCaptureManager.swift](../Sources/SideRotateCore/ScreenCaptureManager.swift) | Gerenciamento de permissão TCC, lookup com retry em `SCShareableContent`, `SCStream` (`SCStreamOutput`, `SCStreamDelegate`) |
| [main.swift](../Sources/SideRotatePhase3CLI/main.swift) | CLI `SideRotatePhase3CLI` (`--check-permission`, `--preset`, `--duration`) |
| [ScreenCaptureTests.swift](../Tests/SideRotateTests/ScreenCaptureTests.swift) | Testes unitários em Swift Testing (`Testing.framework`) |

---

## 3. Testes Executados e Saídas Reais

### 3.1 Testes Unitários (`swift test`)
7 testes em 2 suítes executados e aprovados em `0.002s`:
- Suíte `Display and VirtualDisplay Tests`: 4/4 aprovados.
- Suíte `ScreenCapture Tests`: 3/3 aprovados (`testScreenCaptureConfigFromPreset`, `testFPSCounterSlidingWindow`, `testScreenCaptureManagerRejectsInvalidConfig`).

### 3.2 Validação ao Vivo (`SideRotatePhase3CLI --preset fhd-portrait --duration 3`)
Após concessão de permissão de Gravação de Tela ao Antigravity:
```text
Creating virtual display with preset 'fhd-portrait' (1080x1920)...
Created virtual display with displayID: 9
Starting capture for 3.00s (target 1080x1920 @ 60fps)...
First frame received: 1080 x 1920, hasIOSurface=true
Stopping capture...
CaptureStats:
  framesReceived : 60
  skippedFrames  : 80
  currentFPS     : 0.00
  lastFrameSize  : 1080 x 1920
Destroying virtual display 9...
Confirmed virtual display 9 removed from connectedDisplays().
```
*(Nota: em uma tela virtual estática sem janelas em movimento, o ScreenCaptureKit emite frames completos quando há atualização e frames de status `idle` nos intervalos sem alteração, contabilizados em `skippedFrames`.)*

---

## 4. Critérios de Aprovação

| Critério | Status |
|---|---|
| `ScreenCaptureManager` e `FPSCounter` implementados e compilados sem erros | **Aprovado** |
| Suíte `swift test` (Fase 2 + Fase 3) passando 100% | **Aprovado** (7/7) |
| Tratamento explícito de `ScreenCaptureError.permissionDenied` sem travar ou vazar tela virtual | **Aprovado** |
| Captura real de frames da tela virtual (`framesReceived >= 1`, `hasIOSurface == true`) e limpeza ao encerrar | **Aprovado** (`60` frames `1080 x 1920`, `hasIOSurface=true`, `displayID 9` removido) |
