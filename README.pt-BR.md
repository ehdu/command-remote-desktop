<div align="center">
<img src="docs/icon.png" width="112" alt="">

# Command Remote Desktop

**Controle o seu Mac pelo Windows. Rápido, cifrado, sem conta e sem nuvem.**

<a href="https://github.com/ehdu/command-remote-desktop/releases/latest"><img src="https://img.shields.io/github/v/release/ehdu/command-remote-desktop?label=vers%C3%A3o&color=0a63c9" alt="Versão mais recente"></a>
<a href="https://github.com/ehdu/command-remote-desktop/actions/workflows/ci.yml"><img src="https://github.com/ehdu/command-remote-desktop/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-0a63c9" alt="MIT"></a>

### [Baixar para Mac e Windows](https://github.com/ehdu/command-remote-desktop/releases/latest)

[English](README.md) · [Instalar](#instalar) · [Guia](docs/pt-BR/guide.md) · [Solução de problemas](docs/pt-BR/troubleshooting.md) · [Roadmap](docs/pt-BR/ROADMAP.md)

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/pt-BR/login-dark.png"><img src="docs/pt-BR/login.png" width="438" alt="Janela de conexão: computador, usuário e senha"></picture>
</div>

Um app pequeno no **Mac** que você quer acessar e um único `.exe` no **Windows** que está na sua frente. Os dois conversam direto, na rede de casa ou por uma VPN sua, como o [Tailscale](https://tailscale.com).

> **No começo:** testado em poucas máquinas. [Conte como foi na sua](https://github.com/ehdu/command-remote-desktop/discussions).

## Por que usar

- **Nítido e fluido.** Vídeo HEVC por hardware, até 60 quadros por segundo, na resolução da sua tela, com som.
- **Parece Windows.** `Ctrl+C` vira `⌘C`, `Alt+Tab` troca os programas do Mac, e os acentos saem certos mesmo com teclados diferentes.
- **Copie e cole** textos, imagens e arquivos, nos dois sentidos.
- **Privado.** Cifrado, com a identidade do Mac conferida antes de a senha ser enviada. O monitor do Mac fica preto enquanto você trabalha, e ele bloqueia quando você sai.
- **Simples.** Sem conta e sem servidor. Reconecta sozinho e guarda os seus Macs.
- Em português, inglês e espanhol, nos temas claro e escuro.

## O que precisa

| | Mac (o que você acessa) | Windows (o que você usa) |
|---|---|---|
| Sistema | macOS 14 ou mais novo, chip Apple | Windows 10 ou 11, 64 bits |
| Rede | A mesma rede, ou uma VPN como o Tailscale | A mesma |
| Testado em | macOS 27, Mac mini M4 e M6 | Windows 11 |

A placa de vídeo do PC precisa decodificar HEVC. Quase todas as dos últimos dez anos fazem isso; algumas também pedem as *Extensões de Vídeo HEVC* da Microsoft Store.

## Instalar

Baixe o `.pkg` e o `.exe` da [versão mais recente](https://github.com/ehdu/command-remote-desktop/releases/latest).

### 1. No Mac

1. Abra o `.pkg`. O macOS diz que não conseguiu verificá-lo: feche o aviso, vá em **Ajustes do Sistema → Privacidade e Segurança** e clique em **Abrir Mesmo Assim**.
2. Siga o instalador. No fim o app abre e mostra as duas permissões que você precisa liberar: **Gravação de Tela e do Áudio do Sistema** e **Acessibilidade**.
3. Se o macOS perguntar sobre uma chave do chaveiro, digite a senha do Mac e clique em **Permitir Sempre**.

### 2. No Windows

Abra o `.exe`. Não há nada para instalar. Se o Windows mostrar um aviso, clique em **Mais informações → Executar assim mesmo**.

### 3. Conectar

1. No Mac, clique no ícone do app na barra de menus e em **Configurar**. A aba **Conexão** mostra o endereço e o **código deste Mac**.
2. No Windows, digite esse endereço e o seu **usuário e senha do Mac**, e clique em **Conectar**.
3. Na primeira vez, compare o código nas duas telas e só continue se forem iguais.

**Fora de casa**, use o Tailscale ou outra VPN nos dois computadores. Não abra a porta no roteador: o app recusa quem vem direto da internet.

Os avisos aparecem porque os arquivos ainda não têm as assinaturas pagas da Apple e da Microsoft. [Por que, e como conferir os arquivos](docs/pt-BR/troubleshooting.md#por-que-aparecem-avisos-e-como-conferir-os-arquivos).

## Saiba mais

| Para todos | Para quem programa (em inglês) |
|---|---|
| [Guia: teclado e opções](docs/pt-BR/guide.md) | [Como funciona](docs/architecture.md) |
| [Solução de problemas](docs/pt-BR/troubleshooting.md) | [Compilar](docs/building.md) |
| [Segurança](docs/pt-BR/SECURITY.md) | [Como participar](docs/pt-BR/CONTRIBUTING.md) |
| [O que mudou](docs/pt-BR/CHANGELOG.md) | [Issues para começar](https://github.com/ehdu/command-remote-desktop/labels/good%20first%20issue) |

## Participar

Relatos de erro, traduções, testes em outros computadores e código são bem-vindos, em português ou inglês. [Veja como começar](docs/pt-BR/CONTRIBUTING.md).

Se o app for útil para você, uma ⭐ ajuda outras pessoas a encontrá-lo.

## Licença

[MIT](LICENSE). Sem vínculo com a Apple, a Microsoft ou a Tailscale. Os nomes pertencem aos seus donos. O app do Windows inclui [componentes de outros autores](THIRD-PARTY-NOTICES.txt), também de licença aberta.
