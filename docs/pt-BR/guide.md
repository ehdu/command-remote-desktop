# Guia de uso

[English](../guide.md) · [Voltar ao README](../../README.pt-BR.md)

- **Dê um nome a cada Mac** em **Mostrar opções → Geral**. Depois é só digitar o nome no lugar do endereço.
- **Fixe o app na barra de tarefas** e clique nele com o botão direito para ver os Macs recentes. Um clique já conecta, se a senha estiver salva.
- **Ligue ou desligue o acesso remoto** na chave do alto do menu do app, no Mac.

## Teclado

| No Windows | No Mac |
|---|---|
| `Ctrl` esquerdo ou tecla `Windows` | `⌘ Command` |
| `Ctrl` direito | `⌃ Control` |
| `Alt` | `⌥ Option` |
| `Alt+Tab` | Troca de programa |
| `Win+Espaço` | Spotlight |
| `Win+Ctrl+Q` | Bloqueia o Mac |
| `Ctrl+Alt+Enter` | Entra e sai da tela cheia |

## Todas as opções

Ficam em **Mostrar opções**, na janela de conexão.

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

<picture><source media="(prefers-color-scheme: dark)" srcset="options-dark.png"><img src="options.png" alt="As cinco abas de opções: geral, exibição, recursos locais, privacidade e aplicativo"></picture>

## Quando não há ninguém perto do Mac

- Mantenha-o acordado e faça-o religar depois de uma queda de energia: `sudo pmset -a sleep 0 autorestart 1`.
- Depois de reiniciar, o app só abre quando a sessão do usuário abre. Isso pede o **início de sessão automático**, que o macOS não permite com o **FileVault** ligado. Sem o FileVault o disco não é cifrado: pese o que importa mais para você.
- Tenha um segundo caminho, como o SSH.

## Atualizar

Baixe os arquivos novos e abra do mesmo jeito. No Mac, encerre antes a conexão remota e fique na frente dele: a pergunta do chaveiro pode voltar, e ninguém se conecta até ela ser respondida.

## Desinstalar

No Mac:

```bash
launchctl bootout gui/$UID/local.command-remote-desktop
rm ~/Library/LaunchAgents/local.command-remote-desktop.plist
sudo rm -r "/Applications/Command Remote Desktop.app"
```

Se você mesmo compilou, o app está em `~/Applications`: apague-o ali, e também a pasta clonada. No Windows, apague o `.exe` e a pasta `%LOCALAPPDATA%\CommandRemoteDesktop`.
