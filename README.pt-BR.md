<div align="center">
<img src="docs/icone.png" width="112" alt="">

# Command Remote Desktop

**Seu Mac, no Windows. Sem conta, sem nuvem.**

[English](README.md) · [Instalar](#instalar) · [O que faz](#o-que-faz) · [Roadmap](ROADMAP.pt-BR.md) · [Segurança](SECURITY.md)

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/pt-BR/login-dark.png"><img src="docs/pt-BR/login.png" width="438" alt="Janela de conexão: computador, usuário e senha"></picture>
</div>

O Command Remote Desktop tem duas partes: um app pequeno no **Mac** que você quer acessar e um único `.exe` no **Windows** que está na sua frente. Os dois conversam direto e cifrado, na rede de casa ou por uma VPN sua, como o [Tailscale](https://tailscale.com). O app não pede conta; o Tailscale, se você usar, tem a dele.

> **Situação: no começo (0.0.24).** Testado em poucas máquinas.

## O que faz

**Imagem e som**
- Vídeo HEVC por hardware, até 60 quadros por segundo, que se ajusta à rede
- O Mac assume a resolução que você escolher, com uma tela virtual, e o texto fica nítido. Retina quando o Windows está em 150% ou mais
- Som do Mac no seu computador
- Tela cheia com a barra que se esconde, como na Área de Trabalho Remota

**Teclado e mouse**
- Envia a *letra* digitada: os dois computadores podem ter teclados diferentes
- Atalhos que você já conhece: `Ctrl+C` no Windows vira `⌘C` no Mac
- Você escolhe para onde vão o `Alt+Tab` e a tecla Windows: para o Mac, para o PC, ou para o Mac só em tela cheia
- Rolagem horizontal e botões laterais do mouse

**Copiar e colar**
- Textos, imagens e arquivos, nos dois sentidos, com andamento. Dá para desligar

**Segurança e privacidade**
- Conexão cifrada (TLS). O Windows confere a identidade do Mac antes de enviar a senha
- Entra com a sua conta do Mac e desbloqueia o Mac para você
- Deixa o monitor do Mac preto enquanto você está conectado
- Bloqueia o Mac quando você desconecta (se a rede cair, você escolhe quanto ele espera), e também se o app do Mac fechar no meio

**Conforto**
- Reconecta sozinha depois de uma queda
- Avisa quando há uma versão nova, sem instalar nada. Dá para desligar
- Guarda vários Macs, cada um com o seu nome e as suas opções
- Português, inglês e espanhol, conforme o idioma do seu Windows e do seu Mac
- No Mac, fica na barra de menus; o ícone do Dock pode sumir ou ficar fixo
- Temas claro e escuro no estilo do Windows 11, iguais ao do Windows ou à sua escolha
- Abre junto com a sessão do Mac, e a janela fecha sozinha quando ele reinicia

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/pt-BR/opcoes-dark.png"><img src="docs/pt-BR/opcoes.png" alt="As cinco abas de opções: geral, exibição, recursos locais, privacidade e aplicativo"></picture>

## O que precisa

| | Mac (o que você acessa) | Windows (o que você usa) |
|---|---|---|
| Sistema | macOS 14 ou mais novo, chip Apple | Windows 10 ou 11, 64 bits |
| Rede | A mesma rede, ou uma VPN como o Tailscale | A mesma |
| Para compilar | Ferramentas de linha de comando do Xcode | [SDK do .NET 10](https://dotnet.microsoft.com/download) |
| Testado em | macOS 27, Mac mini M4 e M6 | Windows 11 |

A placa de vídeo do PC precisa decodificar HEVC. Quase todas as dos últimos dez anos fazem isso; algumas também pedem as *Extensões de Vídeo HEVC* da Microsoft Store.

## Instalar

Veja se já há arquivos prontos em [Releases](https://github.com/ehdu/command-remote-desktop/releases). Se houver, siga o quadro abaixo; se não, ou se preferir, compile cada lado uma vez, como nos passos 1 e 2.

<details>
<summary><b>Com os arquivos prontos</b>: os avisos que aparecem e o que fazer</summary>

Os arquivos ainda não têm as assinaturas pagas da Apple e da Microsoft. A da Apple [vai ser feita](ROADMAP.pt-BR.md#compromisso-a-assinatura-da-apple); por enquanto, o projeto não pode pagar. Até lá, os dois sistemas avisam na primeira vez. Baixe só da página de Releases deste repositório.

**No Mac**, sentado na frente dele:
1. Abra o `.pkg`. O macOS diz que não conseguiu verificar o arquivo: feche o aviso.
2. Vá em **Ajustes do Sistema → Privacidade e Segurança**, desça até o fim e clique em **Abrir Mesmo Assim**.
3. Siga o instalador. No fim o app abre e leva você às permissões.
4. Se o macOS perguntar se o app pode usar uma chave do chaveiro, digite a senha do Mac e clique em **Permitir Sempre**, e não em **Permitir**.

**Ao atualizar**, encerre a conexão remota e fique na frente do Mac: essa pergunta pode voltar a cada versão, e ninguém se conecta até ela ser respondida.

**No Windows:**
1. Abra o `.exe`. Se aparecer "O Windows protegeu o computador", clique em **Mais informações → Executar assim mesmo**.

**Para conferir um arquivo**, compare o SHA-256 dele com o publicado na versão:

```powershell
Get-FileHash "Command Remote Desktop Connection.exe"
```
```bash
shasum -a 256 "Command Remote Desktop.pkg"
```

Se você já usava uma cópia compilada por você, o Mac pede as permissões de novo ao passar para o `.pkg`, porque a assinatura é outra.
</details>

### 1. No Mac

```bash
xcode-select --install        # só se ainda não tiver as ferramentas
git clone https://github.com/ehdu/command-remote-desktop.git
cd command-remote-desktop/mac
bash instalar.sh
```

O Command Remote Desktop abre e leva você a cada permissão, em **Ajustes do Sistema → Privacidade e Segurança**:

1. **Gravação de Tela e do Áudio do Sistema**, para mostrar a tela e tocar o som
2. **Acessibilidade**, para usar o mouse e o teclado

Se o macOS pedir para encerrar e reabrir o app, aceite. Se perguntar se o app pode usar uma chave do chaveiro, clique em **Permitir Sempre**; isso pode voltar a cada atualização, então atualize na frente do Mac.

Não apague a pasta clonada: o app grava o registro nela, e as atualizações saem dela. O instalador cria ali um certificado local, para o macOS manter as permissões quando você atualizar.

**Prefere um instalador?** Rode `bash empacotar.sh` no lugar de `instalar.sh`. Ele gera `build.noindex/Command Remote Desktop.pkg`, que põe o app em Aplicativos e abre as mesmas telas. O pacote não tem a assinatura paga da Apple: na primeira vez, libere em **Privacidade e Segurança**. Instale na frente do Mac; com alguém conectado à distância, o instalador não continua.

### 2. No Windows

```powershell
git clone https://github.com/ehdu/command-remote-desktop.git
cd command-remote-desktop\windows
powershell -ExecutionPolicy Bypass -File publicar.ps1
```

Abra `Command Remote Desktop Connection.exe`, dentro de `pronto`. É um arquivo só, então pode copiar para onde quiser. O app não é assinado: o Windows pode avisar na primeira vez que você abrir uma cópia vinda de outro computador.

### 3. Conectar

1. No Mac, clique no ícone do app na barra de menus e em **Configurar**. A aba **Conexão** mostra o endereço e o **código deste Mac**. A chave no alto do menu liga e desliga o acesso remoto.
2. No Windows, digite esse endereço e o seu **usuário e senha do Mac**.
3. Clique em **Conectar**. Na primeira vez, compare o código da tela com o do Mac e só continue se forem iguais.

Para usar o Mac de fora de casa, use o Tailscale ou outra VPN. Não abra a porta no roteador: o app recusa quem vem direto da internet.

Para não decorar endereços, abra **Mostrar opções → Exibição** e dê um nome ao Mac. Ele aparece junto do endereço e no título da janela, e você também pode digitá-lo no lugar do endereço.

Com o app fixado na barra de tarefas, clique nele com o botão direito para ver os Macs recentes. Um clique já conecta, se a senha estiver salva.

## Teclado

| No Windows | No Mac |
|---|---|
| `Ctrl` esquerdo | `⌘ Command` |
| Tecla `Windows` | `⌘ Command` |
| `Ctrl` direito | `⌃ Control` |
| `Alt` | `⌥ Option` |
| `Alt+Tab` | Troca de programa (`⌘Tab`) |
| `Ctrl+Tab` | Próxima aba |
| `Win+Espaço` | Spotlight |
| `Win+Ctrl+Q` | Bloqueia o Mac |
| `Ctrl+Alt+Enter` | Entra e sai da tela cheia (fica no app) |

## Opções

| Aba | Opção | Para que serve |
|---|---|---|
| Geral | Nome deste Mac | Aparece junto do endereço e no título da janela |
| | Remover este computador | Apaga do PC o endereço, a senha e as opções salvas daquele Mac |
| Exibição | Resolução | Tamanho da mesa do Mac, ou "Manter a que o Mac já usa" |
| | Escala | Aumenta letras, menus e janelas do Mac, sem perder nitidez. O padrão é a escala do seu Windows |
| | Abrir em tela cheia | Já começa em tela cheia; aí o botão de maximizar volta para ela |
| | Qualidade | Automática (acompanha a internet, de 2 a 80 Mbps), máxima (80 Mbps), equilibrada (25) ou economia de dados (6) |
| Recursos Locais | Combinações de tecla | Para onde vão as combinações de tecla do Windows |
| | Área de transferência | Compartilha textos, imagens e arquivos copiados |
| | Som do Mac | Toca o som do Mac no PC |
| Privacidade | Bloquear ao desconectar | Fechar a janela bloqueia o Mac na hora. Se a rede cair, ele também pode bloquear na hora, ou esperar 1 ou 5 minutos você voltar. "Nunca bloquear" desliga |
| | Apagar o monitor do Mac | Deixa o monitor preto enquanto você usa |
| Aplicativo | Tema do aplicativo | Igual ao Windows, claro ou escuro |
| | Avisar de versão nova | Pergunta ao GitHub uma vez por dia e mostra um link. Não instala nada |

## Quando não há ninguém perto do Mac

- Desligue o repouso automático do Mac e mande ele religar depois de uma queda de energia: `sudo pmset -a sleep 0 autorestart 1`.
- Depois de reiniciar, o app só abre quando a sessão do usuário abre. Isso pede o **início de sessão automático**, que o macOS não permite com o **FileVault** ligado. Sem o FileVault o disco deixa de ser cifrado: pese o que importa mais para você.
- Tenha um segundo caminho, como o SSH, até confiar na configuração.

## Se algo não funcionar

| Problema | Tente |
|---|---|
| "O Mac não respondeu" | Veja se os dois estão na mesma rede, ou no Tailscale, e se o Command Remote Desktop aparece na barra de menus do Mac |
| A tela aparece, mas o mouse não age | Libere o Command Remote Desktop em Acessibilidade |
| Ele pede a Gravação de Tela | Libere, feche e abra o Command Remote Desktop |
| Depois de atualizar ou reiniciar o app, o Mac não responde | Veja se há uma pergunta do chaveiro na tela do Mac e clique em **Permitir Sempre** |
| "Muitas tentativas" | Foram cinco senhas erradas: espere cinco minutos |
| "Não é o Mac que você conhece" | O endereço agora é de outro computador, ou o Mac foi reinstalado. Só no segundo caso, remova o computador em **Geral** e confira o código de novo |
| Outra coisa | Registros: `mac/registro.txt` no Mac (com o instalador, `~/Library/Logs/Command Remote Desktop.log`) e `%LOCALAPPDATA%\CommandRemoteDesktop` no Windows |

## Limites de hoje

- Uma pessoa por vez, na conta que está aberta no Mac
- Uma tela só
- A tela virtual usa uma API privada do macOS, e uma versão futura pode quebrá-la. Nesse caso ainda dá para usar a resolução do próprio Mac
- A identidade do Mac também depende de uma função não documentada do macOS. Se ela sumir, o app não aceita conexões até ser atualizado: tenha um segundo caminho antes de atualizar o macOS

## Desinstalar

No Mac:

```bash
launchctl bootout gui/$UID/local.command-remote-desktop
rm ~/Library/LaunchAgents/local.command-remote-desktop.plist
rm -r ~/Applications/"Command Remote Desktop.app"   # com o instalador: sudo rm -r "/Applications/Command Remote Desktop.app"
```

Depois apague a pasta clonada. No Windows, apague o `.exe` e a pasta `%LOCALAPPDATA%\CommandRemoteDesktop`.

## Como funciona

O app do Mac captura a tela com o ScreenCaptureKit, comprime com o VideoToolbox e envia por uma conexão TCP cifrada com TLS, na porta 25250. O app do Windows decodifica na placa de vídeo, com o Media Foundation, e desenha com o Direct3D 11. O cursor viaja separado e é desenhado no Windows, por isso responde na hora.

## Participar

Ideias, relatos de erro e pull requests são bem-vindos, em português ou inglês. Veja o [CONTRIBUTING.md](CONTRIBUTING.md).

## Licença

[MIT](LICENSE). Sem vínculo com a Apple, a Microsoft ou a Tailscale. Os nomes pertencem aos seus donos. O app do Windows inclui [componentes de outros autores](THIRD-PARTY-NOTICES.txt), também de licença aberta.
