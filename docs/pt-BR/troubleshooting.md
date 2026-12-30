# Solução de problemas

[English](../troubleshooting.md) · [Voltar ao README](../../README.pt-BR.md)

| Problema | Tente |
|---|---|
| "O Mac não respondeu" | Veja se os dois estão na mesma rede ou VPN, e se o app aparece na barra de menus do Mac |
| Parou de responder depois de atualizar ou reiniciar | Procure uma pergunta do chaveiro na tela do Mac e clique em **Permitir Sempre** |
| O mouse não age | Libere o app em Acessibilidade, no Mac |
| Ele pede a Gravação de Tela | Libere, feche e abra o app no Mac |
| "Muitas tentativas" | Foram cinco senhas erradas: espere cinco minutos |
| "Não é o Mac que você conhece" | O endereço é de outro computador, ou o Mac foi reinstalado. Só no segundo caso, remova-o em **Geral** e confira o código de novo |

Não resolveu? [Pergunte em Discussions](https://github.com/ehdu/command-remote-desktop/discussions) ou [relate um erro](https://github.com/ehdu/command-remote-desktop/issues/new/choose).

## Limites de hoje

- Uma pessoa por vez, na conta que está aberta no Mac, e uma tela só.
- A tela virtual e a identidade do Mac usam funções do macOS que a Apple não documenta. Uma versão futura pode quebrá-las: sem a primeira, a resolução do próprio Mac continua funcionando; sem a segunda, o app não aceita conexões até ser atualizado.

## Registros

- Mac: `~/Library/Logs/Command Remote Desktop.log`, ou `mac/registro.txt` se você mesmo compilou.
- Windows: `%LOCALAPPDATA%\CommandRemoteDesktop`.

Tire endereços IP e nomes antes de mostrar um registro a alguém.

## Por que aparecem avisos, e como conferir os arquivos

Os arquivos ainda não têm as assinaturas pagas da Apple e da Microsoft. A da Apple [vai ser feita](ROADMAP.md#compromisso-a-assinatura-da-apple). Baixe só deste repositório e compare o SHA-256 com o que aparece na versão:

```powershell
Get-FileHash "Command Remote Desktop Connection.exe"
```
```bash
shasum -a 256 "Command Remote Desktop.pkg"
```

O `.exe` também leva a prova de qual código o gerou:

```bash
gh attestation verify "Command Remote Desktop Connection.exe" --repo ehdu/command-remote-desktop
```
