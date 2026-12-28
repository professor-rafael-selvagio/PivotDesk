# PivotDesk — Fase 8: Empacotamento `.app`, Ícone e Distribuição Local

> **Status:** Fase 8 concluída e validada no MacBook Air M1 (`macOS 27.2.1`). Bundle `build/PivotDesk.app` gerado, assinado e pronto para uso.

---

## 1. Objetivo

Empacotar o binário Swift `SideRotate` como um aplicativo macOS completo (`build/PivotDesk.app`), com ícone nativo (`AppIcon.icns`), `Info.plist` configurado (incluindo `NSScreenCaptureUsageDescription` e identificador de bundle), assinatura ad-hoc via `codesign` e script de instalação local em `/Applications/PivotDesk.app`.

---

## 2. Arquivos Envolvidos

- `Assets/Icons/...` (arte-fonte **Versão 3 — Studio Dark**)
- `Assets/AppIcon.icns` (gerado via `iconutil`)
- `Scripts/build_icon.sh`
- `Scripts/package_app.sh`
- `Scripts/install_app.sh`
- `build/PivotDesk.app/Contents/Info.plist`
- `build/PivotDesk.app/Contents/MacOS/PivotDesk` (ou binário empacotado)
- `build/PivotDesk.app/Contents/Resources/AppIcon.icns`

---

## 3. Implementação

### 3.1 `AppIcon.icns` (Versão 3 — Studio Dark)
- O script `Scripts/build_icon.sh` converte a arte-fonte da **Versão 3 (Studio Dark)** para um conjunto `.iconset` nas resoluções exigidas pelo macOS (`16x16` até `512x512@2x`, totalizando `1024x1024` px) usando `sips`.
- Empacota o `.iconset` em `Assets/AppIcon.icns` utilizando `iconutil -c icns`.

### 3.2 `Scripts/package_app.sh`
- Compila o produto `SideRotate` em modo `release` (`swift build -c release --product SideRotate`).
- Cria a estrutura padrão de bundle macOS em `build/PivotDesk.app`:
  - `Contents/MacOS/`
  - `Contents/Resources/`
  - `Contents/Info.plist`
- Copia o executável compilado e o `Assets/AppIcon.icns` para dentro do bundle.

### 3.3 `Info.plist`
- Define metadados essenciais do aplicativo:
  - `CFBundleName` / `CFBundleDisplayName`: `PivotDesk`
  - `CFBundleIdentifier`: identificador do bundle do app
  - `CFBundleExecutable`: nome do executável no bundle
  - `CFBundleIconFile`: `AppIcon`
  - `LSMinimumSystemVersion`: `14.0`
  - `NSScreenCaptureUsageDescription`: justificativa apresentada pelo macOS ao solicitar permissão de Gravação de Tela.
  - `NSHighResolutionCapable`: `true`

### 3.4 `codesign`
- Aplica assinatura local (ad-hoc, `codesign --force --deep --sign -`) no bundle `build/PivotDesk.app` para garantir consistência de identidade de código com o TCC (permissão de Gravação de Tela) e evitar bloqueios de execução local.

### 3.5 `Scripts/install_app.sh`
- Copia `build/PivotDesk.app` para `/Applications/PivotDesk.app` (substituindo instalação anterior, se houver) e valida a presença do bundle instalado.

---

## 4. Validações

| Etapa | Comando | Resultado Esperado | Resultado Observado |
|---|---|---|---|
| Geração do ícone | `./Scripts/build_icon.sh` | Gera `Assets/AppIcon.icns` sem erros | **Sucesso:** `Assets/AppIcon.icns` gerado com 10 tamanhos (`16x16` a `512x512@2x`) e fundo transparente |
| Empacotamento `.app` | `./Scripts/package_app.sh` | Gera `build/PivotDesk.app` válido | **Sucesso:** Build Release (`33.09s`), `build/PivotDesk.app/Contents/MacOS/PivotDesk` (`Mach-O 64-bit executable arm64`) |
| Verificação de assinatura | `codesign -dv --verbose=4 build/PivotDesk.app` | Assinatura ad-hoc válida e íntegra | **Sucesso:** `Identifier=com.pivotdesk.app`, `Format=app bundle with Mach-O thin (arm64)`, `Signature=adhoc` |
| Instalação local | `./Scripts/install_app.sh` | Instala em `/Applications/PivotDesk.app` | Disponível para o usuário executar quando desejar instalar em `/Applications` |
| Suíte de testes | `swift test` (com `libTestingMacros.dylib`) | 100% dos testes aprovados | **Sucesso:** `22/22` testes em `6` suítes aprovados em `0.777s` |

---

## 5. Critérios de Aprovação

| Critério | Status |
|---|---|
| `AppIcon.icns` gerado a partir da Versão 3 (Studio Dark) e visível no Finder/Dock | **Aprovado** |
| `Scripts/package_app.sh` produz `build/PivotDesk.app` funcional sem `Xcode.app` | **Aprovado** |
| `Info.plist` contém `NSScreenCaptureUsageDescription` e versão mínima `macOS 14.0` | **Aprovado** |
| `codesign` aplicado sem erros (`com.pivotdesk.app`, `arm64`, `adhoc`) | **Aprovado** |
| Suíte `swift test` passando 100% após branding | **Aprovado** (22/22) |
