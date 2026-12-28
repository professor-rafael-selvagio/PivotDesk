# SideRotate — Fase 4: Rotação utilizando Metal

> **Status:** Fase 4 concluída e validada na GPU Apple Silicon M1 (`macOS 27.2.1`). Aguardando aprovação para avançar para a **Fase 5 — Integração e exibição na tela Sidecar**.

---

## 1. Objetivo

Implementar o pipeline de rotação e ajuste de proporção em GPU utilizando `Metal`, `MetalKit` e `CVMetalTextureCache`, compilando os shaders MSL em runtime (sem dependência de `xcrun metal`), suportando rotações de `90°` e `270°` com preservação de aspect ratio (`aspectFit` e `aspectFill`) sem distorções.

---

## 2. Arquivos Envolvidos

| Arquivo | Responsabilidade |
|---|---|
| [Package.swift](../Package.swift) | Vinculação dos frameworks `Metal` e `MetalKit` ao `SideRotateCore` |
| [RotationConfig.swift](../Sources/SideRotateCore/Models/RotationConfig.swift) | `RotationAngle` (`90°`/`270°`), `ScalingMode`, `AspectScale`, `RotationMath` e `RotationRendererError` |
| [RotationRenderer.swift](../Sources/SideRotateCore/RotationRenderer.swift) | Compilação MSL em runtime, `CVMetalTextureCache` zero-copy, `renderOffscreen(...)` e `MTKViewDelegate` |
| [RotationRendererTests.swift](../Tests/SideRotateTests/RotationRendererTests.swift) | Testes unitários e de GPU offscreen validando os 4 cantos em `90°` e `270°` |

---

## 3. Implementação

- **Compilação MSL em runtime:** `device.makeLibrary(source:options:)` compila os shaders `rotationVertex` e `rotationFragment` na inicialização do `RotationRenderer`.
- **Mapeamento de rotação em UV:**
  - `90°` (`clockwise90`): `srcUV = float2(outUV.y, 1.0 - outUV.x)`
  - `270°` (`clockwise270`): `srcUV = float2(1.0 - outUV.y, outUV.x)`
- **Zero-copy:** `makeTexture(from pixelBuffer:)` usa `CVMetalTextureCacheCreateTextureFromImage` com formato `.bgra8Unorm`.
- **Proporção sem distorção:** `RotationMath.computeNDCScale(...)` ajusta a escala NDC conforme `aspectFit` (letterbox/pillarbox preto) ou `aspectFill`.

---

## 4. Testes Executados (`swift test` na GPU M1)

11 testes em 3 suítes executados e aprovados em `0.516s`:
- Suíte `Display and VirtualDisplay Tests`: 4/4 aprovados.
- Suíte `ScreenCapture Tests`: 3/3 aprovados.
- Suíte `RotationRenderer Tests`: 4/4 aprovados:
  - `testRotatedSizeSwapsDimensions`
  - `testAspectFitAndFillNDCScale`
  - `testRuntimeMetalShaderCompilation` (compilação MSL real na GPU M1)
  - `testOffscreenGPURotation90And270CornerColors` (textura `2×4` BGRA com 4 cores distintas nos cantos rotacionada na GPU para `4×2`, validando pixel a pixel os 4 cantos em `90°` e `270°`).

---

## 5. Critérios de Aprovação

| Critério | Status |
|---|---|
| Shaders MSL compilados em runtime sem `Xcode.app` / `xcrun metal` | **Aprovado** |
| Rotação GPU `90°` e `270°` validada pixel a pixel nos 4 cantos | **Aprovado** |
| Cálculo de proporção (`aspectFit` / `aspectFill`) sem distorções | **Aprovado** |
| Suíte `swift test` (Fases 2, 3 e 4) passando 100% | **Aprovado** (11/11) |
