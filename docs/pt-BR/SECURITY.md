# Segurança

[English](../../SECURITY.md)

## Achou um problema?

Por favor, não abra uma issue pública. [Relate em particular](https://github.com/ehdu/command-remote-desktop/security/advisories/new), dizendo a versão que usa e como reproduzir. Só a versão mais recente recebe correções.

## O que protege a conexão

- Toda conexão é cifrada com TLS (1.2 ou 1.3), com as bibliotecas dos próprios sistemas.
- Cada Mac tem o seu certificado, criado nele; a chave privada fica no chaveiro do Mac. Na primeira conexão, você compara um código mostrado no Mac. O Windows guarda o SHA-256 inteiro do certificado e **só envia a senha para aquele Mac**. Se a identidade mudar, ele para antes de enviar qualquer coisa.
- O app do Mac usa a porta 25250 e só atende redes particulares e endereços de VPN, nunca endereços públicos da internet. Mesmo assim, não abra a porta no roteador.
- Para entrar é preciso a senha do usuário cuja sessão está aberta. Quem confere é o macOS. Cinco erros vindos de um endereço bloqueiam aquele endereço por cinco minutos.

## Para onde vai a senha

- No Windows, só é guardada se você pedir, cifrada pelo Windows (DPAPI) para o seu usuário naquele computador.
- No Mac, fica na memória enquanto você está conectado, para desbloquear a tela. Nunca vai para o disco nem para o registro.

## O que ter em mente

- Quem está na mesma rede alcança a porta e pode tentar entrar. Em rede dividida com outras pessoas, use uma senha forte.
- A primeira conexão é o momento que depende de você: não aceite um código que não viu no Mac.
- O monitor preto não desliga o teclado e o mouse do Mac. Quem estiver lá ainda pode digitar.
- Enquanto você está desconectado, o Mac guarda na memória uma imagem pequena e bem desfocada da sua mesa, que aparece enquanto a próxima conexão abre. Ela só é enviada depois que a senha é aceita.
- Se a rede cair, o Mac percebe em cerca de 8 segundos e espera um minuto, desbloqueado, você voltar. Em Privacidade dá para fazer ele bloquear na hora.
- Se você pediu para bloquear o Mac ao desconectar, ele também é bloqueado quando o app do Mac é fechado no meio de uma sessão. Se o app cair, a tela fica aberta até o macOS reabri-lo, normalmente em segundos, e aí ele bloqueia.
- Uma vez por dia, o app do Windows pergunta ao GitHub o número da versão mais recente. Como qualquer site, o GitHub vê o seu endereço IP; nada sobre você ou os seus Macs é enviado. Dá para desligar em Aplicativo.
- A tela virtual, o bloqueio imediato e a abertura da identidade do Mac usam funções privadas ou não documentadas do macOS.
- Os arquivos ainda não têm as assinaturas da Apple e da Microsoft. A da Apple vai ser feita e só está parada pelo custo. Até lá, baixe só da página de Releases deste repositório e compare o SHA-256.
