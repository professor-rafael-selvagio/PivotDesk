# SideRotate — Fase 2: Criação da Tela Virtual e DisplayManager

> **Status:** Fase 2 concluída e validada empiricamente no MacBook Air M1 (`macOS 27.2.1`). Aguardando aprovação para avançar para a **Fase 3 — Captura utilizando ScreenCaptureKit**.

---

## 1. Objetivo

Implementar a estrutura base em SwiftPM, o bridge Objective-C dinâmico para a API privada `CGVirtualDisplay*`, o `VirtualDisplayManager` para criação/destruição de telas virtuais em orientação retrato e o `DisplayManager` para identificação de monitores conectados (incluindo o display Sidecar).

---

## 2. Arquivos Envolvidos

| Arquivo | Responsabilidade |
|---|---|
| [Package.swift](../Package.swift) | Definição do pacote SwiftPM (`CGVirtualDisplayBridge`, `SideRotateCore`, `SideRotatePhase2CLI`, `SideRotateTests`) |
| [CGVirtualDisplayBridge.h](../Sources/CGVirtualDisplayBridge/include/CGVirtualDisplayBridge.h) | Interface pública `SRVirtualDisplayHandle` exposta ao Swift |
| [CGVirtualDisplayBridge.m](../Sources/CGVirtualDisplayBridge/CGVirtualDisplayBridge.m) | Resolução dinâmica em runtime via `NSClassFromString` de `CGVirtualDisplay*`, sem referências de link-time |
| [VirtualDisplayConfig.swift](../Sources/SideRotateCore/Models/VirtualDisplayConfig.swift) | Presets retrato (`VirtualDisplayPreset`) e erros (`VirtualDisplayError`) |
| [VirtualDisplayManager.swift](../Sources/SideRotateCore/VirtualDisplayManager.swift) | Ciclo de vida da tela virtual (`createDisplay`, `updatePreset`, `destroyDisplay`) |
| [DisplayInfo.swift](../Sources/SideRotateCore/Models/DisplayInfo.swift) | Modelo `DisplayInfo` e `DisplayOrientation` |
| [DisplayManager.swift](../Sources/SideRotateCore/DisplayManager.swift) | Enumeração via `CGGetActiveDisplayList` + `NSScreen` + heurística `detectLikelySidecar` |
| [main.swift](../Sources/SideRotatePhase2CLI/main.swift) | CLI `SideRotatePhase2CLI` (`--list`, `--test-virtual`) com limpeza em `SIGINT` |
| [DisplayAndVirtualDisplayTests.swift](../Tests/SideRotateTests/DisplayAndVirtualDisplayTests.swift) | Suíte de testes unitários em Swift Testing (`Testing.framework`) |

---

## 3. Implementação (Subagentes em Paralelo)

A Fase 2 foi executada com 3 subagentes paralelos sobre contratos de interface compartilhados:
- **VirtualDisplay Bridge Engineer:** criou `Package.swift`, `CGVirtualDisplayBridge` e `VirtualDisplayManager`.
- **Display Manager Engineer:** criou `DisplayInfo` e `DisplayManager`.
- **Phase 2 CLI & QA Engineer:** criou `SideRotatePhase2CLI` e `DisplayAndVirtualDisplayTests`.

> **Nota de Toolchain:** Como o ambiente possui apenas CommandLineTools (sem `Xcode.app`), `XCTest.framework` não está disponível no SDK; os testes unitários foram implementados com `Testing.framework` (`import Testing`) carregando o plugin `libTestingMacros.dylib`.

---

## 4. Testes Executados e Saídas Reais

### 4.1 Testes Unitários (`swift test`)
4 testes em 1 suíte executados e aprovados em `0.002s`:
- `allPresetsArePortraitAndValid()` — passou
- `virtualDisplayRuntimeSupported()` — passou
- `virtualDisplayRejectsInvalidDimensions()` — passou
- `detectLikelySidecarHeuristic()` — passou

### 4.2 Listagem de Displays (`SideRotatePhase2CLI --list`)
Identificou corretamente o display interno e o iPad conectado via Sidecar:
```text
Connected displays (2):
  [1] Built-in Display
    Resolution : 2048 x 1280 (landscape)
    Flags      : isBuiltIn=true, isVirtual=false, isLikelySidecar=false
    Identifiers: vendor=0x0610, model=0xA047, serial=0xFD626D62
  [4] Sidecar Display (AirPlay)
    Resolution : 1321 x 918 (landscape)
    Flags      : isBuiltIn=false, isVirtual=false, isLikelySidecar=true
    Identifiers: vendor=0x6161706C, model=0x69506164, serial=0xC0A1CC5E
```

### 4.3 Criação e Destruição da Tela Virtual (`SideRotatePhase2CLI --test-virtual --preset fhd-portrait --duration 2`)
Executado fora do sandbox (pois a criação de `CGVirtualDisplay` exige acesso ao serviço Mach do WindowServer):
```text
Creating virtual display with preset 'fhd-portrait' (1080x1920)...
Created virtual display with displayID: 5
Verified virtual display in connectedDisplays(): SideRotate Virtual (1080 x 1920, portrait)
Keeping virtual display active for 2.00s...
Destroying virtual display 5...
Verified virtual display 5 removed from connectedDisplays().
```

---

## 5. Critérios de Aprovação

| Critério | Status |
|---|---|
| `CGVirtualDisplay` instanciado em runtime sem erro de linker | **Aprovado** |
| `displayID > 0` gerado e reconhecido pelo CoreGraphics em orientação retrato (`1080 x 1920`) | **Aprovado** |
| `DisplayManager` detecta o display Sidecar conectado (`isLikelySidecar=true`) | **Aprovado** |
| Tela virtual destruída limpo ao encerrar (removida de `connectedDisplays()`) | **Aprovado** |
| Suíte `swift test` passando 100% | **Aprovado** (4/4) |
