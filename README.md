# PivotDesk — Segunda tela vertical para macOS via Apple Sidecar

**Autor:** Rafael Selvagio

O **PivotDesk** permite utilizar um iPad conectado pelo Apple Sidecar como segunda tela em orientação retrato (`90°` ou `270°`) no macOS — sem substituir o Sidecar e sem modificar arquivos do sistema.

---

## Visão Geral

Por padrão, o Apple Sidecar opera apenas em modo paisagem. O **PivotDesk** cria uma tela virtual em modo retrato via CoreGraphics, captura o conteúdo dessa tela com `ScreenCaptureKit`, rotaciona os frames na GPU em tempo real via `Metal` e exibe o resultado em tela cheia na janela posicionada sobre o monitor do Sidecar.

Tudo roda em espaço de usuário, preservando a integridade do sistema operacional e o funcionamento nativo do Sidecar.

---

## Requisitos

- **Hardware:** MacBook Air M1 ou Mac com Apple Silicon (`ARM64`)
- **Sistema Operacional:** macOS 14 (Sonoma) ou superior
- **Ferramentas de Build:** Swift CommandLineTools (sem necessidade do `Xcode.app` completo)
- **Dispositivo Secundário:** iPad conectado via **Apple Sidecar**
- **Permissão:** Gravação de Tela (*Screen Recording*) concedida ao app

---

## Como usar (Passo a passo)

1. Conecte o iPad ao Mac pelo **Apple Sidecar**.
2. Abra o `PivotDesk.app`.
3. Conceda a permissão de Gravação de Tela em **Ajustes do Sistema > Privacidade e Segurança > Gravação de Tela**, se solicitada.
4. Escolha a **orientação** (`90°` ou `270°`), o modo de **escala** (`Ajustar` ou `Preencher`) e a **resolução** (recomendado: `Nativa do iPad` Retina).
5. Clique em **Iniciar Modo Vertical**.
6. Use **Ajustes de Tela** para posicionar a tela virtual ao lado do MacBook no arranjo de monitores.

---

## Compilação, Testes e Empacotamento

### Gerar ícone e empacotar `.app`

```bash
# 1. Gera Assets/AppIcon.icns a partir do ícone Studio Dark
./Scripts/build_icon.sh

# 2. Compila e empacota o bundle em build/PivotDesk.app
./Scripts/package_app.sh

# 3. Instala em /Applications/PivotDesk.app
./Scripts/install_app.sh
```

### Executar suíte de testes

Em ambientes com Swift CommandLineTools (sem `Xcode.app`), informe o caminho de `libTestingMacros.dylib` caso necessário ao executar os testes:

```bash
swift test
```

> Caso o linker ou macro plugin de testes exija explicitamente a biblioteca de macros do Swift Testing no ambiente CommandLineTools, passe o diretório contendo `libTestingMacros.dylib` via `-Xswiftc -plugin-path` ou `DYLD_LIBRARY_PATH`.

---

## Arquitetura Modular

O projeto é organizado em três módulos principais definidos no `Package.swift`:

- **`CGVirtualDisplayBridge`**
  - Bridge em Objective-C para criação e configuração de displays virtuais retrato via `CGVirtualDisplay`.
- **`SideRotateCore`**
  - `DisplayManager`: descoberta e monitoramento de telas físicas, Sidecar e displays virtuais.
  - `VirtualDisplayManager`: ciclo de vida e presets de resolução da tela virtual em modo retrato.
  - `ScreenCaptureManager`: captura de frames em baixa latência da tela virtual via `ScreenCaptureKit`.
  - `RotationRenderer`: pipeline GPU em `Metal` para rotação (`90°`/`270°`) e escala (`Ajustar`/`Preencher`).
  - `SidecarWindowManager`: gerenciamento da janela de exibição em tela cheia no monitor do Sidecar.
  - `PipelineCoordinator`: coordenação entre tela virtual, captura, renderização e janela do Sidecar.
  - `SideRotateViewModel`: estado reativo, preferências e comandos da interface.
- **`SideRotateApp`**
  - Aplicação SwiftUI/AppKit (`PivotDesk.app`) com painel de controle, checklist de prontidão e telemetria.

---

### Atualizações pelo App

O PivotDesk verifica automaticamente por novas versões publicadas no **GitHub Releases**. Você pode conferir e instalar atualizações diretamente na seção **Sobre & Atualizações** da janela principal ou pelo menu **PivotDesk > Verificar Atualizações…**.

---

## Limitações Conhecidas e API Privada

- **API Privada (`CGVirtualDisplay`):** o PivotDesk utiliza `CGVirtualDisplay` (API privada do `CoreGraphics`). Por esse motivo, o aplicativo é **incompatível com a Mac App Store e App Sandbox**, estando sujeito a alterações em futuras versões do macOS.
- **Toque e Apple Pencil na v1:** eventos de toque e Apple Pencil no iPad incidem sobre a janela do player em paisagem, e não diretamente sobre a tela virtual em retrato na v1 (o cursor do Mac funciona normalmente sobre a tela virtual).
