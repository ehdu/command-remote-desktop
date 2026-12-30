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
| Testado em | macOS 27, Mac mini M4 e M6 | Windows 11 |

A placa de vídeo do PC precisa decodificar HEVC. Quase todas as dos últimos dez anos fazem isso; algumas também pedem as *Extensões de Vídeo HEVC* da Microsoft Store.

## Instalar

Baixe os dois arquivos da [versão mais recente](https://github.com/ehdu/command-remote-desktop/releases/latest): o `.pkg` para o Mac e o `.exe` para o Windows.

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

<details>
<summary><b>Atualizar</b></summary>

Baixe os arquivos novos e abra do mesmo jeito. No Mac, encerre antes a conexão remota e fique na frente dele: a pergunta do chaveiro pode voltar, e ninguém se conecta até ela ser respondida.
</details>

<details>
<summary><b>Por que aparecem avisos, e como conferir os arquivos</b></summary>

Os arquivos ainda não têm as assinaturas pagas da Apple e da Microsoft. A da Apple [vai ser feita](ROADMAP.pt-BR.md#compromisso-a-assinatura-da-apple). Baixe só deste repositório e compare o SHA-256 com o que aparece na versão:

```powershell
Get-FileHash "Command Remote Desktop Connection.exe"
```
```bash
shasum -a 256 "Command Remote Desktop.pkg"
```
</details>

<details>
<summary><b>Compilar você mesmo</b></summary>

No Mac, com as ferramentas de linha de comando do Xcode (`xcode-select --install`):

```bash
git clone https://github.com/ehdu/command-remote-desktop.git
cd command-remote-desktop/mac
bash instalar.sh
```

Não apague a pasta: as atualizações saem dela, e nela fica o certificado que faz o macOS lembrar das permissões. Para gerar um `.pkg`, rode `bash empacotar.sh`. Ao trocar entre a sua compilação e o `.pkg` da versão publicada, o Mac pede as permissões de novo.

No Windows, com o [SDK do .NET 10](https://dotnet.microsoft.com/download):

```powershell
git clone https://github.com/ehdu/command-remote-desktop.git
cd command-remote-desktop\windows
powershell -ExecutionPolicy Bypass -File publicar.ps1
```

O `.exe` fica na pasta `pronto`.
</details>

## Usar

- **Dê um nome a cada Mac** em **Mostrar opções → Geral**. Depois é só digitar o nome no lugar do endereço.
- **Fixe o app na barra de tarefas** e clique nele com o botão direito para ver os Macs recentes. Um clique já conecta, se a senha estiver salva.
- **Ligue ou desligue o acesso remoto** na chave do alto do menu do app, no Mac.

### Teclado

| No Windows | No Mac |
|---|---|
| `Ctrl` esquerdo ou tecla `Windows` | `⌘ Command` |
| `Ctrl` direito | `⌃ Control` |
| `Alt` | `⌥ Option` |
| `Alt+Tab` | Troca de programa |
| `Win+Espaço` | Spotlight |
| `Win+Ctrl+Q` | Bloqueia o Mac |
| `Ctrl+Alt+Enter` | Entra e sai da tela cheia |

<details>
<summary><b>Todas as opções</b></summary>

| Aba | Opção | Para que serve |
|---|---|---|
| Geral | Nome deste Mac | Aparece junto do endereço e no título da janela |
| | Remover este computador | Apaga do PC o endereço, a senha e as opções daquele Mac |
| Exibição | Resolução | Tamanho da tela do Mac, ou a que ele já usa |
| | Escala | Letras, menus e janelas maiores, sem perder nitidez |
| | Abrir em tela cheia | Já começa em tela cheia |
| | Qualidade | Automática, máxima, equilibrada ou economia de dados |
| Recursos Locais | Combinações de tecla | Onde agem o `Alt+Tab` e a tecla Windows |
| | Área de transferência | Copia textos, imagens e arquivos entre os dois |
| | Som do Mac | Toca o som do Mac no PC |
| Privacidade | Bloquear ao desconectar | Fechar a janela bloqueia o Mac na hora. Se a rede cair, ele pode esperar você por 1 ou 5 minutos |
| | Apagar o monitor do Mac | Deixa o monitor preto enquanto você usa |
| Aplicativo | Tema do aplicativo | Igual ao Windows, claro ou escuro |
| | Avisar de versão nova | Pergunta ao GitHub uma vez por dia. Não instala nada |
</details>

## Ajuda

| Problema | Tente |
|---|---|
| "O Mac não respondeu" | Veja se os dois estão na mesma rede ou VPN, e se o app aparece na barra de menus do Mac |
| Parou de responder depois de atualizar ou reiniciar | Procure uma pergunta do chaveiro na tela do Mac e clique em **Permitir Sempre** |
| O mouse não age | Libere o app em Acessibilidade, no Mac |
| Ele pede a Gravação de Tela | Libere, feche e abra o app no Mac |
| "Muitas tentativas" | Foram cinco senhas erradas: espere cinco minutos |
| "Não é o Mac que você conhece" | O endereço é de outro computador, ou o Mac foi reinstalado. Só no segundo caso, remova-o em **Geral** e confira o código de novo |

<details>
<summary><b>Quando não há ninguém perto do Mac</b></summary>

- Mantenha-o acordado e faça-o religar depois de uma queda de energia: `sudo pmset -a sleep 0 autorestart 1`.
- Depois de reiniciar, o app só abre quando a sessão do usuário abre. Isso pede o **início de sessão automático**, que o macOS não permite com o **FileVault** ligado. Sem o FileVault o disco não é cifrado: pese o que importa mais para você.
- Tenha um segundo caminho, como o SSH.
</details>

<details>
<summary><b>Limites de hoje</b></summary>

- Uma pessoa por vez, na conta que está aberta no Mac, e uma tela só.
- A tela virtual e a identidade do Mac usam funções do macOS que a Apple não documenta. Uma versão futura pode quebrá-las: sem a primeira, a resolução do próprio Mac continua funcionando; sem a segunda, o app não aceita conexões até ser atualizado.
</details>

<details>
<summary><b>Registros</b></summary>

- Mac: `~/Library/Logs/Command Remote Desktop.log`, ou `mac/registro.txt` se você mesmo compilou.
- Windows: `%LOCALAPPDATA%\CommandRemoteDesktop`.
</details>

<details>
<summary><b>Desinstalar</b></summary>

No Mac:

```bash
launchctl bootout gui/$UID/local.command-remote-desktop
rm ~/Library/LaunchAgents/local.command-remote-desktop.plist
sudo rm -r "/Applications/Command Remote Desktop.app"
```

Se você mesmo compilou, o app está em `~/Applications`: apague-o ali, e também a pasta clonada. No Windows, apague o `.exe` e a pasta `%LOCALAPPDATA%\CommandRemoteDesktop`.
</details>

## Como funciona

O app do Mac captura a tela com o ScreenCaptureKit, comprime com o VideoToolbox e envia por uma conexão TCP cifrada com TLS, na porta 25250. O app do Windows decodifica na placa de vídeo, com o Media Foundation, e desenha com o Direct3D 11. O cursor viaja separado e é desenhado no Windows, por isso responde na hora.

## Participar

Ideias, relatos de erro e pull requests são bem-vindos, em português ou inglês. Veja o [CONTRIBUTING.md](CONTRIBUTING.md).

## Licença

[MIT](LICENSE). Sem vínculo com a Apple, a Microsoft ou a Tailscale. Os nomes pertencem aos seus donos. O app do Windows inclui [componentes de outros autores](THIRD-PARTY-NOTICES.txt), também de licença aberta.
