# SideRotate — Plano técnico e prompt para Google Antigravity

## 1. Visão geral

**SideRotate** é um aplicativo nativo para macOS, destinado inicialmente ao MacBook Air M1, com o objetivo de permitir o uso de um iPad conectado pelo Apple Sidecar como segunda tela em orientação vertical (retrato).

A proposta é preservar a conexão Sidecar da Apple e investigar uma arquitetura que crie uma tela virtual em formato retrato, capture seu conteúdo, aplique rotação e apresente o resultado no iPad.

> **Ressalva técnica:** o macOS não oferece uma API pública simples para criar e controlar uma tela virtual em todas as versões. A viabilidade da criação da tela virtual e sua integração com o Sidecar precisa ser comprovada antes de assumir que a solução funcionará. Recursos que dependam de APIs privadas, entitlements especiais ou DriverKit devem ser identificados e documentados.

## 2. Objetivo principal

O aplicativo deverá:

1. Identificar a tela Sidecar conectada.
2. Criar uma tela virtual em orientação retrato.
3. Capturar o conteúdo da tela virtual.
4. Rotacionar os frames em 90° ou 270°.
5. Exibir o resultado em uma janela sem bordas e em tela cheia na tela Sidecar.
6. Permitir utilizar o desktop virtual como uma segunda área de trabalho.

## 3. Arquitetura proposta

```text
MacBook Air M1
└── macOS + SideRotate
    ├── DisplayManager
    │   └── Identificação das telas conectadas
    ├── VirtualDisplayManager
    │   └── Criação e configuração da tela virtual
    ├── ScreenCaptureManager
    │   └── Captura da tela virtual
    ├── RotationRenderer
    │   └── Rotação e processamento dos frames com Metal
    └── SidecarWindowManager
        └── Exibição em tela cheia no iPad via Sidecar
```

### Fluxo esperado

1. O usuário conecta o iPad pelo Sidecar.
2. O SideRotate identifica a tela Sidecar.
3. O aplicativo cria uma tela virtual em formato retrato.
4. O usuário utiliza essa tela virtual como área de trabalho.
5. O ScreenCaptureKit captura o conteúdo.
6. O Metal aplica a rotação e o ajuste de proporção.
7. Uma janela sem bordas apresenta a imagem processada no iPad.

Essa arquitetura é uma hipótese de implementação. A etapa de prova de viabilidade deverá confirmar se o macOS permite realizar esse fluxo de forma confiável.

## 4. Tecnologias

| Tecnologia | Responsabilidade |
|---|---|
| Swift | Linguagem principal |
| SwiftUI | Interface do aplicativo |
| AppKit | Gerenciamento de janelas |
| CoreGraphics | Identificação e gerenciamento de monitores |
| ScreenCaptureKit | Captura de tela |
| Metal | Rotação e processamento dos frames |
| Xcode | Compilação e testes |

### Compatibilidade pretendida

- MacBook Air M1.
- Apple Silicon (ARM64).
- Versão do macOS instalada no equipamento de desenvolvimento.
- Sidecar sem fio.
- Possibilidade futura de conexão por cabo.

## 5. Módulos do aplicativo

### 5.1 DisplayManager

- Identificar monitores conectados.
- Identificar a tela Sidecar.
- Consultar resolução e características das telas.
- Gerenciar a seleção do monitor de destino.

### 5.2 VirtualDisplayManager

- Investigar e implementar a criação da tela virtual.
- Verificar a disponibilidade de `CGVirtualDisplay`.
- Investigar alternativas públicas e DriverKit.
- Documentar dependências de APIs privadas ou entitlements especiais.
- Configurar resolução e proporção retrato.

### 5.3 ScreenCaptureManager

- Capturar a tela virtual utilizando ScreenCaptureKit.
- Solicitar e gerenciar permissões.
- Processar os frames recebidos.
- Tratar falhas e interrupções da captura.

### 5.4 RotationRenderer

- Utilizar Metal para rotação dos frames.
- Implementar rotação de 90° e 270°.
- Ajustar escala, proporção e enquadramento.
- Evitar distorções.
- Priorizar desempenho e baixa latência.

### 5.5 SidecarWindowManager

- Identificar a tela Sidecar.
- Criar uma janela sem bordas.
- Exibir o conteúdo em tela cheia.
- Gerenciar posicionamento e encerramento.
- Tratar desconexões do iPad.

### 5.6 MainView

Interface principal em SwiftUI, com:

- Status da conexão Sidecar.
- Status da tela virtual.
- Seletor de rotação: 90° ou 270°.
- Seletor de resolução.
- Botão **Iniciar**.
- Botão **Parar**.
- Botão **Restaurar configurações**.
- Indicador de FPS.
- Indicador de resolução atual.

## 6. Requisitos técnicos

- Não modificar arquivos do sistema operacional.
- Não alterar diretamente os processos internos do Sidecar.
- Não utilizar BetterDisplay como dependência.
- Não exigir aplicativos adicionais no iPad.
- Não depender de serviços externos.
- Não utilizar transmissão pela internet.
- Priorizar processamento local.
- Evitar vazamentos de memória.
- Restaurar o estado anterior ao encerrar o aplicativo.
- Tratar falhas de permissão e desconexões.
- Não utilizar APIs privadas sem documentar riscos e limitações.

## 7. Investigação obrigatória

Antes da implementação, investigar:

1. Como o macOS identifica a tela Sidecar.
2. Como criar uma tela virtual em Apple Silicon.
3. Quais APIs estão disponíveis publicamente.
4. Quais APIs privadas são utilizadas por soluções semelhantes.
5. Como capturar uma tela virtual com ScreenCaptureKit.
6. Como apresentar uma janela em tela cheia na tela Sidecar.
7. Como manter a conexão Sidecar original.
8. Quais limitações existem para cursor, toque e Apple Pencil.

Utilizar documentação oficial da Apple e projetos públicos do GitHub como referências.

### Referência inicial

- Projeto de referência: https://github.com/toho-stdio/sidecar-portrait-macos

O código de referência deve ser analisado antes de qualquer reutilização. Não copiar código sem compreender sua implementação, licença e dependências.

## 8. Plano de execução

| Fase | Entrega | Critério de aprovação |
|---|---|---|
| 1 — Diagnóstico | Investigar macOS, Sidecar e APIs disponíveis | Relatório de viabilidade e riscos |
| 2 — Tela virtual | Criar desktop virtual em formato retrato | Tela virtual criada e identificável |
| 3 — Captura | Capturar a tela virtual com ScreenCaptureKit | Frames recebidos corretamente |
| 4 — Rotação | Rotacionar com Metal | Imagem correta em 90° e 270° |
| 5 — Integração | Exibir o conteúdo no iPad via Sidecar | Imagem vertical apresentada no iPad |
| 6 — Interface | Desenvolver painel de controle | Controles funcionando |
| 7 — Otimização | Melhorar FPS, latência e consumo | Testes de desempenho aprovados |
| 8 — Distribuição | Gerar aplicativo `.app` | Instalação e execução documentadas |

Cada fase deverá conter:

- Objetivo.
- Arquivos envolvidos.
- Implementação.
- Testes.
- Resultado esperado.
- Critérios de aprovação.

Não avançar para a próxima fase enquanto houver falha em um critério da fase atual.

## 9. Prompt para Google Antigravity

Copie o conteúdo abaixo para o Google Antigravity:

---

# Projeto: SideRotate

## Papel do agente

Atue como engenheiro de software especializado em macOS, Swift, SwiftUI, CoreGraphics, ScreenCaptureKit, Metal e Apple Silicon.

Seu objetivo é desenvolver um aplicativo nativo chamado **SideRotate**, destinado ao MacBook Air M1, que permita utilizar um iPad conectado pelo Apple Sidecar como uma segunda tela em orientação vertical (retrato).

## 1. Objetivo principal

O macOS Sidecar normalmente utiliza o iPad em orientação horizontal.

O SideRotate deverá contornar essa limitação sem substituir o Sidecar.

A solução deverá:

1. Identificar a tela Sidecar conectada.
2. Criar uma tela virtual em orientação retrato.
3. Capturar o conteúdo da tela virtual.
4. Rotacionar os frames em 90° ou 270°.
5. Exibir o resultado em uma janela sem bordas e em tela cheia na tela Sidecar.
6. Permitir utilizar o desktop virtual como uma segunda área de trabalho.

## 2. Stack tecnológica

Utilize prioritariamente:

- Swift como linguagem principal.
- SwiftUI para interface.
- AppKit para gerenciamento de janelas.
- CoreGraphics para identificação e gerenciamento de monitores.
- ScreenCaptureKit para captura de tela.
- Metal para processamento e rotação dos frames.
- Xcode para compilação e testes.

Compatibilidade obrigatória:

- MacBook Air M1.
- Apple Silicon ARM64.
- macOS instalado no equipamento do desenvolvedor.
- Sidecar sem fio e, futuramente, conexão por cabo.

## 3. Arquitetura esperada

Organize o projeto em módulos independentes:

**DisplayManager**
- Identificar monitores conectados.
- Identificar a tela Sidecar.
- Gerenciar a tela virtual.
- Configurar resolução e proporção.

**VirtualDisplayManager**
- Implementar a criação da tela virtual.
- Investigar a disponibilidade de CGVirtualDisplay.
- Investigar alternativas públicas e DriverKit.
- Não assumir que APIs privadas estarão disponíveis em todas as versões do macOS.

**ScreenCaptureManager**
- Capturar a tela virtual usando ScreenCaptureKit.
- Gerenciar permissões.
- Processar os frames recebidos.

**RotationRenderer**
- Utilizar Metal para rotação.
- Implementar 90° e 270°.
- Ajustar escala, proporção e enquadramento.
- Evitar distorções.

**SidecarWindowManager**
- Identificar a tela Sidecar.
- Criar janela sem bordas.
- Exibir conteúdo em tela cheia.
- Gerenciar posicionamento e encerramento.

**MainView**
- Interface principal em SwiftUI.
- Configurações de rotação.
- Resolução.
- Iniciar e parar transmissão.
- Indicadores de conexão e funcionamento.

## 4. Interface desejada

Criar uma interface minimalista e moderna.

Nome: SideRotate.

Tela principal:

- Status da conexão Sidecar.
- Status da tela virtual.
- Seletor de rotação:
  - 90 graus.
  - 270 graus.
- Seletor de resolução.
- Botão INICIAR.
- Botão PARAR.
- Botão RESTAURAR CONFIGURAÇÕES.
- Indicador de FPS.
- Indicador de resolução atual.

## 5. Requisitos técnicos importantes

- Não modificar arquivos do sistema operacional.
- Não alterar diretamente os processos internos do Sidecar.
- Não utilizar BetterDisplay como dependência.
- Não exigir aplicativos adicionais no iPad.
- Não criar soluções que dependam de serviços externos.
- Não utilizar transmissão pela internet.
- Priorizar processamento local.
- Evitar vazamento de memória.
- Restaurar o estado anterior ao encerrar o aplicativo.
- Tratar falhas de permissão e desconexões.
- Não utilizar APIs privadas sem documentar os riscos e as limitações.

## 6. Investigação obrigatória antes da implementação

Antes de escrever o código, investigue:

1. Como o macOS identifica a tela Sidecar.
2. Como criar uma tela virtual em Apple Silicon.
3. Quais APIs estão disponíveis publicamente.
4. Quais APIs privadas são utilizadas por soluções semelhantes.
5. Como capturar uma tela virtual com ScreenCaptureKit.
6. Como apresentar uma janela em tela cheia na tela Sidecar.
7. Como manter a conexão Sidecar original.
8. Quais limitações existem para cursor, toque e Apple Pencil.

Utilize documentação oficial da Apple e projetos públicos do GitHub como referências.

Projeto de referência para investigação:

https://github.com/toho-stdio/sidecar-portrait-macos

Não copie código sem compreender sua implementação e suas dependências.

## 7. Plano de execução

Divida o desenvolvimento em oito fases:

FASE 1 — Diagnóstico e prova de viabilidade.  
FASE 2 — Criação da tela virtual.  
FASE 3 — Captura utilizando ScreenCaptureKit.  
FASE 4 — Rotação utilizando Metal.  
FASE 5 — Exibição na tela Sidecar.  
FASE 6 — Desenvolvimento da interface.  
FASE 7 — Otimização e testes.  
FASE 8 — Empacotamento do aplicativo.

Cada fase deverá possuir:

- Objetivo.
- Arquivos envolvidos.
- Implementação.
- Testes.
- Resultado esperado.
- Critérios de aprovação.

## 8. Regras de desenvolvimento

IMPORTANTE:

Não comece implementando todas as funcionalidades de uma vez.

Primeiro, produza um documento técnico contendo:

- Arquitetura proposta.
- Viabilidade de cada componente.
- APIs necessárias.
- Dependências.
- Limitações do macOS.
- Riscos técnicos.
- Estratégia de implementação.
- Plano de testes.

Identifique explicitamente qualquer recurso que dependa de API privada, entitlement especial ou driver.

Não apresente funcionalidades hipotéticas como se já estivessem implementadas.

Após concluir o planejamento, apresente a FASE 1 para validação.

Trabalhe gradualmente, implementando uma fase por vez e aguardando aprovação antes de avançar.

Não avance quando houver falha em um critério de aprovação.

## 9. Resultado final esperado

Entregar um aplicativo macOS nativo, chamado SideRotate, com:

- Projeto-fonte organizado.
- Código Swift documentado.
- Interface SwiftUI.
- Compatibilidade com MacBook Air M1.
- Uso do iPad como segunda tela vertical através do Sidecar.
- Rotação de 90° e 270°.
- Controle de transmissão.
- Instruções de instalação.
- Aplicativo compilado em formato `.app`.

Comece pela investigação técnica e pelo planejamento. Não implemente antes de apresentar a arquitetura e os riscos.

---

## 10. Estratégia recomendada

O primeiro objetivo é conseguir criar uma tela virtual vertical e fazê-la aparecer no iPad.

Somente depois de comprovar essa etapa, desenvolver a interface e as funcionalidades complementares.

Isso reduz o risco de investir tempo em um aplicativo completo antes de validar a parte tecnicamente mais difícil.
