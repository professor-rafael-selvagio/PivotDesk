# SideRotate — Fase 1: Diagnóstico Técnico e Prova de Viabilidade

> **Status:** Fase 1 concluída para validação. Nenhum código de implementação foi escrito ainda, em conformidade com a Seção 8 do plano [SideRotate_Plano_Tecnico_Antigravity.md](../SideRotate_Plano_Tecnico_Antigravity.md).

---

## 1. Ambiente Verificado Empiricamente (Diagnóstico Local)

Verificações executadas diretamente no equipamento de desenvolvimento:

| Item | Resultado observado |
|---|---|
| **Hardware** | `MacBookAir10,1` (MacBook Air M1, Apple Silicon ARM64) |
| **Sistema operacional** | `macOS 27.2.1` (Build `26B131`) |
| **Toolchain ativa** | `/Library/Developer/CommandLineTools` — Swift `6.4.2` (`arm64-apple-macosx27.2.0`) |
| **Xcode.app** | **Não instalado** (`/Applications/Xcode*.app` ausente) |
| **Compilador Metal CLI** | `xcrun metal` e `xcrun metallib` **ausentes** |
| **Frameworks no SDK** | `AppKit.framework`, `CoreGraphics.framework`, `Metal.framework`, `MetalKit.framework`, `ScreenCaptureKit.framework`, `SwiftUI.framework` presentes |
| **Runtime `CGVirtualDisplay`** | **Confirmado presente** no `CoreGraphics.framework` em execução |

### Classes e seletores privados confirmados em runtime (ObjC Runtime)

A inspeção via `NSClassFromString` + `class_copyMethodList` confirmou as 4 classes privadas necessárias no macOS 27.2.1:

- **`CGVirtualDisplay`**: `initWithDescriptor:`, `applySettings:`, `displayID`, `rotation`, `modes`, `hiDPI`, `maxPixelsWide`, `maxPixelsHigh`, `sizeInMillimeters`, `name`, `vendorID`, `productID`, `serialNum`, `serialNumber`, `queue`, `terminationHandler`, `redPrimary`, `greenPrimary`, `bluePrimary`, `whitePoint`, `dealloc`.
- **`CGVirtualDisplayDescriptor`**: `init`, `setName:`, `setMaxPixelsWide:`, `setMaxPixelsHigh:`, `setSizeInMillimeters:`, `setVendorID:`, `setProductID:`, `setSerialNum:`, `setSerialNumber:`, `setQueue:`, `setDispatchQueue:`, `setTerminationHandler:`, `setDisplayInfoValue:forKey:`, `setRedPrimary:`, `setGreenPrimary:`, `setBluePrimary:`, `setWhitePoint:`.
- **`CGVirtualDisplaySettings`**: `init`, `setModes:`, `setHiDPI:`, `setRotation:`, `setIsReference:`, `setRefreshDeadline:`, `modes`, `hiDPI`, `rotation`, `isReference`, `refreshDeadline`.
- **`CGVirtualDisplayMode`**: `initWithWidth:height:refreshRate:`, `initWithWidth:height:refreshRate:transferFunction:`, `width`, `height`, `refreshRate`, `transferFunction`, `setTransferFunction:`.

---

## 2. Análise da Referência (`toho-stdio/sidecar-portrait-macos`)

- **Conceito arquitetural:** O projeto de referência demonstra que o fluxo viável no macOS para contornar a ausência de rotação nativa do Sidecar é:
  1. Instanciar uma tela virtual em dimensões retrato usando a API privada `CGVirtualDisplay`.
  2. Capturar o conteúdo dessa tela virtual via `ScreenCaptureKit` (`SCStream` apontando para o `SCDisplay` correspondente ao `displayID` virtual).
  3. Rotacionar os frames capturados e exibi-los em uma janela sem bordas em tela cheia posicionada sobre o display do Sidecar.
- **Modelo de distribuição:** Software utilitário open-source distribuído fora da Mac App Store (devido ao uso de API privada e ausência de App Sandbox).
- **Diretriz para o SideRotate:** A referência é utilizada apenas como validação conceitual de fluxo. Todo o código do SideRotate será escrito do zero, de forma limpa, modular e idiomática em Swift 6 / Metal / SwiftUI.

---

## 3. Arquitetura Proposta e Decisões Técnicas

### Estrutura de Módulos (SwiftPM)

Como o `Xcode.app` não está instalado no ambiente, o projeto será estruturado como um pacote **Swift Package Manager (SwiftPM)** nativo para macOS, sem dependência de `.xcodeproj`:

```text
PivotDesk/
├── Package.swift
├── Sources/
│   ├── CGVirtualDisplayBridge/      # Target ObjC/C: declarações mínimas de CGVirtualDisplay* + wrapper seguro
│   ├── SideRotateCore/              # Lógica desacoplada e testável
│   │   ├── DisplayManager.swift
│   │   ├── VirtualDisplayManager.swift
│   │   ├── ScreenCaptureManager.swift
│   │   ├── RotationRenderer.swift
│   │   ├── SidecarWindowManager.swift
│   │   └── PipelineCoordinator.swift
│   └── SideRotateApp/               # Executável SwiftUI + ciclo de vida AppKit (MainView)
├── Tests/
│   └── SideRotateTests/             # Testes unitários via `swift test`
├── Scripts/                         # Empacotamento .app, Info.plist e assinatura codesign
└── docs/
```

### Fluxo de Dados

```text
VirtualDisplayManager (CGVirtualDisplay retrato -> displayID)
        │
        ▼ (ScreenCaptureKit: SCDisplay == displayID)
ScreenCaptureManager (SCStream -> CVPixelBuffer / IOSurface a 60 FPS)
        │
        ▼ (CVMetalTextureCache zero-copy)
RotationRenderer (Metal: shader MSL 90° / 270° + aspect-fit sem distorção)
        │
        ▼ (MTKView / CAMetalLayer)
SidecarWindowManager (NSWindow borderless fullscreen no NSScreen do Sidecar)
```

### Decisões Técnicas Críticas (Adaptadas ao Ambiente)

1. **Compilação de Shaders Metal em Runtime:** Como `xcrun metal` e `xcrun metallib` não estão presentes nas CommandLineTools, os shaders MSL (Metal Shading Language) de rotação 90°/270° e ajuste de proporção serão compilados em runtime via `MTLDevice.makeLibrary(source:options:)`. Isso elimina a dependência do compilador offline do Xcode.
2. **Pipeline Zero-Copy com `IOSurface`:** Os frames entregues pelo `ScreenCaptureKit` chegam com backing de `IOSurface` (`CVPixelBuffer`). O `RotationRenderer` usará `CVMetalTextureCacheCreateTextureFromImage` para criar texturas Metal diretamente da GPU sem cópia de memória para CPU.
3. **Empacotamento `.app` sem Xcode:** A geração do bundle `SideRotate.app` será feita via script (`package_app.sh`) montando `Contents/MacOS/SideRotate`, `Contents/Info.plist`, recursos e assinatura local via `codesign`.

---

## 4. Viabilidade por Componente e Respostas às 8 Questões Obrigatórias

### Viabilidade dos Módulos

| Módulo | Viabilidade | Base Técnica |
|---|---|---|
| `DisplayManager` | **Alta** | APIs públicas `NSScreen` + `CoreGraphics` (`CGDisplayVendorNumber`, `CGDisplayModelNumber`, nome localizado). |
| `VirtualDisplayManager` | **Viável (com ressalva)** | API privada `CGVirtualDisplay` verificada ativa no macOS 27.2.1. Requer bridge ObjC e ausência de App Sandbox. |
| `ScreenCaptureManager` | **Alta** | API pública `ScreenCaptureKit` (`SCShareableContent`, `SCContentFilter`, `SCStream`). Exige permissão TCC de Gravação de Tela. |
| `RotationRenderer` | **Alta** | API pública `Metal` + `CoreVideo` (`CVMetalTextureCache`), compilação MSL em runtime, 90° e 270°. |
| `SidecarWindowManager` | **Alta** | `NSWindow` borderless posicionada no `frame` do `NSScreen` Sidecar + observação de `didChangeScreenParametersNotification`. |
| `MainView` | **Alta** | Interface SwiftUI minimalista com status, seletores de rotação/resolução, controles e telemetria de FPS. |

### Respostas às 8 Questões de Investigação Obrigatória

1. **Como o macOS identifica a tela Sidecar:**
   Via `NSScreen.screens`, extraindo `NSScreenNumber` (`CGDirectDisplayID`). O display Sidecar é identificado pela combinação de atributos no `IORegistry` / `IODisplayCreateInfoDictionary` (ex.: nome localizado do iPad, propriedades de framebuffer virtual/AirPlay) e características do `CGDisplay`. Como fallback seguro, o `DisplayManager` também permitirá seleção manual do monitor de destino pelo usuário.
2. **Como criar uma tela virtual em Apple Silicon:**
   Via `CGVirtualDisplay` + `CGVirtualDisplayDescriptor` + `CGVirtualDisplaySettings` + `CGVirtualDisplayMode`, configurando `maxPixelsWide < maxPixelsHigh` (ex.: `1668 x 2388` ou `1080 x 1920`) para que o macOS reconheça nativamente o desktop virtual em orientação retrato.
3. **Quais APIs estão disponíveis publicamente:**
   `AppKit`, `SwiftUI`, `CoreGraphics` (consulta de monitores), `ScreenCaptureKit` (captura), `Metal` / `MetalKit` (renderização e rotação), `CoreVideo` (`CVMetalTextureCache`) e `IOKit` (leitura de metadados de display).
4. **Quais APIs privadas são utilizadas por soluções semelhantes:**
   `CGVirtualDisplay`, `CGVirtualDisplayDescriptor`, `CGVirtualDisplaySettings` e `CGVirtualDisplayMode` dentro de `CoreGraphics.framework` (mesma família usada por BetterDisplay, DeskPad e `sidecar-portrait-macos`).
5. **Como capturar uma tela virtual com ScreenCaptureKit:**
   Após criar o `CGVirtualDisplay` e obter seu `displayID`, consulta-se `SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)` procurando o `SCDisplay` com `display.displayID == virtualDisplayID`, criando um `SCContentFilter(display:excludingWindows:)` e um `SCStream` a 60 FPS (`32BGRA`).
6. **Como apresentar uma janela em tela cheia na tela Sidecar:**
   Criando uma `NSWindow` com `.borderless`, `level = .normal` (ou `.floating` configurável), `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]`, posicionada exatamente no `frame` do `NSScreen` correspondente ao iPad Sidecar, contendo a `MTKView` de saída.
7. **Como manter a conexão Sidecar original:**
   O aplicativo **não altera processos do Sidecar** nem arquivos do sistema. O Sidecar permanece conectado normalmente como monitor estendido em paisagem; o SideRotate apenas projeta uma janela em tela cheia sobre ele.
8. **Limitações para cursor, toque e Apple Pencil:**
   - **Cursor (Mouse/Trackpad):** Funciona normalmente ao mover o ponteiro para o desktop virtual retrato; o `ScreenCaptureKit` (`showsCursor = true`) captura o cursor já na posição correta e ele é exibido rotacionado no iPad.
   - **Toque e Apple Pencil:** Limitação estrutural do macOS/Sidecar. Toques e Apple Pencil na tela do iPad incidem sobre a janela do player no display físico Sidecar (em paisagem), e não diretamente sobre as coordenadas da tela virtual retrato. Na v1, o iPad atua como monitor vertical controlado pelo mouse/trackpad/teclado do Mac.

---

## 5. APIs Públicas vs. Privadas, Entitlements e DriverKit

| Recurso | Classificação | Riscos e Requisitos |
|---|---|---|
| `NSScreen`, `NSWindow`, `SwiftUI` | **Pública** | Estável. Sem restrições especiais. |
| `ScreenCaptureKit` (`SCStream`) | **Pública** | Requer autorização do usuário em *Ajustes do Sistema > Privacidade e Segurança > Gravação de Tela*. |
| `Metal`, `MetalKit`, `CoreVideo` | **Pública** | Estável em Apple Silicon. Compilação MSL em runtime suportada nativamente. |
| `CGVirtualDisplay*` (`CoreGraphics`) | **Privada** | **Não documentada.** Pode mudar de assinatura em versões futuras do macOS; **incompatível com Mac App Store e App Sandbox**. |
| **App Sandbox / Entitlements** | **Distribuição direta** | O app rodará **sem App Sandbox** (assinatura ad-hoc para desenvolvimento local ou Developer ID para distribuição externa). |
| **Alternativa DriverKit (`IOUserFramebuffer`)** | **Pública / DEXT** | Substituiria `CGVirtualDisplay` de forma oficial, porém exige conta Apple Developer paga, solicitação e aprovação de entitlement específico pela Apple, e instalação/aprovação manual de Extensão do Sistema pelo usuário. **Descartada para o MVP** e documentada como caminho futuro caso necessário. |

---

## 6. Matriz de Riscos Técnicos e Mitigações

| Risco | Impacto | Probabilidade | Mitigação |
|---|---|---|---|
| Quebra ou alteração de seletores de `CGVirtualDisplay` em update do macOS | Alto | Média | Isolar acesso no target `CGVirtualDisplayBridge`, validar seletores em runtime com `responds(to:)` e falhar de forma graciosa com diagnóstico claro. |
| Negação ou revogação de permissão de Gravação de Tela (TCC) | Alto | Média | Checar `CGPreflightScreenCaptureAccess()`, guiar o usuário para os Ajustes do Sistema e exibir estado explícito na UI. |
| Desconexão súbita do Sidecar (Wi-Fi/cabo) ou sleep/wake do Mac | Médio | Alta | Assinar `NSApplication.didChangeScreenParametersNotification` e `NSWorkspace.willSleepNotification`; encerrar captura/janela e restaurar estado com segurança. |
| Vazamento de memória ou queda de FPS em 60 Hz | Médio | Média | Usar `CVMetalTextureCache` zero-copy, `queueDepth = 3`, `autoreleasepool` no callback de captura e liberação explícita de buffers ao parar. |
| Ausência de `Xcode.app` / `xcrun metal` no equipamento | Médio | Confirmada | Usar SwiftPM puro + compilação de shader MSL em runtime + scripts Shell para gerar `.app`. |

---

## 7. Plano de Execução em 8 Fases (e Orquestração com Agentes)

Cada fase seguirá o critério de **aprovação explícita antes de avançar** quando houver gate de validação:

| Fase | Objetivo | Arquivos Principais | Critério de Aprovação |
|---|---|---|---|
| **1 — Diagnóstico** *(atual)* | Investigar ambiente, viabilidade, APIs e riscos | `docs/FASE_1_DIAGNOSTICO_E_VIABILIDADE.md` | Relatório aprovado pelo usuário |
| **2 — Tela virtual** | Criar desktop virtual retrato via `CGVirtualDisplay` e identificar Sidecar | `Package.swift`, `CGVirtualDisplayBridge/`, `DisplayManager.swift`, `VirtualDisplayManager.swift` | Tela virtual retrato criada, visível nos Ajustes de Tela e destruída limpo ao encerrar |
| **3 — Captura** | Capturar a tela virtual com `ScreenCaptureKit` | `ScreenCaptureManager.swift` | Frames recebidos a ~60 FPS sem vazamento de memória |
| **4 — Rotação** | Rotacionar frames em 90° e 270° via Metal (MSL runtime) | `RotationRenderer.swift` | Saída correta em 90° e 270° preservando proporção sem distorção |
| **5 — Integração Sidecar** | Exibir stream rotacionado em janela borderless fullscreen no iPad | `SidecarWindowManager.swift`, `PipelineCoordinator.swift` | Imagem vertical renderizada no iPad via Sidecar com tratamento de desconexão |
| **6 — Interface** | Construir painel de controle SwiftUI | `MainView.swift`, `SideRotateApp.swift` | Todos os controles (status, 90°/270°, resolução, Iniciar/Parar/Restaurar, FPS, resolução atual) operacionais |
| **7 — Otimização e testes** | Ajustar latência, FPS, consumo de GPU/RAM e suíte de testes | `Tests/SideRotateTests/`, ajustes no pipeline | Testes unitários passando e benchmark estável sem leaks |
| **8 — Empacotamento** | Gerar `SideRotate.app` e documentar instalação/uso | `Scripts/package_app.sh`, `README.md` | `.app` executável gerado, assinado localmente e documentado |

### Estratégia de Agentes (a partir da Fase 2)

Após aprovação da Fase 1, o desenvolvimento será paralelizado com subagentes especializados:
- **Agente Bridge & VirtualDisplay:** responsável pelo `Package.swift`, `CGVirtualDisplayBridge` (ObjC) e `VirtualDisplayManager`.
- **Agente Display & Window:** responsável por `DisplayManager` (detecção Sidecar + fallback) e `SidecarWindowManager`.
- **Agente Capture & Metal:** responsável por `ScreenCaptureManager` (`ScreenCaptureKit`) e `RotationRenderer` (shaders MSL em runtime + `CVMetalTextureCache`).
- **Agente UI & QA:** responsável por `MainView`, `SideRotateTests` (`swift test`) e validação de build/memória.

---

## 8. Plano de Testes

1. **Testes Unitários (`swift test`):**
   - Cálculo de dimensões retrato (presets comuns de iPad e 1080×1920), matrizes/orientação 90° vs 270°, cálculo de viewport aspect-fit e máquina de estados do `PipelineCoordinator`.
2. **Testes de Integração Locais (MacBook Air M1):**
   - Criação e destruição repetida de `CGVirtualDisplay` sem deixar telas órfãs no WindowServer.
   - Captura real via `ScreenCaptureKit` da tela virtual com medição de FPS e uso de memória.
   - Compilação em runtime dos shaders Metal para 90° e 270°.
3. **Validação Manual com iPad (Sidecar):**
   - Conexão via Wi-Fi e cabo; alternância entre 90° e 270°; troca de resolução; desconexão abrupta do iPad; encerramento do app com restauração da configuração original de telas.
